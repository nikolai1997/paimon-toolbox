import Foundation
import OSLog

@MainActor
protocol AccountSessionServicing {
    func loadStatus() -> LocalAccountStatus
    func startQrLogin() async throws -> QrLoginSession
    func queryQrLoginResult(ticket: String) async throws -> QrLoginResultPayload
    func completeQrLogin(result: QrLoginResultPayload) async throws -> LocalAccountStatus
    func completeQrLogin(ticket: String) async throws -> LocalAccountStatus
    func refreshSignInStatus() async throws -> LocalAccountStatus
    func claimDailyReward(verification: SignInVerificationResult?) async throws -> LocalAccountStatus
    func loadResignInfo() async throws -> SignInResignInfoPayload
    func claimResignReward(verification: SignInVerificationResult?) async throws -> LocalAccountStatus
    func signInWebVerificationContext() throws -> SignInWebVerificationContext
    func refreshLoginTokens() async throws -> LocalAccountStatus
    func loadGachaRecords() async throws -> [GachaRecord]
    func loadDeskDailyNote(verificationChallenge: String?) async throws -> DeskBridgeDailyNote
    func verifyDeskDailyNote(_ verification: SignInVerificationResult, challengePath: String?) async throws -> String
    func signOut() throws -> LocalAccountStatus
}

extension AccountSessionServicing {
    /// Existing read-only test doubles and alternative session providers do
    /// not gain a network daily-note capability by conforming to the account
    /// protocol.  Only the concrete local service implements it.
    func loadDeskDailyNote(verificationChallenge: String? = nil) async throws -> DeskBridgeDailyNote {
        throw AccountSessionError.missingAccount
    }

    func verifyDeskDailyNote(_ verification: SignInVerificationResult, challengePath: String?) async throws -> String {
        throw AccountSessionError.missingAccount
    }
}

final class LocalAccountSessionService: AccountSessionServicing {
    private static let logger = Logger(subsystem: "com.nikolai.paimon-toolbox", category: "AccountSession")
    private static let deviceFingerprintRefreshInterval: TimeInterval = 7 * 24 * 60 * 60
    private let metadataStore: AccountMetadataStoring
    private let secretStore: AccountSecretStoring
    private let passportClient: MiHoYoPassportClient
    private let userClient: MiHoYoUserProfileLoading
    private let bindingClient: MiHoYoBindingClient
    private let signInClient: GenshinSignInClient
    private let gachaLogClient: GachaLogRemoteClient
    private let dailyNoteClient: GenshinDailyNoteClient
    private let deviceFingerprintClient: HoYoDeviceFingerprintClient
    private var sessionRevision = UUID()

    init(
        metadataStore: AccountMetadataStoring? = nil,
        secretStore: AccountSecretStoring? = nil,
        passportClient: MiHoYoPassportClient = MiHoYoPassportClient(),
        userClient: MiHoYoUserProfileLoading = MiHoYoUserClient(),
        bindingClient: MiHoYoBindingClient = MiHoYoBindingClient(),
        signInClient: GenshinSignInClient = GenshinSignInClient(),
        gachaLogClient: GachaLogRemoteClient = GachaLogRemoteClient(),
        dailyNoteClient: GenshinDailyNoteClient = GenshinDailyNoteClient(),
        deviceFingerprintClient: HoYoDeviceFingerprintClient = HoYoDeviceFingerprintClient()
    ) {
        self.metadataStore = metadataStore ?? Self.makeDefaultMetadataStore()
        self.secretStore = secretStore ?? Self.makeDefaultSecretStore()
        self.passportClient = passportClient
        self.userClient = userClient
        self.bindingClient = bindingClient
        self.signInClient = signInClient
        self.gachaLogClient = gachaLogClient
        self.dailyNoteClient = dailyNoteClient
        self.deviceFingerprintClient = deviceFingerprintClient
    }

    func loadStatus() -> LocalAccountStatus {
        guard let metadata = try? metadataStore.load() else {
            return .signedOut
        }

        do {
            guard try secretStore.load(accountID: metadata.account.accountID) != nil else {
                try? metadataStore.clear()
                return .signedOut
            }
        } catch {
            return .signedOut
        }

        return Self.status(from: metadata)
    }

