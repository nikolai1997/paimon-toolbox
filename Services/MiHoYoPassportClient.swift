import Foundation
import OSLog

struct QrLoginResultPayload: Codable, Equatable {
    var status: String
    var tokens: [QrLoginToken]
    var userInfo: QrLoginUserInfo?

    enum CodingKeys: String, CodingKey {
        case status
        case tokens
        case userInfo = "user_info"
    }

    var pollingState: QrLoginPollingState {
        switch status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "confirmed":
            return .confirmed
        case "scanned":
            return .scanned
        case "created", "pending", "init":
            return .waiting
        case "expired":
            return .expired
        case "canceled", "cancelled":
            return .canceled
        default:
            return .failed(status)
        }
    }

    func accountSecrets() throws -> AccountSecrets {
        let state = pollingState
        guard state == .confirmed else {
            throw AccountSessionError.qrLoginPending(state)
        }
        guard let stoken = tokens.first(where: { $0.tokenType == 1 })?.token else {
            throw AccountSessionError.invalidResponse("扫码登录结果缺少 SToken")
        }
        guard let userInfo else {
            throw AccountSessionError.invalidResponse("扫码登录结果缺少用户信息")
        }
        return AccountSecrets(stuid: userInfo.aid, stoken: stoken, mid: userInfo.mid, cookieToken: nil, ltoken: nil)
    }
}

struct QrLoginToken: Codable, Equatable {
    var tokenType: Int
    var token: String

    enum CodingKeys: String, CodingKey {
        case tokenType = "token_type"
        case token
    }
}

struct QrLoginUserInfo: Codable, Equatable {
    var aid: String
    var mid: String
    var nickname: String?
}

struct MiHoYoPassportClient {
    private static let exchangeURL = URL(string: "https://passport-api.mihoyo.com/account/ma-cn-session/app/exchange")!
    private static let passportAppVersion = "2.119.0"
    private static let passportSDKVersion = "2.44.0"
    private static let lifecycleID = UUID().uuidString.lowercased()
    private static let logger = Logger(subsystem: "com.nikolai.paimon-toolbox", category: "AccountSession")
    var httpClient = HoYoHTTPClient()