    func startQrLogin() async throws -> QrLoginSession {
        try await passportClient.createQrLogin()
    }

    func queryQrLoginResult(ticket: String) async throws -> QrLoginResultPayload {
        try await passportClient.queryQrLoginStatus(ticket: ticket)
    }

    func completeQrLogin(result: QrLoginResultPayload) async throws -> LocalAccountStatus {
        let revision = sessionRevision
        let current = try result.accountSecrets()
        let secrets = try await runAccountSyncStep("同步登录凭据") {
            try await exchangeSessionTokens(current)
        }

        let roles = try await runAccountSyncStep("加载原神角色") {
            try await bindingClient.loadGenshinRoles(secrets: secrets)
        }
        guard let role = roles.first else {
            throw AccountSessionError.missingRole
        }

        let account = await refreshedAccountProfile(
            MiHoYoAccount(
                accountID: secrets.stuid,
                mid: secrets.mid,
                nickname: result.userInfo?.nickname
            )
        )
        let summary = try await runAccountSyncStep("刷新签到状态") {
            try await signInClient.loadSummary(role: role, secrets: secrets)
        }
        let metadata = AccountMetadata(account: account, selectedRole: role, lastSummary: summary)

        try requireCurrentSession(revision)
        let previousSecrets = try secretStore.load(accountID: account.accountID)
        try secretStore.save(secrets, accountID: account.accountID)
        do {
            try metadataStore.save(metadata)
        } catch {
            if let previousSecrets {
                try secretStore.save(previousSecrets, accountID: account.accountID)
            } else {
                try secretStore.delete(accountID: account.accountID)
            }
            throw error
        }
        sessionRevision = UUID()

        return Self.status(from: metadata)
    }