    func createQrLogin() async throws -> QrLoginSession {
        var request = URLRequest(url: URL(string: "https://passport-api.mihoyo.com/account/ma-cn-passport/app/createQRLogin")!)
        request.httpMethod = "POST"
        request.httpBody = "{}".data(using: .utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.applyHoyoPlayHeaders()
        let response: HoYoResponse<QrLoginSession> = try await httpClient.send(request)
        return try response.requireDataPreservingRetcode()
    }

    func queryQrLoginStatus(ticket: String) async throws -> QrLoginResultPayload {
        var request = URLRequest(url: URL(string: "https://passport-api.mihoyo.com/account/ma-cn-passport/app/queryQRLoginStatus")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["ticket": ticket])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.applyHoyoPlayHeaders()
        let response: HoYoResponse<QrLoginResultPayload> = try await httpClient.send(request)
        return try Self.qrLoginResult(from: response)
    }

    func refreshCookieToken(secrets: AccountSecrets) async throws -> AccountSecrets {
        var updated = secrets
        updated.cookieToken = try await exchangeToken(.cookieToken, secrets: secrets)
        updated.cookieTokenIsV2 = true
        return updated
    }

    func refreshLToken(secrets: AccountSecrets) async throws -> AccountSecrets {
        var updated = secrets
        updated.ltoken = try await exchangeToken(.ltoken, secrets: secrets)
        updated.ltokenIsV2 = true
        return updated
    }

    private enum TokenKind: Int {
        case ltoken = 2
        case cookieToken = 4
    }

    private func exchangeToken(_ kind: TokenKind, secrets: AccountSecrets) async throws -> String {
        let url = Self.exchangeURL
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let payload = PassportTokenExchangeRequest(
            dstTokenType: kind.rawValue,
            srcToken: .init(token: secrets.stoken, tokenType: 1),
            mid: secrets.mid
        )
        var body = String(decoding: try encoder.encode(payload), as: UTF8.self)
        // Passport signs the bytes sent on the wire, including these escapes.
        for (character, escape) in [("<", "\\u003c"), (">", "\\u003e"), ("&", "\\u0026"), ("=", "\\u003d"), ("'", "\\u0027")] {
            body = body.replacingOccurrences(of: character, with: escape)
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.httpBody = Data(body.utf8)
        request.applyBbsHeaders()
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("Mozilla/5.0 (Linux; Android 12) Mobile miHoYoBBS/\(Self.passportAppVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue(Self.passportAppVersion, forHTTPHeaderField: "x-rpc-app_version")
        request.setValue(Self.passportSDKVersion, forHTTPHeaderField: "x-rpc-sdk_version")
        request.setValue(Self.passportSDKVersion, forHTTPHeaderField: "x-rpc-account_version")
        request.setValue("12", forHTTPHeaderField: "x-rpc-sys_version")
        request.setValue(Self.lifecycleID, forHTTPHeaderField: "x-rpc-lifecycle_id")
        request.setValue(HoYoRequestSigner.dsHeader(url: url, body: body, version: .gen2, salt: HoYoSalt.prod, includeLetters: true), forHTTPHeaderField: "DS")
        let response: HoYoResponse<PassportTokenExchangeResult> = try await httpClient.send(
            request, delegate: PassportExchangeRedirectPolicy(), includeErrorBody: false
        )
        Self.logger.notice("Passport exchange type=\(kind.rawValue, privacy: .public) retcode=\(response.retcode, privacy: .public)")
        let result = try response.requireDataPreservingRetcode()
        if let accountID = result.userInfo?.aid ?? result.userInfo?.uid, accountID != secrets.stuid {
            throw AccountSessionError.invalidResponse("凭据响应账号与当前账号不匹配")
        }
        guard let value = result.token?.token.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty,
              result.token?.tokenType.map({ $0 == String(kind.rawValue) }) ?? true else {
            throw AccountSessionError.invalidResponse("凭据为空或类型不匹配")
        }
        return value
    }

    private static func qrLoginResult(from response: HoYoResponse<QrLoginResultPayload>) throws -> QrLoginResultPayload {
        if response.retcode == 0, let data = response.data {
            return data
        }

        if response.retcode == -3501 {
            throw AccountSessionError.qrLoginPending(.expired)
        }

        if response.message.contains("登录状态失效") {
            throw AccountSessionError.qrLoginPending(.scanned)
        }

        throw AccountSessionError.apiFailureResponse(retcode: response.retcode, message: response.message)
    }
}

private struct PassportTokenExchangeRequest: Encodable {
    struct Token: Encodable {
        var token: String
        var tokenType: Int

        enum CodingKeys: String, CodingKey {
            case token
            case tokenType = "token_type"
        }
    }

    var dstTokenType: Int
    var srcToken: Token
    var mid: String

    enum CodingKeys: String, CodingKey {
        case dstTokenType = "dst_token_type"
        case srcToken = "src_token"
        case mid
    }
}

private struct PassportTokenExchangeResult: Decodable {
    struct Token: Decodable {
        var token: String
        var tokenType: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            token = try container.decode(String.self, forKey: .token)
            tokenType = try container.stringOrInteger(forKey: .tokenType)
        }

        enum CodingKeys: String, CodingKey {
            case token
            case tokenType = "token_type"
        }
    }

    struct Account: Decodable {
        var aid: String?
        var uid: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            aid = try container.stringOrInteger(forKey: .aid)
            uid = try container.stringOrInteger(forKey: .uid)
        }

        enum CodingKeys: String, CodingKey { case aid, uid }
    }

    var token: Token?
    var userInfo: Account?

    enum CodingKeys: String, CodingKey {
        case token
        case userInfo = "user_info"
    }
}

private extension KeyedDecodingContainer {
    func stringOrInteger(forKey key: Key) throws -> String? {
        if let string = try? decode(String.self, forKey: key) {
            return string.isEmpty ? nil : string
        }
        return try decodeIfPresent(Int64.self, forKey: key).map(String.init)
    }
}

private final class PassportExchangeRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

extension HoYoResponse {
    func requireData() throws -> T {
        guard retcode == 0, let data else {
            throw AccountSessionError.apiFailure(message)
        }
        return data
    }

    func requireDataPreservingRetcode() throws -> T {
        guard retcode == 0 else {
            throw AccountSessionError.apiFailureResponse(retcode: retcode, message: message)
        }
        guard let data else {
            throw AccountSessionError.invalidResponse("接口成功响应缺少 data")
        }
        return data
    }
}

private extension URLRequest {
    mutating func applyBbsHeaders() {
        setValue("application/json", forHTTPHeaderField: "Accept")
        setValue(HoYoConstants.userAgent, forHTTPHeaderField: "User-Agent")
        setValue("", forHTTPHeaderField: "x-rpc-aigis")
        setValue(HoYoConstants.bbsAppID, forHTTPHeaderField: "x-rpc-app_id")
        setValue(HoYoConstants.cnAppVersion, forHTTPHeaderField: "x-rpc-app_version")
        setValue(HoYoConstants.bbsClientType, forHTTPHeaderField: "x-rpc-client_type")
        setValue(HoYoConstants.deviceID, forHTTPHeaderField: "x-rpc-device_id")
        setValue("", forHTTPHeaderField: "x-rpc-device_name")
        setValue(HoYoConstants.bbsGameBiz, forHTTPHeaderField: "x-rpc-game_biz")
        setValue(HoYoConstants.bbsSDKVersion, forHTTPHeaderField: "x-rpc-sdk_version")
    }

    mutating func applyHoyoPlayHeaders() {
        setValue("application/json", forHTTPHeaderField: "Accept")
        setValue(HoYoConstants.hoyoPlayUserAgent, forHTTPHeaderField: "User-Agent")
        setValue(HoYoConstants.hoyoPlayAppID, forHTTPHeaderField: "x-rpc-app_id")
        setValue(HoYoConstants.hoyoPlayClientType, forHTTPHeaderField: "x-rpc-client_type")
        setValue(HoYoConstants.hoyoPlayDeviceID, forHTTPHeaderField: "x-rpc-device_id")
    }
}