    private func runAccountSyncStep<T: Sendable>(_ name: String, operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
            throw AccountSessionError.stepFailed(name, error.localizedDescription)
        }
    }

    private func exchangeSessionTokens(_ current: AccountSecrets) async throws -> AccountSecrets {
        let secrets = try await passportClient.refreshCookieToken(secrets: current)
        do {
            return try await passportClient.refreshLToken(secrets: secrets)
        } catch let error as AccountSessionError where error.isTemporaryTokenServiceFailure {
            // A valid CookieToken is sufficient for roles and check-in.
            Self.logger.notice("LToken temporarily unavailable; keeping existing LToken")
            return secrets
        }
    }

    func completeQrLogin(ticket: String) async throws -> LocalAccountStatus {
        let result = try await queryQrLoginResult(ticket: ticket)
        return try await completeQrLogin(result: result)
    }

    func refreshSignInStatus() async throws -> LocalAccountStatus {
        let revision = sessionRevision
        let metadata = try requireMetadata()
        let role = try requireRole(metadata)
        let secrets = try requireSecrets(metadata)
        let summary = try await signInClient.loadSummary(role: role, secrets: secrets)
        let account = await refreshedAccountProfile(metadata.account)
        let updated = AccountMetadata(account: account, selectedRole: role, lastSummary: summary)
        try requireCurrentSession(revision)
        try metadataStore.save(updated)
        return Self.status(from: updated)
    }

    func claimDailyReward(verification: SignInVerificationResult? = nil) async throws -> LocalAccountStatus {
        let revision = sessionRevision
        let metadata = try requireMetadata()
        let role = try requireRole(metadata)
        let secrets = try requireSecrets(metadata)
        let result = try await signInClient.claim(role: role, secrets: secrets, verification: verification)
        try requireCurrentSession(revision)
        try Self.validateClaimResult(result)
        let status = try await refreshSignInStatus()
        guard status.signInSummary?.isTodaySigned == true else {
            throw AccountSessionError.invalidResponse("签到状态未确认成功")
        }
        return status
    }

    func loadResignInfo() async throws -> SignInResignInfoPayload {
        let revision = sessionRevision
        let metadata = try requireMetadata()
        let role = try requireRole(metadata)
        let secrets = try requireSecrets(metadata)
        let info = try await signInClient.loadResignInfo(role: role, secrets: secrets)
        try requireCurrentSession(revision)
        return info
    }

    func claimResignReward(verification: SignInVerificationResult? = nil) async throws -> LocalAccountStatus {
        let revision = sessionRevision
        let metadata = try requireMetadata()
        let role = try requireRole(metadata)
        let secrets = try requireSecrets(metadata)
        let result = try await signInClient.resign(role: role, secrets: secrets, verification: verification)
        try requireCurrentSession(revision)
        try Self.validateClaimResult(result)
        let status = try await refreshSignInStatus()
        let refreshedInfo = try await signInClient.loadResignInfo(role: role, secrets: secrets)
        try requireCurrentSession(revision)
        guard refreshedInfo.signed else {
            throw AccountSessionError.invalidResponse("补签状态未确认成功")
        }
        return status
    }

    func refreshLoginTokens() async throws -> LocalAccountStatus {
        let revision = sessionRevision
        let metadata = try requireMetadata()
        let role = try requireRole(metadata)
        var secrets = try await exchangeSessionTokens(requireSecrets(metadata))

        let summary = try await signInClient.loadSummary(role: role, secrets: secrets)
        let account = await refreshedAccountProfile(metadata.account)
        let updated = AccountMetadata(account: account, selectedRole: role, lastSummary: summary)
        try requireCurrentSession(revision)
        let storedSecrets = try requireSecrets(metadata)
        secrets.deviceFingerprint = storedSecrets.deviceFingerprint
        secrets.deviceFingerprintIssuedAt = storedSecrets.deviceFingerprintIssuedAt
        try secretStore.save(secrets, accountID: metadata.account.accountID)
        try metadataStore.save(updated)
        return Self.status(from: updated)
    }

    func signInWebVerificationContext() throws -> SignInWebVerificationContext {
        let metadata = try requireMetadata()
        let secrets = try requireSecrets(metadata)
        guard let cookieToken = secrets.cookieToken, !cookieToken.isEmpty else {
            throw AccountSessionError.missingAccount
        }
        return SignInWebVerificationContext(
            url: HoYoConstants.signInVerificationURL,
            accountID: metadata.account.accountID,
            mid: metadata.account.mid,
            nickname: metadata.account.nickname,
            avatarURL: metadata.account.avatarURL,
            cookieToken: cookieToken,
            ltoken: secrets.ltoken,
            selectedRole: metadata.selectedRole,
            stoken: secrets.stoken,
            usesV2CookieToken: secrets.cookieTokenIsV2 == true
        )
    }

    func loadGachaRecords() async throws -> [GachaRecord] {
        let metadata = try requireMetadata()
        let role = try requireRole(metadata)
        let secrets = try requireSecrets(metadata)
        return try await gachaLogClient.loadRecords(role: role, secrets: secrets)
    }

    func loadDeskDailyNote(verificationChallenge: String? = nil) async throws -> DeskBridgeDailyNote {
        let revision = sessionRevision
        let metadata = try requireMetadata()
        let role = try requireRole(metadata)
        var secrets = try requireSecrets(metadata)
        if secrets.deviceFingerprintIssuedAt.map({ Date().timeIntervalSince($0) >= Self.deviceFingerprintRefreshInterval }) ?? true {
            do {
                let fingerprint = try await deviceFingerprintClient.fetch(
                    existingFingerprint: secrets.deviceFingerprint
                )
                try requireCurrentSession(revision)
                secrets = try requireSecrets(metadata)
                secrets.deviceFingerprint = fingerprint
                secrets.deviceFingerprintIssuedAt = Date()
                try secretStore.save(secrets, accountID: metadata.account.accountID)
            } catch {
                try requireCurrentSession(revision)
                guard secrets.deviceFingerprint?.isEmpty == false else { throw error }
            }
        }
        let note = try await dailyNoteClient.load(role: role, secrets: secrets, verificationChallenge: verificationChallenge)
        try requireCurrentSession(revision)
        return note
    }

    func verifyDeskDailyNote(_ verification: SignInVerificationResult, challengePath: String?) async throws -> String {
        let metadata = try requireMetadata()
        let secrets = try requireSecrets(metadata)
        return try await dailyNoteClient.verify(
            verification,
            secrets: secrets,
            challengePath: challengePath
        )
    }

    func signOut() throws -> LocalAccountStatus {
        sessionRevision = UUID()
        let accountID = try metadataStore.load()?.account.accountID
        if let accountID, try secretStore.load(accountID: accountID) != nil {
            try secretStore.delete(accountID: accountID)
        }
        try metadataStore.clear()
        return .signedOut
    }

    private func requireCurrentSession(_ revision: UUID) throws {
        try Task.checkCancellation()
        guard sessionRevision == revision else { throw CancellationError() }
    }

    nonisolated static func status(from metadata: AccountMetadata) -> LocalAccountStatus {
        LocalAccountStatus(
            isSignedIn: true,
            nickname: metadata.account.nickname,
            avatarURL: metadata.account.avatarURL,
            accountID: metadata.account.accountID,
            selectedRole: metadata.selectedRole,
            signInSummary: metadata.lastSummary,
            sessionMessage: nil,
            lastCheckInDate: metadata.lastSummary.flatMap { summary in
                guard summary.isTodaySigned, let serverDate = summary.serverDate else { return nil }
                return Self.serverDateFormatter.date(from: serverDate)
            }
        )
    }

    nonisolated private static let serverDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 60 * 60)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    nonisolated static func validateClaimResult(_ result: SignInResultPayload) throws {
        let needsVerification = result.riskCode == -5003
            || result.isRisk == true
            || result.success == 1
            || result.gt != nil
            || result.challenge != nil
        if needsVerification {
            throw AccountSessionError.requiresVerification(result)
        }

        let code = result.code?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard result.success == 0 || code == "ok" else {
            throw AccountSessionError.invalidResponse("签到接口未明确确认成功")
        }
    }

    private func requireMetadata() throws -> AccountMetadata {
        guard let metadata = try metadataStore.load() else {
            throw AccountSessionError.missingAccount
        }
        return metadata
    }

    private func requireRole(_ metadata: AccountMetadata) throws -> GenshinRole {
        guard let role = metadata.selectedRole else {
            throw AccountSessionError.missingRole
        }
        return role
    }

    private func requireSecrets(_ metadata: AccountMetadata) throws -> AccountSecrets {
        guard let secrets = try secretStore.load(accountID: metadata.account.accountID) else {
            throw AccountSessionError.missingAccount
        }
        return secrets
    }

    private func refreshedAccountProfile(_ account: MiHoYoAccount) async -> MiHoYoAccount {
        do {
            let profile = try await userClient.loadUserProfile(accountID: account.accountID)
            var updated = account
            if let nickname = profile.nickname, !nickname.isEmpty {
                updated.nickname = nickname
            }
            if let avatarURL = profile.avatarURL {
                updated.avatarURL = avatarURL
            }
            return updated
        } catch {
            return account
        }
    }

    private static func makeDefaultMetadataStore() -> AccountMetadataStoring {
        do {
            let store = try LocalAccountMetadataStore()
            return store
        } catch {
            return UnavailableAccountMetadataStore(error: storageUnavailableError(error))
        }
    }

    private static func makeDefaultSecretStore() -> AccountSecretStoring {
        do {
            let store = try LocalAccountSecretStore()
            return store
        } catch {
            return UnavailableAccountSecretStore(error: storageUnavailableError(error))
        }
    }

    private static func storageUnavailableError(_ error: Error) -> AccountSessionError {
        if let accountError = error as? AccountSessionError {
            return accountError
        }
        let message = error.localizedDescription.isEmpty ? String(describing: error) : error.localizedDescription
        return AccountSessionError.localStorageUnavailable(message)
    }
}

private struct UnavailableAccountMetadataStore: AccountMetadataStoring {
    var error: AccountSessionError

    func load() throws -> AccountMetadata? {
        throw error
    }

    func save(_ metadata: AccountMetadata) throws {
        throw error
    }

    func clear() throws {
        throw error
    }
}

private struct UnavailableAccountSecretStore: AccountSecretStoring {
    var error: AccountSessionError

    func load(accountID: String) throws -> AccountSecrets? {
        throw error
    }

    func save(_ secrets: AccountSecrets, accountID: String) throws {
        throw error
    }

    func delete(accountID: String) throws {
        throw error
    }
}
