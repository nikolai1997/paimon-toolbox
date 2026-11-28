import XCTest
@testable import PaimonToolbox

final class AccountSessionStateTests: XCTestCase {
    private static let autoSignInWindowTestKey = "account.autoSignIn.window"
    private var previousAutoSignInWindowRawValue: Any?

    override func setUp() {
        super.setUp()
        previousAutoSignInWindowRawValue = UserDefaults.standard.object(forKey: Self.autoSignInWindowTestKey)
        UserDefaults.standard.removeObject(forKey: Self.autoSignInWindowTestKey)
    }

    override func tearDown() {
        if let previousAutoSignInWindowRawValue {
            UserDefaults.standard.set(previousAutoSignInWindowRawValue, forKey: Self.autoSignInWindowTestKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.autoSignInWindowTestKey)
        }
        previousAutoSignInWindowRawValue = nil
        super.tearDown()
    }

    func testMetadataMapsToSignedInStatus() {
        let account = MiHoYoAccount(
            accountID: "10001",
            mid: "mid",
            nickname: "旅行者",
            avatarURL: URL(string: "https://bbs-static.miyoushe.com/avatar/avatar123.png")
        )
        let role = GenshinRole(uid: "100000001", region: "cn_gf01", nickname: "空", level: 60, isSelected: true)
        let metadata = AccountMetadata(account: account, selectedRole: role, lastSummary: nil)
        let status = LocalAccountSessionService.status(from: metadata)
        XCTAssertTrue(status.isSignedIn)
        XCTAssertEqual(status.nickname, "旅行者")
        XCTAssertEqual(status.avatarURL?.absoluteString, "https://bbs-static.miyoushe.com/avatar/avatar123.png")
        XCTAssertEqual(status.selectedRole?.uid, "100000001")
    }

    @MainActor
    func testMapContextUsesAccountSessionAndSignedOutNeverReadsOldCredentials() throws {
        let service = MockAccountSessionService()
        service.webVerificationContext = SignInWebVerificationContext(
            url: HoYoConstants.signInVerificationURL,
            accountID: "10001", cookieToken: "cookie", ltoken: "web-token", stoken: "refresh-token"
        )
        let store = AppStore(accountService: service)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)
        XCTAssertEqual(try store.mapWebSessionContext().accountID, "10001")
        service.webVerificationContext?.accountID = "another-account"
        XCTAssertThrowsError(try store.mapWebSessionContext())
        store.accountStatus = .signedOut
        XCTAssertEqual(try store.mapWebSessionContext(), .guest)
    }

    @MainActor
    func testVerificationContextUsesSavedAccountAvatarURL() throws {
        let metadata = AccountMetadata(
            account: MiHoYoAccount(
                accountID: "10001",
                mid: "mid",
                nickname: "派蒙",
                avatarURL: URL(string: "https://bbs-static.miyoushe.com/avatar/avatar123.png")
            ),
            selectedRole: GenshinRole(uid: "100000001", region: "cn_gf01", nickname: "空", level: 60, isSelected: true),
            lastSummary: nil
        )
        let metadataStore = MockMetadataStore(metadata: metadata)
        let secretStore = MockSecretStore(
            secretsByAccountID: [
                "10001": AccountSecrets(stuid: "10001", stoken: "stoken", mid: "mid", cookieToken: "cookie-token", ltoken: "ltoken")
            ]
        )
        let service = LocalAccountSessionService(metadataStore: metadataStore, secretStore: secretStore)

        let context = try service.signInWebVerificationContext()

        XCTAssertEqual(context.nickname, "派蒙")
        XCTAssertEqual(context.avatarURL?.absoluteString, "https://bbs-static.miyoushe.com/avatar/avatar123.png")
        XCTAssertEqual(context.userInfo["avatar_url"] as? String, "https://bbs-static.miyoushe.com/avatar/avatar123.png")
        XCTAssertEqual(context.stoken, "stoken")
    }

    @MainActor
    func testLoadStatusClearsMetadataWhenSecretIsMissing() {
        let metadataStore = MockMetadataStore(
            metadata: AccountMetadata(
                account: MiHoYoAccount(accountID: "10001", mid: "mid", nickname: "旅行者"),
                selectedRole: GenshinRole(uid: "100000001", region: "cn_gf01", nickname: "空", level: 60, isSelected: true),
                lastSummary: nil
            )
        )
        let secretStore = MockSecretStore()
        let service = LocalAccountSessionService(metadataStore: metadataStore, secretStore: secretStore)

        let status = service.loadStatus()

        XCTAssertEqual(status, .signedOut)
        XCTAssertEqual(metadataStore.clearCallCount, 1)
        XCTAssertNil(try? metadataStore.load())
    }

    func testValidateClaimResultThrowsWhenVerificationIsRequired() {
        let payload = SignInResultPayload(success: 0, riskCode: -5003, gt: "gt-value", challenge: "challenge-value")

        XCTAssertThrowsError(try LocalAccountSessionService.validateClaimResult(payload)) { error in
            guard case let AccountSessionError.requiresVerification(result) = error else {
                return XCTFail("Expected requiresVerification, got \(error)")
            }
            XCTAssertEqual(result, payload)
        }
    }

    func testValidateClaimResultThrowsWhenRiskFlagIsReturnedWithoutRiskCode() {
        let payload = SignInResultPayload(success: 1, riskCode: nil, isRisk: true, gt: nil, challenge: nil)

        XCTAssertThrowsError(try LocalAccountSessionService.validateClaimResult(payload)) { error in
            guard case let AccountSessionError.requiresVerification(result) = error else {
                return XCTFail("Expected requiresVerification, got \(error)")
            }
            XCTAssertTrue(result.isRisk == true)
        }
    }

    func testValidateClaimResultRejectsEmptyOrUnknownResponse() {
        let empty = SignInResultPayload(success: nil, riskCode: nil, gt: nil, challenge: nil)
        let unknown = SignInResultPayload(code: "pending", success: nil, riskCode: nil, gt: nil, challenge: nil)

        for payload in [empty, unknown] {
            XCTAssertThrowsError(try LocalAccountSessionService.validateClaimResult(payload)) { error in
                guard case AccountSessionError.invalidResponse = error else {
                    return XCTFail("Expected invalidResponse, got \(error)")
                }
            }
        }
    }

    func testValidateClaimResultAcceptsExplicitSuccess() {
        XCTAssertNoThrow(try LocalAccountSessionService.validateClaimResult(
            SignInResultPayload(success: 0, riskCode: nil, gt: nil, challenge: nil)
        ))
        XCTAssertNoThrow(try LocalAccountSessionService.validateClaimResult(
            SignInResultPayload(code: "ok", success: nil, riskCode: nil, gt: nil, challenge: nil)
        ))
    }

    func testDefaultAccountStoresReportInitializationFailureInsteadOfUsingEphemeralStorage() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Services/AccountSessionService.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("UnavailableAccountMetadataStore"))
        XCTAssertTrue(source.contains("UnavailableAccountSecretStore"))
        XCTAssertFalse(source.contains("return EphemeralAccountMetadataStore()"))
        XCTAssertFalse(source.contains("return EphemeralAccountSecretStore()"))
    }

    func testAccountSessionErrorKeepsStructuredAPIRetcode() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Services/AccountSessionError.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("case apiFailureResponse(retcode: Int, message: String)"))
        XCTAssertTrue(source.contains("var apiRetcode: Int?"))
    }

    @MainActor
    func testAppStoreClaimDailyRewardStoresStructuredVerificationState() async {
        let payload = SignInResultPayload(success: 0, riskCode: -5003, gt: "gt-value", challenge: "challenge-value")
        let webContext = SignInWebVerificationContext(
            url: HoYoConstants.signInVerificationURL,
            accountID: "10001",
            cookieToken: "cookie-token",
            ltoken: "ltoken"
        )
        let accountService = MockAccountSessionService()
        accountService.claimError = AccountSessionError.requiresVerification(payload)
        accountService.webVerificationContext = webContext
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            signInRiskConfirmationDelayNanoseconds: 0
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.claimDailyReward()

        XCTAssertEqual(store.accountVerification?.message, AccountSessionError.requiresVerification(payload).localizedDescription)
        XCTAssertEqual(store.accountVerification?.url, HoYoConstants.signInVerificationURL)
        XCTAssertEqual(store.accountVerification?.payload, payload)
        XCTAssertEqual(store.accountVerification?.webContext, webContext)
        XCTAssertEqual(store.accountVerification?.purpose, .dailySignIn)
        XCTAssertEqual(store.errorMessage, AccountSessionError.requiresVerification(payload).localizedDescription)
        XCTAssertNil(store.successMessage)
    }

    @MainActor
    func testLoadStoresResignInfoWhenAccountIsSignedIn() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.resignInfoResult = Self.resignInfo(canResign: true)
        let store = AppStore(accountService: accountService)

        await store.load(autoRefreshRemoteMetadata: false)

        XCTAssertEqual(accountService.loadResignInfoCallCount, 1)
        XCTAssertEqual(store.accountResignInfo?.signCountMissed, 2)
        XCTAssertTrue(store.accountResignInfo?.canResign == true)
    }

    @MainActor
    func testClaimResignRewardRefreshesStatusAndResignInfo() async {
        let accountService = MockAccountSessionService()
        accountService.claimResignRewardResult = Self.signedInStatus(isTodaySigned: false)
        accountService.resignInfoResult = Self.resignInfo(canResign: false, signed: true)
        let store = AppStore(accountService: accountService)

        await store.claimResignReward()

        XCTAssertEqual(accountService.claimResignRewardCallCount, 1)
        XCTAssertEqual(accountService.loadResignInfoCallCount, 1)
        XCTAssertEqual(store.successMessage, "补签完成")
        XCTAssertFalse(store.accountResignInfo?.canResign == true)
    }

    @MainActor
    func testClaimResignRewardDoesNotCompleteUntilRefreshedInfoConfirmsSigned() async {
        let accountService = MockAccountSessionService()
        accountService.claimResignRewardResult = Self.signedInStatus(isTodaySigned: false)
        accountService.resignInfoResult = Self.resignInfo(canResign: false, signed: false)
        let store = AppStore(accountService: accountService)

        await store.claimResignReward()

        XCTAssertNil(store.successMessage)
        XCTAssertTrue(store.errorMessage?.contains("补签状态未确认成功") == true)
    }

    @MainActor
    func testClaimResignRewardStoresStructuredVerificationState() async {
        let payload = SignInResultPayload(success: 0, riskCode: -5003, gt: "gt-value", challenge: "challenge-value")
        let webContext = SignInWebVerificationContext(
            url: HoYoConstants.signInVerificationURL,
            accountID: "10001",
            cookieToken: "cookie-token",
            ltoken: "ltoken"
        )
        let accountService = MockAccountSessionService()
        accountService.claimResignError = AccountSessionError.requiresVerification(payload)
        accountService.webVerificationContext = webContext
        let store = AppStore(accountService: accountService)

        await store.claimResignReward()

        XCTAssertEqual(store.accountVerification?.payload, payload)
        XCTAssertEqual(store.accountVerification?.webContext, webContext)
        XCTAssertEqual(store.accountVerification?.purpose, .resign)
        XCTAssertEqual(store.errorMessage, AccountSessionError.requiresVerification(payload).localizedDescription)
        XCTAssertNil(store.successMessage)
    }

    @MainActor
    func testLoadRefreshesTokensButSkipsAutoSignInWhenSettingIsDisabled() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: false)
        let autoSignInStore = MockAutoSignInStore(isEnabled: false)
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        tokenRefreshStore.setLastRefreshDate(Date(timeIntervalSince1970: 1_788_476_400), accountID: "10001")
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore, tokenRefreshStore: tokenRefreshStore)

        await store.load(autoRefreshRemoteMetadata: false)

        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 0)
        XCTAssertNil(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"))
    }

    @MainActor
    func testLoadRefreshesDailyNoteForSignedInAccount() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: true)
        accountService.dailyNoteResult = DeskBridgeDailyNote(
            resin: 120,
            resinMax: 200,
            resinRecoveryAt: Date(timeIntervalSince1970: 1_788_480_000),
            commissionDone: 3,
            commissionTotal: 4,
            expeditionFinished: 2,
            expeditionTotal: 5,
            observedAt: Date(timeIntervalSince1970: 1_788_479_000)
        )
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        tokenRefreshStore.setLastRefreshDate(Date(timeIntervalSince1970: 1_788_476_400), accountID: "10001")
        let store = AppStore(accountService: accountService, tokenRefreshStore: tokenRefreshStore)

        await store.load(autoRefreshRemoteMetadata: false)

        XCTAssertEqual(store.dailyNote?.resin, 120)
        XCTAssertEqual(store.dailyNote?.commissionDone, 3)
        XCTAssertEqual(store.dailyNote?.expeditionFinished, 2)
        XCTAssertEqual(accountService.loadDailyNoteCallCount, 1)
    }

    @MainActor
    func testDailyNoteResponseFromPreviousAccountIsDiscarded() async {
        let deferred = DeferredDailyNoteResult()
        let accountService = MockAccountSessionService()
        accountService.dailyNoteHandler = { await deferred.wait() }
        let store = AppStore(accountService: accountService)
        store.accountStatus = Self.signedInStatus(isTodaySigned: true)

        let refresh = Task { @MainActor in
            await store.refreshDailyNote(force: true)
        }
        await deferred.waitUntilRequested()
        store.accountStatus = LocalAccountStatus(
            isSignedIn: true,
            nickname: "另一个账号",
            accountID: "20002",
            selectedRole: GenshinRole(uid: "200000002", region: "cn_gf01", nickname: "荧", level: 60, isSelected: true)
        )
        await deferred.resume(
            DeskBridgeDailyNote(
                resin: 120,
                resinMax: 200,
                resinRecoveryAt: nil,
                commissionDone: 2,
                commissionTotal: 4,
                expeditionFinished: 1,
                expeditionTotal: 5,
                observedAt: Date()
            )
        )
        await refresh.value

        XCTAssertNil(store.dailyNote)
    }

    @MainActor
    func testDirectDeskSnapshotCarriesDailyNoteToESPContract() throws {
        let store = AppStore(accountService: MockAccountSessionService())
        store.accountStatus = Self.signedInStatus(isTodaySigned: true)
        store.dailyNote = DeskBridgeDailyNote(
            resin: 137,
            resinMax: 200,
            resinRecoveryAt: Date(timeIntervalSince1970: 1_788_480_000),
            commissionDone: 3,
            commissionTotal: 4,
            expeditionFinished: 2,
            expeditionTotal: 5,
            observedAt: Date(timeIntervalSince1970: 1_788_479_000)
        )

        let data = try XCTUnwrap(store.directDeskSnapshotData())
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(DeskBridgeSnapshot.self, from: data)

        XCTAssertEqual(snapshot.accountID, "10001")
        XCTAssertEqual(snapshot.role?.uid, "100000001")
        XCTAssertEqual(snapshot.resin, 137)
        XCTAssertEqual(snapshot.resinMax, 200)
        XCTAssertEqual(snapshot.commissionDone, 3)
        XCTAssertEqual(snapshot.expeditionFinished, 2)
        XCTAssertEqual(snapshot.status, "ready")
    }

    @MainActor
    func testDailyNoteVerificationWorksWithoutDeskBridge() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: true)
        accountService.dailyNoteResult = DeskBridgeDailyNote(
            resin: 160,
            resinMax: 200,
            resinRecoveryAt: nil,
            commissionDone: 4,
            commissionTotal: 4,
            expeditionFinished: 5,
            expeditionTotal: 5,
            observedAt: Date(timeIntervalSince1970: 1_788_479_000)
        )
        let store = AppStore(accountService: accountService)
        store.accountStatus = Self.signedInStatus(isTodaySigned: true)
        store.accountVerification = AccountVerificationState(
            message: "需要验证",
            url: URL(string: "https://example.com")!,
            payload: SignInResultPayload(
                success: 1,
                riskCode: 5003,
                isRisk: true,
                gt: "gt",
                challenge: "geetest-challenge",
                challengePath: "/game_record/app/genshin/api/index"
            ),
            purpose: .deskDailyNote
        )

        await store.completeDeskDailyNoteVerification(
            SignInVerificationResult(challenge: "challenge", validate: "validate")
        )

        XCTAssertEqual(accountService.verifyDeskDailyNoteCallCount, 1)
        XCTAssertEqual(accountService.lastDeskDailyNoteChallengePath, "/game_record/app/genshin/api/index")
        XCTAssertEqual(accountService.lastDailyNoteVerificationChallenge, "server-retry-challenge")
        XCTAssertEqual(store.dailyNote?.resin, 160)
        XCTAssertNil(store.errorMessage)
    }

    @MainActor
    func testManualDailyNoteRefreshHasCooldown() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: true)
        accountService.dailyNoteResult = DeskBridgeDailyNote(
            resin: 120,
            resinMax: 200,
            resinRecoveryAt: nil,
            commissionDone: 2,
            commissionTotal: 4,
            expeditionFinished: 1,
            expeditionTotal: 5,
            observedAt: Date(timeIntervalSince1970: 1_788_479_000)
        )
        let store = AppStore(accountService: accountService)
        store.accountStatus = Self.signedInStatus(isTodaySigned: true)

        await store.refreshDailyNote(force: true)
        await store.refreshDailyNote(force: true)

        XCTAssertEqual(accountService.loadDailyNoteCallCount, 1)
        XCTAssertEqual(store.errorMessage, "实时便签刚刚刷新过，请稍后再试。")
    }

    @MainActor
    func testManualDailyNoteRefreshRetriesAfterPreviousPause() async {
        let accountService = MockAccountSessionService()
        accountService.dailyNoteResult = nil
        let store = AppStore(accountService: accountService)
        store.accountStatus = Self.signedInStatus(isTodaySigned: true)
        let firstAttempt = Date(timeIntervalSince1970: 1_788_479_000)

        await store.refreshDailyNote(force: true, now: firstAttempt)

        accountService.dailyNoteResult = DeskBridgeDailyNote(
            resin: 160,
            resinMax: 200,
            resinRecoveryAt: nil,
            commissionDone: 4,
            commissionTotal: 4,
            expeditionFinished: 5,
            expeditionTotal: 5,
            observedAt: firstAttempt.addingTimeInterval(61)
        )
        await store.refreshDailyNote(force: true, now: firstAttempt.addingTimeInterval(61))

        XCTAssertEqual(accountService.loadDailyNoteCallCount, 2)
        XCTAssertEqual(store.dailyNote?.resin, 160)
    }

    @MainActor
    func testOrdinaryDailyNoteAPIErrorDoesNotPauseFutureRefreshes() async {
        let accountService = MockAccountSessionService()
        accountService.dailyNoteError = AccountSessionError.apiFailureResponse(
            retcode: -1,
            message: "service unavailable"
        )
        let store = AppStore(accountService: accountService)
        store.accountStatus = Self.signedInStatus(isTodaySigned: true)
        let firstAttempt = Date(timeIntervalSince1970: 1_788_479_000)

        await store.refreshDailyNote(force: true, now: firstAttempt)

        accountService.dailyNoteError = nil
        accountService.dailyNoteResult = DeskBridgeDailyNote(
            resin: 150,
            resinMax: 200,
            resinRecoveryAt: nil,
            commissionDone: 3,
            commissionTotal: 4,
            expeditionFinished: 2,
            expeditionTotal: 5,
            observedAt: firstAttempt.addingTimeInterval(61)
        )
        await store.refreshDailyNote(force: true, now: firstAttempt.addingTimeInterval(61))

        XCTAssertEqual(accountService.loadDailyNoteCallCount, 2)
        XCTAssertEqual(store.dailyNote?.resin, 150)
        XCTAssertEqual(store.deskDailyNoteRefreshStatus, "便签已由本机更新")
    }

    @MainActor
    func testRefreshSignInStatusAlsoRefreshesDailyNote() async {
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: true)
        accountService.dailyNoteResult = DeskBridgeDailyNote(
            resin: 140,
            resinMax: 200,
            resinRecoveryAt: nil,
            commissionDone: 3,
            commissionTotal: 4,
            expeditionFinished: 2,
            expeditionTotal: 5,
            observedAt: Date(timeIntervalSince1970: 1_788_479_000)
        )
        let store = AppStore(accountService: accountService)
        store.accountStatus = Self.signedInStatus(isTodaySigned: true)

        await store.refreshSignInStatus(now: Date(timeIntervalSince1970: 1_788_479_000))

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 1)
        XCTAssertEqual(accountService.loadDailyNoteCallCount, 1)
        XCTAssertEqual(store.dailyNote?.resin, 140)
    }

    @MainActor
    func testLoadRefreshesLoginTokensWhenRefreshIsStale() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: true)
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: true)
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        tokenRefreshStore.setLastRefreshDate(Date(timeIntervalSince1970: 1_788_390_000), accountID: "10001")
        let store = AppStore(accountService: accountService, tokenRefreshStore: tokenRefreshStore)

        await store.load(autoRefreshRemoteMetadata: false, now: Date(timeIntervalSince1970: 1_788_480_000))

        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(tokenRefreshStore.lastRefreshDate(accountID: "10001"), Date(timeIntervalSince1970: 1_788_480_000))
    }

    @MainActor
    func testLoadSkipsLoginTokenRefreshWhenRefreshIsRecent() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: true)
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        tokenRefreshStore.setLastRefreshDate(Date(timeIntervalSince1970: 1_788_476_400), accountID: "10001")
        let store = AppStore(accountService: accountService, tokenRefreshStore: tokenRefreshStore)

        await store.load(autoRefreshRemoteMetadata: false, now: Date(timeIntervalSince1970: 1_788_480_000))

        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 0)
    }

    @MainActor
    func testLoadPromptsForQrLoginWhenRenewalAndAccountQueryRejectSession() async {
        let service = MockAccountSessionService()
        service.loadStatusResult = Self.signedInStatus(isTodaySigned: true)
        service.tokenRefreshError = AccountSessionError.apiFailureResponse(retcode: -101, message: "renewal rejected")
        service.resignInfoError = AccountSessionError.apiFailureResponse(retcode: -100, message: "session expired")
        let tokenStore = MockAccountTokenRefreshStore()
        let store = AppStore(accountService: service, autoSignInStore: MockAutoSignInStore(isEnabled: false), tokenRefreshStore: tokenStore)

        await store.load(autoRefreshRemoteMetadata: false)

        XCTAssertTrue(store.accountStatus.isSignedIn)
        XCTAssertTrue(store.accountNeedsReauthentication)
        XCTAssertTrue(tokenStore.needsReauthentication(accountID: "10001"))
        XCTAssertEqual(service.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(service.loadResignInfoCallCount, 1)
        XCTAssertEqual(service.loadDailyNoteCallCount, 0)
    }

    @MainActor
    func testLoadDoesNotRequireQrLoginWhenRenewalFailsTemporarily() async {
        let service = MockAccountSessionService()
        service.loadStatusResult = Self.signedInStatus(isTodaySigned: true)
        service.tokenRefreshError = URLError(.timedOut)
        service.resignInfoError = AccountSessionError.apiFailureResponse(retcode: -100, message: "session expired")
        let store = AppStore(accountService: service, autoSignInStore: MockAutoSignInStore(isEnabled: false), tokenRefreshStore: MockAccountTokenRefreshStore())

        await store.load(autoRefreshRemoteMetadata: false)

        XCTAssertFalse(store.accountNeedsReauthentication)
        XCTAssertEqual(service.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(service.loadResignInfoCallCount, 1)
    }

    @MainActor
    func testLoadAutomaticallySignsInOnceWhenScheduledTimeHasArrived() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 4, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-04")
        )
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            tokenRefreshStore: tokenRefreshStore
        )

        await store.load(autoRefreshRemoteMetadata: false, now: now)

        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 1)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.accountStatus.signInSummary?.isTodaySigned, true)
        XCTAssertEqual(store.successMessage, "自动签到完成")
        XCTAssertEqual(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"), "cn_gf01:2026-09-04")
    }

    @MainActor
    func testAutomaticSignInCheckRunsAfterAppStaysOpenAcrossDays() async {
        let accountService = MockAccountSessionService()
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        autoSignInStore.setCompletedDay("cn_gf01:2026-09-04", accountID: "10001", uid: "100000001")
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            tokenRefreshStore: tokenRefreshStore
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.runAutomaticSignInCheck(now: now)

        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 1)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.successMessage, "自动签到完成")
        XCTAssertEqual(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"), "cn_gf01:2026-09-05")
    }

    @MainActor
    func testAppActivationRunsAutomaticSignInWhenScheduledTimeHasArrived() async {
        let accountService = MockAccountSessionService()
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.handleAppDidBecomeActive(now: now)

        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.successMessage, "自动签到完成")
    }

    @MainActor
    func testRefreshSignInStatusReconcilesCompletedDayAndFailureCooldown() async {
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setLastFailureDate(now.addingTimeInterval(-60), accountID: "10001", uid: "100000001")
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.refreshSignInStatus(now: now)

        XCTAssertEqual(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"), "cn_gf01:2026-09-05")
        XCTAssertNil(autoSignInStore.lastFailureDate(accountID: "10001", uid: "100000001"))
    }

    @MainActor
    func testDismissedVerificationDoesNotBlockLaterAutomaticSignIn() async {
        let accountService = MockAccountSessionService()
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)
        store.accountVerification = AccountVerificationState(
            message: "需要验证",
            url: HoYoConstants.signInVerificationURL,
            payload: SignInResultPayload(success: 0, riskCode: -5003, gt: nil, challenge: nil),
            webContext: nil,
            purpose: .dailySignIn
        )

        store.dismissAccountVerification()
        await store.runAutomaticSignInCheck(now: now)

        XCTAssertNil(store.accountVerification)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
    }

    @MainActor
    func testAutomaticSignInSchedulesMorningTimeAndSkipsNetworkBeforeIt() async {
        let accountService = MockAccountSessionService()
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 7)

        await store.runAutomaticSignInCheck(now: now)

        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 0)
        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 0)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 0)
        let scheduled = autoSignInStore.scheduledAttemptDate(
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        XCTAssertNotNil(scheduled)
        guard let scheduledDate = scheduled else { return }
        XCTAssertGreaterThan(scheduledDate, now)
        let components = Self.cnCalendar.dateComponents([.hour], from: scheduledDate)
        XCTAssertGreaterThanOrEqual(components.hour ?? 0, AutoSignInSettings.morningWindowStartHour)
        XCTAssertLessThan(components.hour ?? 24, AutoSignInSettings.morningWindowEndHour)
    }

    @MainActor
    func testAutomaticSignInSkipsNetworkBeforeSavedScheduledTime() async {
        let accountService = MockAccountSessionService()
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 9)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(30 * 60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.runAutomaticSignInCheck(now: now)

        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 0)
        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 0)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 0)
    }

    @MainActor
    func testAutomaticSignInRefreshesTokenAndRetriesOnceWhenLoginExpired() async {
        let accountService = MockAccountSessionService()
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResults = [
            .failure(AccountSessionError.apiFailure("登录状态失效，请重新登录")),
            .success(Self.signedInStatus(isTodaySigned: false))
        ]
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        tokenRefreshStore.setLastRefreshDate(now.addingTimeInterval(-10 * 60), accountID: "10001")
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            tokenRefreshStore: tokenRefreshStore
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.runAutomaticSignInCheck(now: now)

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.successMessage, "自动签到完成")
        XCTAssertEqual(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"), "cn_gf01:2026-09-05")
    }

    @MainActor
    func testAutomaticSignInTreatsRiskResponseAsSuccessWhenStatusRefreshShowsSigned() async {
        let payload = SignInResultPayload(success: 0, riskCode: -5003, gt: nil, challenge: nil)
        let accountService = MockAccountSessionService()
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResults = [
            .success(Self.signedInStatus(isTodaySigned: false)),
            .success(Self.signedInStatus(isTodaySigned: true))
        ]
        accountService.claimError = AccountSessionError.requiresVerification(payload)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            signInRiskConfirmationDelayNanoseconds: 0
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.runAutomaticSignInCheck(now: now)

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.accountStatus.signInSummary?.isTodaySigned, true)
        XCTAssertNil(store.accountVerification)
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.successMessage, "自动签到完成")
        XCTAssertNil(autoSignInStore.lastFailureDate(accountID: "10001", uid: "100000001"))
        XCTAssertEqual(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"), "cn_gf01:2026-09-05")
    }

    @MainActor
    func testAutomaticSignInWaitsBeforeShowingVerificationWhenRiskStatusIsDelayed() async {
        let payload = SignInResultPayload(success: 0, riskCode: -5003, gt: nil, challenge: nil)
        let accountService = MockAccountSessionService()
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResults = [
            .success(Self.signedInStatus(isTodaySigned: false)),
            .success(Self.signedInStatus(isTodaySigned: true))
        ]
        accountService.claimError = AccountSessionError.requiresVerification(payload)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let sleepRecorder = SleepCallRecorder()
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            signInRiskConfirmationDelayNanoseconds: 99,
            sleep: { nanoseconds in
                await sleepRecorder.append(nanoseconds)
            }
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.runAutomaticSignInCheck(now: now)

        let sleepCalls = await sleepRecorder.calls
        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(sleepCalls, [99])
        XCTAssertEqual(store.accountStatus.signInSummary?.isTodaySigned, true)
        XCTAssertNil(store.accountVerification)
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.successMessage, "自动签到完成")
    }

    @MainActor
    func testManualSignInRefreshesStatusAndSkipsClaimWhenAlreadySignedToday() async {
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.claimDailyReward(now: Date(timeIntervalSince1970: 1_788_480_000))

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 1)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 0)
        XCTAssertEqual(store.successMessage, "今日已签到")
        XCTAssertEqual(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"), "cn_gf01:2026-09-04")
    }

    @MainActor
    func testManualSignInRefreshesStatusBeforeClaimingWhenUnsigned() async {
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.claimDailyReward(now: Date(timeIntervalSince1970: 1_788_480_000))

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 1)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.successMessage, "签到完成")
    }

    @MainActor
    func testManualSignInDoesNotCompleteWhenClaimRefreshRemainsUnsigned() async {
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: false)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)

        await store.claimDailyReward(now: now)

        XCTAssertNil(store.successMessage)
        XCTAssertTrue(store.errorMessage?.contains("签到状态未确认成功") == true)
        XCTAssertNil(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"))
    }

    @MainActor
    func testAutomaticSignInDoesNotCompleteWhenClaimRefreshRemainsUnsigned() async {
        let accountService = MockAccountSessionService()
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: false)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.runAutomaticSignInCheck(now: now)

        XCTAssertNil(store.successMessage)
        XCTAssertTrue(store.errorMessage?.contains("签到状态未确认成功") == true)
        XCTAssertNil(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"))
    }

    @MainActor
    func testManualSignInTreatsRiskResponseAsSuccessWhenStatusRefreshShowsSigned() async {
        let payload = SignInResultPayload(success: 0, riskCode: -5003, gt: nil, challenge: nil)
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResults = [
            .success(Self.signedInStatus(isTodaySigned: false)),
            .success(Self.signedInStatus(isTodaySigned: true))
        ]
        accountService.claimError = AccountSessionError.requiresVerification(payload)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            signInRiskConfirmationDelayNanoseconds: 0
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)

        await store.claimDailyReward(now: now)

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.accountStatus.signInSummary?.isTodaySigned, true)
        XCTAssertNil(store.accountVerification)
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.successMessage, "签到完成")
        XCTAssertNil(autoSignInStore.lastFailureDate(accountID: "10001", uid: "100000001"))
        XCTAssertEqual(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"), "cn_gf01:2026-09-05")
    }

    @MainActor
    func testManualSignInWaitsBeforeShowingVerificationWhenRiskStatusIsDelayed() async {
        let payload = SignInResultPayload(success: 0, riskCode: -5003, gt: nil, challenge: nil)
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResults = [
            .success(Self.signedInStatus(isTodaySigned: false)),
            .success(Self.signedInStatus(isTodaySigned: true))
        ]
        accountService.claimError = AccountSessionError.requiresVerification(payload)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let sleepRecorder = SleepCallRecorder()
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            signInRiskConfirmationDelayNanoseconds: 42,
            sleep: { nanoseconds in
                await sleepRecorder.append(nanoseconds)
            }
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)

        await store.claimDailyReward(now: now)

        let sleepCalls = await sleepRecorder.calls
        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(sleepCalls, [42])
        XCTAssertEqual(store.accountStatus.signInSummary?.isTodaySigned, true)
        XCTAssertNil(store.accountVerification)
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.successMessage, "签到完成")
        XCTAssertNil(autoSignInStore.lastFailureDate(accountID: "10001", uid: "100000001"))
        XCTAssertEqual(autoSignInStore.completedDay(accountID: "10001", uid: "100000001"), "cn_gf01:2026-09-05")
    }

    @MainActor
    func testManualSignInSkipsClaimDuringFailureCooldown() async {
        let accountService = MockAccountSessionService()
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        autoSignInStore.setLastFailureDate(
            Date(timeIntervalSince1970: 1_788_479_700),
            accountID: "10001",
            uid: "100000001"
        )
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.claimDailyReward(now: Date(timeIntervalSince1970: 1_788_480_000))

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 0)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 0)
        XCTAssertEqual(store.errorMessage, "签到刚刚失败过，请稍后再试，避免频繁请求触发风控。")
    }

    @MainActor
    func testClaimFailureStoresCooldownTimestamp() async {
        let payload = SignInResultPayload(success: 0, riskCode: -5003, gt: nil, challenge: nil)
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimError = AccountSessionError.requiresVerification(payload)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            signInRiskConfirmationDelayNanoseconds: 0
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)
        let now = Date(timeIntervalSince1970: 1_788_480_000)

        await store.claimDailyReward(now: now)

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(autoSignInStore.lastFailureDate(accountID: "10001", uid: "100000001"), now)
        XCTAssertNotNil(store.accountVerification)
    }

    @MainActor
    func testRefreshFailureClearsPreviousSuccessMessage() async {
        let accountService = MockAccountSessionService()
        accountService.refreshError = AccountSessionError.apiFailure("网络暂时不可用")
        let store = AppStore(accountService: accountService)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)
        store.successMessage = "签到状态已刷新"

        await store.refreshSignInStatus(now: Self.cnDate(year: 2026, month: 9, day: 5, hour: 10))

        XCTAssertNil(store.successMessage)
        XCTAssertEqual(store.errorMessage, "刷新签到状态失败：接口返回错误：网络暂时不可用")
    }

    @MainActor
    func testRefreshSignInStatusRefreshesTokenAndRetriesOnceWhenLoginExpired() async {
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResults = [
            .failure(AccountSessionError.apiFailure("登录状态失效，请重新登录")),
            .success(Self.signedInStatus(isTodaySigned: true))
        ]
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        let store = AppStore(accountService: accountService, tokenRefreshStore: tokenRefreshStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.refreshSignInStatus(now: Date(timeIntervalSince1970: 1_788_480_000))

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(store.accountStatus.signInSummary?.isTodaySigned, true)
        XCTAssertEqual(tokenRefreshStore.lastRefreshDate(accountID: "10001"), Date(timeIntervalSince1970: 1_788_480_000))
        XCTAssertEqual(store.successMessage, "签到状态已刷新")
    }

    @MainActor
    func testRefreshSignInStatusUsesStructuredExpiredRetcodeWithoutLegacyMessage() async {
        let accountService = MockAccountSessionService()
        accountService.refreshSignInStatusResults = [
            .failure(AccountSessionError.apiFailureResponse(retcode: -100, message: "session rejected")),
            .success(Self.signedInStatus(isTodaySigned: true))
        ]
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        let store = AppStore(accountService: accountService, tokenRefreshStore: tokenRefreshStore)
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.refreshSignInStatus(now: Date(timeIntervalSince1970: 1_788_480_000))

        XCTAssertEqual(accountService.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(store.accountStatus.signInSummary?.isTodaySigned, true)
        XCTAssertFalse(store.accountNeedsReauthentication)
    }

    @MainActor
    func testRefreshMarksSessionExpiredOnlyAfterRenewalAndSecondRejection() async throws {
        let service = MockAccountSessionService()
        let cached = Self.signedInStatus(isTodaySigned: false)
        service.loadStatusResult = cached
        service.refreshLoginTokensResult = cached
        service.refreshSignInStatusResults = [
            .failure(AccountSessionError.apiFailureResponse(retcode: -100, message: "rejected")),
            .failure(AccountSessionError.apiFailureResponse(retcode: -101, message: "rejected again"))
        ]
        let suite = "AccountSessionStateTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let tokenStore = UserDefaultsAccountTokenRefreshStore(defaults: defaults)
        let autoStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60), accountID: "10001", uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let store = AppStore(accountService: service, autoSignInStore: autoStore, tokenRefreshStore: tokenStore)
        store.accountStatus = cached

        await store.refreshSignInStatus(now: now)

        XCTAssertTrue(store.accountNeedsReauthentication)
        XCTAssertEqual(store.accountStatus, cached)
        XCTAssertTrue(tokenStore.needsReauthentication(accountID: "10001"))
        XCTAssertFalse(tokenStore.needsReauthentication(accountID: "another-account"))
        XCTAssertEqual(service.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(service.refreshLoginTokensCallCount, 1)
        XCTAssertNil(store.accountVerification)

        let reopened = AppStore(
            accountService: service, autoSignInStore: autoStore,
            tokenRefreshStore: UserDefaultsAccountTokenRefreshStore(defaults: defaults)
        )
        await reopened.load(autoRefreshRemoteMetadata: false, now: now)
        await reopened.refreshSignInStatus(now: now)
        await reopened.runAutomaticSignInCheck(now: now)

        XCTAssertTrue(reopened.accountNeedsReauthentication)
        XCTAssertEqual(reopened.accountStatus, cached)
        XCTAssertEqual(service.refreshSignInStatusCallCount, 2)
        XCTAssertEqual(service.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(service.claimDailyRewardCallCount, 0)
    }

    @MainActor
    func testAutoSignInPausesOnExpiredSessionAndResumesAfterConfirmedQrLogin() async {
        let service = MockAccountSessionService()
        let cached = Self.signedInStatus(isTodaySigned: false)
        service.refreshSignInStatusResults = [.failure(AccountSessionError.apiFailureResponse(retcode: -100, message: "expired"))]
        service.tokenRefreshError = AccountSessionError.apiFailureResponse(retcode: -100, message: "renewal rejected")
        let tokenStore = MockAccountTokenRefreshStore()
        let autoStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        tokenStore.setLastRefreshDate(now, accountID: "10001")
        autoStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60), accountID: "10001", uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let store = AppStore(accountService: service, autoSignInStore: autoStore, tokenRefreshStore: tokenStore)
        store.accountStatus = cached

        await store.runAutomaticSignInCheck(now: now)
        await store.runAutomaticSignInCheck(now: now)

        XCTAssertTrue(store.accountNeedsReauthentication)
        XCTAssertEqual(service.refreshSignInStatusCallCount, 1)
        XCTAssertEqual(service.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(service.claimDailyRewardCallCount, 0)

        service.tokenRefreshError = nil
        service.completeQrLoginResult = cached
        service.refreshSignInStatusResult = cached
        service.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let sessionID = UUID()
        store.qrLoginSessionID = sessionID
        store.confirmedQrLoginSessionID = sessionID
        store.confirmedQrLoginResult = QrLoginResultPayload(
            status: "Confirmed", tokens: [QrLoginToken(tokenType: 1, token: "dummy")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid", nickname: nil)
        )
        await store.finishConfirmedQrLogin(sessionID: sessionID, now: now)

        XCTAssertFalse(store.accountNeedsReauthentication)
        XCTAssertFalse(tokenStore.needsReauthentication(accountID: "10001"))
        XCTAssertEqual(service.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.successMessage, "自动签到完成")
    }

    @MainActor
    func testExpiredCookieWithTemporaryRenewalFailureDoesNotRequireQrLogin() async {
        let service = MockAccountSessionService()
        service.refreshSignInStatusResults = [.failure(AccountSessionError.apiFailureResponse(retcode: -100, message: "expired"))]
        service.tokenRefreshError = AccountSessionError.apiFailureResponse(retcode: -1, message: "系统请求失败，请返回重试")
        let store = AppStore(accountService: service, tokenRefreshStore: MockAccountTokenRefreshStore())
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.refreshSignInStatus()

        XCTAssertFalse(store.accountNeedsReauthentication)
        XCTAssertEqual(service.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(service.refreshSignInStatusCallCount, 1)
        XCTAssertTrue(store.errorMessage?.contains("系统请求失败") == true)
    }

    @MainActor
    func testVerificationResponseIsNotTreatedAsExpiredSession() async {
        let service = MockAccountSessionService()
        service.refreshSignInStatusResults = [.failure(AccountSessionError.apiFailureResponse(retcode: 1034, message: "请验证后重新登录"))]
        let store = AppStore(accountService: service, tokenRefreshStore: MockAccountTokenRefreshStore())
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.refreshSignInStatus()

        XCTAssertFalse(store.accountNeedsReauthentication)
        XCTAssertEqual(service.refreshLoginTokensCallCount, 0)
        XCTAssertTrue(store.errorMessage?.contains("请验证") == true)
    }

    @MainActor
    func testClaimDailyRewardRefreshesTokenAndRetriesOnceWhenLoginExpired() async {
        let accountService = MockAccountSessionService()
        accountService.claimDailyRewardResults = [
            .failure(AccountSessionError.apiFailure("cookie token 失效")),
            .success(Self.signedInStatus(isTodaySigned: true))
        ]
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshLoginTokensResult = Self.signedInStatus(isTodaySigned: false)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let tokenRefreshStore = MockAccountTokenRefreshStore()
        let store = AppStore(
            accountService: accountService,
            autoSignInStore: autoSignInStore,
            tokenRefreshStore: tokenRefreshStore
        )
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.claimDailyReward(now: Date(timeIntervalSince1970: 1_788_480_000))

        XCTAssertEqual(accountService.claimDailyRewardCallCount, 2)
        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 2)
        XCTAssertEqual(store.accountStatus.signInSummary?.isTodaySigned, true)
        XCTAssertEqual(store.successMessage, "签到完成")
    }

    @MainActor
    func testLoadDoesNotRepeatAutoSignInAfterAttemptToday() async {
        let accountService = MockAccountSessionService()
        accountService.loadStatusResult = Self.signedInStatus(isTodaySigned: false)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        autoSignInStore.setCompletedDay("cn_gf01:2026-09-04", accountID: "10001", uid: "100000001")
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        let now = Date(timeIntervalSince1970: 1_788_480_000)

        await store.load(autoRefreshRemoteMetadata: false, now: now)

        XCTAssertEqual(accountService.refreshLoginTokensCallCount, 0)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 0)
    }

    @MainActor
    func testFinishConfirmedQrLoginRunsAutoSignInWhenEnabled() async {
        let result = QrLoginResultPayload(
            status: "Confirmed",
            tokens: [QrLoginToken(tokenType: 1, token: "stoken-value")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid-value", nickname: "旅行者")
        )
        let accountService = MockAccountSessionService()
        accountService.completeQrLoginResult = Self.signedInStatus(isTodaySigned: false)
        accountService.refreshSignInStatusResult = Self.signedInStatus(isTodaySigned: false)
        accountService.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 4, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60),
            accountID: "10001",
            uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-04")
        )
        let store = AppStore(accountService: accountService, autoSignInStore: autoSignInStore)
        let sessionID = UUID()
        store.qrLoginSessionID = sessionID
        store.confirmedQrLoginResult = result
        store.confirmedQrLoginSessionID = sessionID

        await store.finishConfirmedQrLogin(sessionID: sessionID, now: now)

        XCTAssertEqual(accountService.completeQrLoginResultCallCount, 1)
        XCTAssertEqual(accountService.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.successMessage, "自动签到完成")
    }

    @MainActor
    func testStartQrLoginClearsStructuredVerificationState() async {
        let accountService = MockAccountSessionService()
        accountService.startQrLoginResult = QrLoginSession(
            qrURL: URL(string: "https://example.com/qr")!,
            ticket: "ticket-1"
        )
        let store = AppStore(accountService: accountService)
        store.accountVerification = AccountVerificationState(
            message: "需要验证",
            url: HoYoConstants.signInVerificationURL,
            payload: SignInResultPayload(success: 0, riskCode: -5003, gt: nil, challenge: nil),
            webContext: nil
        )

        await store.startQrLogin()

        XCTAssertNil(store.accountVerification)
        XCTAssertEqual(store.qrLoginState, .waiting)
        XCTAssertEqual(store.qrLoginSession?.ticket, "ticket-1")
    }

    @MainActor
    func testCanceledQrLoginIgnoresLateConfirmedQueryResult() async throws {
        let confirmed = QrLoginResultPayload(
            status: "Confirmed",
            tokens: [QrLoginToken(tokenType: 1, token: "stoken-value")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid-value", nickname: "旅行者")
        )
        let queryStarted = expectation(description: "QR query started")
        let deferredQuery = DeferredQrLoginQuery()
        let accountService = MockAccountSessionService()
        accountService.startQrLoginResult = QrLoginSession(
            qrURL: URL(string: "https://example.com/qr")!,
            ticket: "ticket-1"
        )
        accountService.queryQrLoginHandler = { _ in
            queryStarted.fulfill()
            return await deferredQuery.wait()
        }
        let store = AppStore(accountService: accountService)
        await store.startQrLogin()
        let sessionID = try XCTUnwrap(store.qrLoginSessionID)

        let queryTask = Task {
            await store.queryQrLogin(ticket: "ticket-1", sessionID: sessionID)
        }
        await fulfillment(of: [queryStarted], timeout: 1)
        store.cancelQrLogin(sessionID: sessionID)
        await deferredQuery.resume(with: confirmed)
        await queryTask.value

        XCTAssertNil(store.qrLoginSession)
        XCTAssertNil(store.qrLoginSessionID)
        XCTAssertNil(store.confirmedQrLoginResult)
        XCTAssertNil(store.confirmedQrLoginSessionID)
        XCTAssertEqual(store.qrLoginState, .canceled)
        XCTAssertEqual(accountService.completeQrLoginResultCallCount, 0)
    }

    @MainActor
    func testAutomaticSignInContinuesWithExistingSessionWhenScheduledRenewalFails() async {
        let service = MockAccountSessionService()
        service.refreshError = AccountSessionError.apiFailureResponse(retcode: -1, message: "系统请求失败，请返回重试")
        service.refreshSignInStatusResults = [.success(Self.signedInStatus(isTodaySigned: false))]
        service.claimDailyRewardResult = Self.signedInStatus(isTodaySigned: true)
        let autoSignInStore = MockAutoSignInStore(isEnabled: true)
        let now = Self.cnDate(year: 2026, month: 9, day: 5, hour: 10)
        autoSignInStore.setScheduledAttemptDate(
            now.addingTimeInterval(-60), accountID: "10001", uid: "100000001",
            serverDay: Self.scheduledAttemptIdentifier("cn_gf01:2026-09-05")
        )
        let store = AppStore(accountService: service, autoSignInStore: autoSignInStore, tokenRefreshStore: MockAccountTokenRefreshStore())
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.runAutomaticSignInCheck(now: now)

        XCTAssertEqual(service.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(service.refreshSignInStatusCallCount, 1)
        XCTAssertEqual(service.claimDailyRewardCallCount, 1)
        XCTAssertEqual(store.successMessage, "自动签到完成")
    }

    @MainActor
    func testManualSignInDoesNotRetryFailedRenewalWhenExistingSessionIsExpired() async {
        let service = MockAccountSessionService()
        service.refreshError = AccountSessionError.apiFailureResponse(retcode: -1, message: "系统请求失败，请返回重试")
        service.refreshSignInStatusResults = [.failure(AccountSessionError.apiFailureResponse(retcode: -100, message: "expired"))]
        let store = AppStore(accountService: service, autoSignInStore: MockAutoSignInStore(isEnabled: false), tokenRefreshStore: MockAccountTokenRefreshStore())
        store.accountStatus = Self.signedInStatus(isTodaySigned: false)

        await store.claimDailyReward(now: Self.cnDate(year: 2026, month: 9, day: 5, hour: 10))

        XCTAssertEqual(service.refreshLoginTokensCallCount, 1)
        XCTAssertEqual(service.refreshSignInStatusCallCount, 1)
        XCTAssertEqual(service.claimDailyRewardCallCount, 0)
        XCTAssertTrue(store.errorMessage?.contains("系统请求失败") == true)
    }

    @MainActor
    func testConfirmedQrLoginSyncsRolesAndSignInWhenLTokenServiceFails() async throws {
        let metadataStore = MockMetadataStore(metadata: nil)
        let secretStore = RecordingSecretStore(accountID: "unused", secrets: AccountSecrets(
            stuid: "unused", stoken: "unused", mid: "unused", cookieToken: nil, ltoken: nil
        ))
        AccountSessionURLProtocol.requestHandler = { request in
            let body: String
            switch request.url?.path() {
            case "/account/ma-cn-session/app/exchange":
                let fields = try JSONSerialization.jsonObject(with: request.capturedBodyData ?? Data()) as? [String: Any]
                if fields?["dst_token_type"] as? Int == 4 {
                    body = #"{"retcode":0,"message":"OK","data":{"token":{"token_type":4,"token":"new-cookie"},"user_info":{"aid":10001}}}"#
                } else {
                    body = #"{"retcode":-1,"message":"系统请求失败，请返回重试","data":null}"#
                }
            case "/binding/api/getUserGameRolesByCookie", "/event/luna/home", "/event/luna/info":
                XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "account_id_v2=10001;account_mid_v2=mid-value;cookie_token_v2=new-cookie")
                switch request.url?.lastPathComponent {
                case "getUserGameRolesByCookie":
                    body = #"{"retcode":0,"message":"OK","data":{"list":[{"game_biz":"hk4e_cn","game_uid":"100000001","region":"cn_gf01","nickname":"Traveler","level":60}]}}"#
                case "home":
                    body = #"{"retcode":0,"message":"OK","data":{"month":11,"awards":[]}}"#
                default:
                    body = #"{"retcode":0,"message":"OK","data":{"total_sign_day":10,"today":"2026-11-27","is_sign":true}}"#
                }
            case "/user/wapi/getUserFullInfo":
                body = #"{"retcode":0,"message":"OK","data":{"user_info":{"nickname":"Traveler"}}}"#
            default:
                throw URLError(.unsupportedURL)
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        defer { AccountSessionURLProtocol.requestHandler = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AccountSessionURLProtocol.self]
        let httpClient = HoYoHTTPClient(session: URLSession(configuration: configuration))
        let service = LocalAccountSessionService(
            metadataStore: metadataStore, secretStore: secretStore,
            passportClient: MiHoYoPassportClient(httpClient: httpClient),
            userClient: MiHoYoUserClient(httpClient: httpClient),
            bindingClient: MiHoYoBindingClient(httpClient: httpClient),
            signInClient: GenshinSignInClient(httpClient: httpClient)
        )
        let status = try await service.completeQrLogin(result: QrLoginResultPayload(
            status: "Confirmed", tokens: [QrLoginToken(tokenType: 1, token: "stoken-value")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid-value", nickname: nil)
        ))
        XCTAssertTrue(status.isSignedIn)
        XCTAssertEqual(status.selectedRole?.uid, "100000001")
        XCTAssertEqual(status.signInSummary?.isTodaySigned, true)
        XCTAssertEqual(service.loadStatus(), status)
        XCTAssertNil(try secretStore.load(accountID: "10001")?.ltoken)
        XCTAssertEqual(try secretStore.load(accountID: "10001")?.cookieToken, "new-cookie")
    }

    @MainActor
    func testRefreshLoginTokensKeepsOldSecretsWhenCandidateSummaryFails() async throws {
        let accountID = "10001"
        let oldSecrets = AccountSecrets(
            stuid: accountID,
            stoken: "stoken-value",
            mid: "mid-value",
            cookieToken: "old-cookie",
            ltoken: "old-ltoken"
        )
        let metadataStore = MockMetadataStore(metadata: AccountMetadata(
            account: MiHoYoAccount(accountID: accountID, mid: "mid-value", nickname: "旅行者"),
            selectedRole: GenshinRole(uid: "100000001", region: "cn_gf01", nickname: "空", level: 60, isSelected: true),
            lastSummary: nil
        ))
        let secretStore = RecordingSecretStore(accountID: accountID, secrets: oldSecrets)
        AccountSessionURLProtocol.requestHandler = { request in
            let path = request.url?.path() ?? ""
            let body: String
            let statusCode: Int
            switch path {
            case "/account/ma-cn-session/app/exchange":
                statusCode = 200
                let fields = try JSONSerialization.jsonObject(with: request.capturedBodyData ?? Data()) as? [String: Any]
                if fields?["dst_token_type"] as? Int == 4 {
                    body = #"{"retcode":0,"message":"OK","data":{"token":{"token_type":4,"token":"new-cookie"}}}"#
                } else {
                    body = #"{"retcode":0,"message":"OK","data":{"token":{"token_type":2,"token":"new-ltoken"}}}"#
                }
            default:
                statusCode = 500
                body = #"{"message":"summary unavailable"}"#
            }
            return (HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        defer { AccountSessionURLProtocol.requestHandler = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AccountSessionURLProtocol.self]
        let httpClient = HoYoHTTPClient(session: URLSession(configuration: configuration))
        let service = LocalAccountSessionService(
            metadataStore: metadataStore,
            secretStore: secretStore,
            passportClient: MiHoYoPassportClient(httpClient: httpClient),
            signInClient: GenshinSignInClient(httpClient: httpClient)
        )

        do {
            _ = try await service.refreshLoginTokens()
            XCTFail("Expected candidate summary validation to fail")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("HTTP 500"))
        }

        XCTAssertEqual(try secretStore.load(accountID: accountID), oldSecrets)
        XCTAssertEqual(secretStore.saveCallCount, 0)
    }

    @MainActor
    func testTokenRefreshCannotRestoreAccountAfterSignOut() async throws {
        let accountID = "10001"
        let metadataStore = MockMetadataStore(metadata: AccountMetadata(
            account: MiHoYoAccount(accountID: accountID, mid: "mid-value", nickname: nil),
            selectedRole: GenshinRole(uid: "100000001", region: "cn_gf01", nickname: "空", level: 60, isSelected: true),
            lastSummary: nil
        ))
        let secretStore = RecordingSecretStore(accountID: accountID, secrets: AccountSecrets(
            stuid: accountID, stoken: "stoken-value", mid: "mid-value", cookieToken: "old-cookie", ltoken: nil
        ))
        AccountSessionURLProtocol.requestHandler = { request in
            let body: String
            switch request.url?.path() {
            case "/account/ma-cn-session/app/exchange":
                body = #"{"retcode":0,"message":"OK","data":{"token":{"token":"new-token"}}}"#
            case "/event/luna/home":
                body = #"{"retcode":0,"message":"OK","data":{"month":11,"awards":[]}}"#
            case "/event/luna/info":
                body = #"{"retcode":0,"message":"OK","data":{"total_sign_day":10,"today":"2026-11-27","is_sign":true}}"#
            default:
                throw URLError(.unsupportedURL)
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        defer { AccountSessionURLProtocol.requestHandler = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AccountSessionURLProtocol.self]
        let httpClient = HoYoHTTPClient(session: URLSession(configuration: configuration))
        let userClient = CallbackUserProfileClient()
        let service = LocalAccountSessionService(
            metadataStore: metadataStore, secretStore: secretStore,
            passportClient: MiHoYoPassportClient(httpClient: httpClient), userClient: userClient,
            signInClient: GenshinSignInClient(httpClient: httpClient)
        )
        userClient.onLoad = { [weak service] in
            _ = try service?.signOut()
        }

        do {
            _ = try await service.refreshLoginTokens()
            XCTFail("Expected in-flight refresh to be discarded after sign out")
        } catch is CancellationError {
            XCTAssertFalse(service.loadStatus().isSignedIn)
        }
        XCTAssertNil(try secretStore.load(accountID: accountID))
        XCTAssertNil(try metadataStore.load())
        XCTAssertEqual(secretStore.saveCallCount, 0)
    }

    @MainActor
    func testFinishConfirmedQrLoginFailureDoesNotMarkQrCodeFailed() async {
        let result = QrLoginResultPayload(
            status: "Confirmed",
            tokens: [QrLoginToken(tokenType: 1, token: "stoken-value")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid-value", nickname: "旅行者")
        )
        let accountService = MockAccountSessionService()
        accountService.completeError = AccountSessionError.apiFailure("登录状态失效，请重新登录")
        let store = AppStore(accountService: accountService)
        let sessionID = UUID()
        store.qrLoginSessionID = sessionID
        store.confirmedQrLoginResult = result
        store.confirmedQrLoginSessionID = sessionID
        store.qrLoginState = .confirmed

        await store.finishConfirmedQrLogin(sessionID: sessionID)

        XCTAssertEqual(store.qrLoginState, .confirmed)
        XCTAssertEqual(store.errorMessage, "登录已确认，但同步账号数据失败：接口返回错误：登录状态失效，请重新登录")
    }

    @MainActor
    func testFinishConfirmedQrLoginShowsSyncStepFailure() async {
        let result = QrLoginResultPayload(
            status: "Confirmed",
            tokens: [QrLoginToken(tokenType: 1, token: "stoken-value")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid-value", nickname: "旅行者")
        )
        let accountService = MockAccountSessionService()
        accountService.completeError = AccountSessionError.stepFailed("获取 CookieToken", "接口返回错误：登录状态失效，请重新登录")
        let store = AppStore(accountService: accountService)
        let sessionID = UUID()
        store.qrLoginSessionID = sessionID
        store.confirmedQrLoginResult = result
        store.confirmedQrLoginSessionID = sessionID
        store.qrLoginState = .confirmed

        await store.finishConfirmedQrLogin(sessionID: sessionID)

        XCTAssertEqual(store.errorMessage, "登录已确认，但同步账号数据失败：获取 CookieToken失败：接口返回错误：登录状态失效，请重新登录")
    }

    @MainActor
    func testConfirmedQrLoginSyncCanRetryWithoutCreatingANewQRCode() async {
        let result = QrLoginResultPayload(
            status: "Confirmed",
            tokens: [QrLoginToken(tokenType: 1, token: "stoken-value")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid-value", nickname: "旅行者")
        )
        let accountService = MockAccountSessionService()
        accountService.completeError = AccountSessionError.apiFailure("temporary failure")
        let store = AppStore(accountService: accountService)
        let sessionID = UUID()
        store.qrLoginSessionID = sessionID
        store.confirmedQrLoginResult = result
        store.confirmedQrLoginSessionID = sessionID
        store.qrLoginState = .confirmed

        await store.finishConfirmedQrLogin(sessionID: sessionID)

        XCTAssertTrue(store.canRetryConfirmedQrLoginSync)
        XCTAssertNotNil(store.confirmedQrLoginResult)

        accountService.completeError = nil
        accountService.completeQrLoginResult = Self.signedInStatus(isTodaySigned: false)
        await store.retryConfirmedQrLoginSync()

        XCTAssertEqual(accountService.completeQrLoginResultCallCount, 2)
        XCTAssertNil(store.confirmedQrLoginResult)
        XCTAssertTrue(store.accountStatus.isSignedIn)
        XCTAssertFalse(store.canRetryConfirmedQrLoginSync)
    }

    @MainActor
    func testConfirmedQrLoginRetrySurvivesUnrelatedGlobalMessageChanges() async {
        let result = QrLoginResultPayload(
            status: "Confirmed",
            tokens: [QrLoginToken(tokenType: 1, token: "stoken-value")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid-value", nickname: "旅行者")
        )
        let accountService = MockAccountSessionService()
        accountService.completeError = AccountSessionError.apiFailure("temporary failure")
        let store = AppStore(accountService: accountService)
        let sessionID = UUID()
        store.qrLoginSessionID = sessionID
        store.confirmedQrLoginResult = result
        store.confirmedQrLoginSessionID = sessionID
        store.qrLoginState = .confirmed

        await store.finishConfirmedQrLogin(sessionID: sessionID)
        store.errorMessage = "另一个功能的错误"

        XCTAssertNotNil(store.qrLoginSyncError)
        XCTAssertTrue(store.canRetryConfirmedQrLoginSync)
    }

    @MainActor
    func testFinishConfirmedQrLoginCancellationKeepsPendingResultForRetry() async {
        let result = QrLoginResultPayload(
            status: "Confirmed",
            tokens: [QrLoginToken(tokenType: 1, token: "stoken-value")],
            userInfo: QrLoginUserInfo(aid: "10001", mid: "mid-value", nickname: "旅行者")
        )
        let accountService = MockAccountSessionService()
        accountService.completeError = CancellationError()
        let store = AppStore(accountService: accountService)
        let sessionID = UUID()
        store.qrLoginSessionID = sessionID
        store.confirmedQrLoginResult = result
        store.confirmedQrLoginSessionID = sessionID
        store.qrLoginState = .confirmed

        await store.finishConfirmedQrLogin(sessionID: sessionID)

        XCTAssertEqual(store.qrLoginState, .confirmed)
        XCTAssertNotNil(store.confirmedQrLoginResult)
        XCTAssertEqual(store.errorMessage, "登录已确认，正在同步账号数据，请稍候。")
    }

    @MainActor
    func testSignOutKeepsMetadataWhenSecretDeleteFails() throws {
        let metadata = AccountMetadata(
            account: MiHoYoAccount(accountID: "10001", mid: "mid", nickname: "旅行者"),
            selectedRole: GenshinRole(uid: "100000001", region: "cn_gf01", nickname: "空", level: 60, isSelected: true),
            lastSummary: nil
        )
        let metadataStore = MockMetadataStore(metadata: metadata)
        let secretStore = MockSecretStore(
            secretsByAccountID: [
                "10001": AccountSecrets(stuid: "10001", stoken: "stoken", mid: "mid", cookieToken: nil, ltoken: nil)
            ],
            deleteError: AccountSessionError.localStorageUnavailable("fixture delete failure")
        )
        let service = LocalAccountSessionService(metadataStore: metadataStore, secretStore: secretStore)

        XCTAssertThrowsError(try service.signOut()) { error in
            guard case AccountSessionError.localStorageUnavailable("fixture delete failure") = error else {
                return XCTFail("Expected localStorageUnavailable, got \\(error)")
            }
        }
        XCTAssertEqual(metadataStore.clearCallCount, 0)
        XCTAssertEqual(try metadataStore.load()?.account.accountID, "10001")
    }

    private static var cnCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 60 * 60)!
        return calendar
    }

    private static func cnDate(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0) -> Date {
        cnCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private static func scheduledAttemptIdentifier(
        _ serverDay: String,
        window: AutoSignInWindow = .morning
    ) -> String {
        AutoSignInSettings.scheduledAttemptIdentifier(serverDay: serverDay, window: window)
    }

    private static func signedInStatus(isTodaySigned: Bool) -> LocalAccountStatus {
        LocalAccountStatus(
            isSignedIn: true,
            nickname: "旅行者",
            accountID: "10001",
            selectedRole: GenshinRole(uid: "100000001", region: "cn_gf01", nickname: "空", level: 60, isSelected: true),
            signInSummary: SignInSummary(uid: "100000001", month: 9, totalSignDay: isTodaySigned ? 3 : 2, isTodaySigned: isTodaySigned, rewards: []),
            sessionMessage: nil,
            lastCheckInDate: nil
        )
    }

    private static func resignInfo(canResign: Bool, signed: Bool = false) -> SignInResignInfoPayload {
        SignInResignInfoPayload(
            resignCountDaily: canResign ? 0 : 1,
            resignCountMonthly: canResign ? 1 : 3,
            resignLimitDaily: 1,
            resignLimitMonthly: 3,
            signCountMissed: canResign ? 2 : 0,
            coinCount: canResign ? 5 : 0,
            coinCost: 1,
            rule: "rule",
            signed: signed,
            signDays: 7,
            cost: 0,
            monthQualityCount: 0,
            qualityCount: 0
        )
    }
}

private final class MockMetadataStore: AccountMetadataStoring {
    private var metadata: AccountMetadata?
    private(set) var clearCallCount = 0

    init(metadata: AccountMetadata? = nil) {
        self.metadata = metadata
    }

    func load() throws -> AccountMetadata? {
        metadata
    }

    func save(_ metadata: AccountMetadata) throws {
        self.metadata = metadata
    }

    func clear() throws {
        clearCallCount += 1
        metadata = nil
    }
}

@MainActor
private final class MockAccountSessionService: AccountSessionServicing {
    var startQrLoginResult: QrLoginSession?
    var queryQrLoginResult: QrLoginResultPayload?
    var queryQrLoginHandler: ((String) async throws -> QrLoginResultPayload)?
    var completeQrLoginResult: LocalAccountStatus = .signedOut
    var refreshSignInStatusResult: LocalAccountStatus = .signedOut
    var refreshLoginTokensResult: LocalAccountStatus?
    var claimDailyRewardResult: LocalAccountStatus = .signedOut
    var claimResignRewardResult: LocalAccountStatus = .signedOut
    var resignInfoResult: SignInResignInfoPayload?
    var resignInfoError: Error?
    var signOutResult: LocalAccountStatus = .signedOut
    var loadStatusResult: LocalAccountStatus = .signedOut
    var dailyNoteResult: DeskBridgeDailyNote?
    var dailyNoteHandler: (() async throws -> DeskBridgeDailyNote)?
    var dailyNoteError: Error?
    var verifyDeskDailyNoteError: Error?
    var verifyDeskDailyNoteResult = "server-retry-challenge"
    var startError: Error?
    var completeError: Error?
    var refreshError: Error?
    var tokenRefreshError: Error?
    var claimError: Error?
    var claimResignError: Error?
    var signOutError: Error?
    var webVerificationContext: SignInWebVerificationContext?
    var refreshSignInStatusResults: [Result<LocalAccountStatus, Error>] = []
    var claimDailyRewardResults: [Result<LocalAccountStatus, Error>] = []
    private(set) var refreshLoginTokensCallCount = 0
    private(set) var refreshSignInStatusCallCount = 0
    private(set) var claimDailyRewardCallCount = 0
    private(set) var claimResignRewardCallCount = 0
    private(set) var loadResignInfoCallCount = 0
    private(set) var completeQrLoginResultCallCount = 0
    private(set) var loadDailyNoteCallCount = 0
    private(set) var verifyDeskDailyNoteCallCount = 0
    private(set) var lastDeskDailyNoteChallengePath: String?
    private(set) var lastDailyNoteVerificationChallenge: String?

    func loadStatus() -> LocalAccountStatus { loadStatusResult }

    func startQrLogin() async throws -> QrLoginSession {
        if let startError { throw startError }
        guard let startQrLoginResult else {
            throw AccountSessionError.invalidResponse("missing startQrLoginResult")
        }
        return startQrLoginResult
    }

    func queryQrLoginResult(ticket: String) async throws -> QrLoginResultPayload {
        if let queryQrLoginHandler {
            return try await queryQrLoginHandler(ticket)
        }
        if let completeError { throw completeError }
        guard let queryQrLoginResult else {
            throw AccountSessionError.invalidResponse("missing queryQrLoginResult")
        }
        return queryQrLoginResult
    }

    func completeQrLogin(result: QrLoginResultPayload) async throws -> LocalAccountStatus {
        completeQrLoginResultCallCount += 1
        if let completeError { throw completeError }
        return completeQrLoginResult
    }

    func completeQrLogin(ticket: String) async throws -> LocalAccountStatus {
        if let completeError { throw completeError }
        return completeQrLoginResult
    }

    func refreshSignInStatus() async throws -> LocalAccountStatus {
        refreshSignInStatusCallCount += 1
        if !refreshSignInStatusResults.isEmpty {
            return try refreshSignInStatusResults.removeFirst().get()
        }
        if let refreshError { throw refreshError }
        return refreshSignInStatusResult
    }

    func claimDailyReward(verification: SignInVerificationResult?) async throws -> LocalAccountStatus {
        claimDailyRewardCallCount += 1
        if !claimDailyRewardResults.isEmpty {
            return try claimDailyRewardResults.removeFirst().get()
        }
        if let claimError { throw claimError }
        return claimDailyRewardResult
    }

    func loadResignInfo() async throws -> SignInResignInfoPayload {
        loadResignInfoCallCount += 1
        if let resignInfoError { throw resignInfoError }
        guard let resignInfoResult else {
            throw AccountSessionError.missingAccount
        }
        return resignInfoResult
    }

    func claimResignReward(verification: SignInVerificationResult?) async throws -> LocalAccountStatus {
        claimResignRewardCallCount += 1
        if let claimResignError { throw claimResignError }
        return claimResignRewardResult
    }

    func refreshLoginTokens() async throws -> LocalAccountStatus {
        refreshLoginTokensCallCount += 1
        if let tokenRefreshError { throw tokenRefreshError }
        if let refreshError { throw refreshError }
        return refreshLoginTokensResult ?? loadStatusResult
    }

    func signInWebVerificationContext() throws -> SignInWebVerificationContext {
        guard let webVerificationContext else {
            throw AccountSessionError.missingAccount
        }
        return webVerificationContext
    }

    func loadGachaRecords() async throws -> [GachaRecord] {
        []
    }

    func loadDeskDailyNote(verificationChallenge: String?) async throws -> DeskBridgeDailyNote {
        loadDailyNoteCallCount += 1
        lastDailyNoteVerificationChallenge = verificationChallenge
        if let dailyNoteHandler { return try await dailyNoteHandler() }
        if let dailyNoteError { throw dailyNoteError }
        guard let dailyNoteResult else {
            throw AccountSessionError.missingAccount
        }
        return dailyNoteResult
    }

    func verifyDeskDailyNote(
        _ verification: SignInVerificationResult,
        challengePath: String?
    ) async throws -> String {
        verifyDeskDailyNoteCallCount += 1
        lastDeskDailyNoteChallengePath = challengePath
        if let verifyDeskDailyNoteError { throw verifyDeskDailyNoteError }
        return verifyDeskDailyNoteResult
    }

    func signOut() throws -> LocalAccountStatus {
        if let signOutError { throw signOutError }
        return signOutResult
    }
}

private actor DeferredDailyNoteResult {
    private var continuation: CheckedContinuation<DeskBridgeDailyNote, Never>?
    private var bufferedResult: DeskBridgeDailyNote?
    private var requestStarted = false
    private var startedContinuation: CheckedContinuation<Void, Never>?

    func wait() async -> DeskBridgeDailyNote {
        requestStarted = true
        startedContinuation?.resume()
        startedContinuation = nil
        if let bufferedResult {
            self.bufferedResult = nil
            return bufferedResult
        }
        return await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilRequested() async {
        guard !requestStarted else { return }
        await withCheckedContinuation { startedContinuation = $0 }
    }

    func resume(_ result: DeskBridgeDailyNote) {
        if let continuation {
            self.continuation = nil
            continuation.resume(returning: result)
        } else {
            bufferedResult = result
        }
    }
}

private actor DeferredQrLoginQuery {
    private var continuation: CheckedContinuation<QrLoginResultPayload, Never>?
    private var bufferedResult: QrLoginResultPayload?

    func wait() async -> QrLoginResultPayload {
        if let bufferedResult {
            self.bufferedResult = nil
            return bufferedResult
        }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    func resume(with result: QrLoginResultPayload) {
        if let continuation {
            self.continuation = nil
            continuation.resume(returning: result)
        } else {
            bufferedResult = result
        }
    }
}

private final class RecordingSecretStore: AccountSecretStoring {
    private var secretsByAccountID: [String: AccountSecrets]
    private(set) var saveCallCount = 0

    init(accountID: String, secrets: AccountSecrets) {
        secretsByAccountID = [accountID: secrets]
    }

    func load(accountID: String) throws -> AccountSecrets? {
        secretsByAccountID[accountID]
    }

    func save(_ secrets: AccountSecrets, accountID: String) throws {
        saveCallCount += 1
        secretsByAccountID[accountID] = secrets
    }

    func delete(accountID: String) throws {
        secretsByAccountID.removeValue(forKey: accountID)
    }
}

@MainActor
private final class CallbackUserProfileClient: MiHoYoUserProfileLoading {
    var onLoad: (() throws -> Void)?

    func loadUserProfile(accountID: String) async throws -> MiHoYoUserProfile {
        try onLoad?()
        return MiHoYoUserProfile(nickname: nil, avatarURL: nil)
    }
}

private final class AccountSessionURLProtocol: URLProtocol {
    nonisolated(unsafe) static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let requestHandler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try requestHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private actor SleepCallRecorder {
    private var recordedCalls: [UInt64] = []

    var calls: [UInt64] {
        recordedCalls
    }

    func append(_ nanoseconds: UInt64) {
        recordedCalls.append(nanoseconds)
    }
}

private final class MockAutoSignInStore: AutoSignInStoring {
    var isEnabled: Bool
    private var completedDays: [String: String] = [:]
    private var failureDates: [String: Date] = [:]
    private var scheduledAttemptDates: [String: Date] = [:]

    init(isEnabled: Bool) {
        self.isEnabled = isEnabled
    }

    func completedDay(accountID: String, uid: String) -> String? {
        completedDays[key(accountID: accountID, uid: uid)]
    }

    func setCompletedDay(_ day: String, accountID: String, uid: String) {
        completedDays[key(accountID: accountID, uid: uid)] = day
    }

    func lastFailureDate(accountID: String, uid: String) -> Date? {
        failureDates[key(accountID: accountID, uid: uid)]
    }

    func setLastFailureDate(_ date: Date?, accountID: String, uid: String) {
        let key = key(accountID: accountID, uid: uid)
        if let date {
            failureDates[key] = date
        } else {
            failureDates.removeValue(forKey: key)
        }
    }

    func scheduledAttemptDate(accountID: String, uid: String, serverDay: String) -> Date? {
        scheduledAttemptDates[scheduledAttemptKey(accountID: accountID, uid: uid, serverDay: serverDay)]
    }

    func setScheduledAttemptDate(_ date: Date, accountID: String, uid: String, serverDay: String) {
        scheduledAttemptDates[scheduledAttemptKey(accountID: accountID, uid: uid, serverDay: serverDay)] = date
    }

    private func key(accountID: String, uid: String) -> String {
        "\(accountID).\(uid)"
    }

    private func scheduledAttemptKey(accountID: String, uid: String, serverDay: String) -> String {
        "\(accountID).\(uid).\(serverDay)"
    }
}

private final class MockAccountTokenRefreshStore: AccountTokenRefreshStoring {
    private var refreshDates: [String: Date] = [:]
    private var expiredAccountIDs: Set<String> = []

    func lastRefreshDate(accountID: String) -> Date? {
        refreshDates[accountID]
    }

    func setLastRefreshDate(_ date: Date, accountID: String) {
        refreshDates[accountID] = date
    }

    func needsReauthentication(accountID: String) -> Bool {
        expiredAccountIDs.contains(accountID)
    }

    func setNeedsReauthentication(_ required: Bool, accountID: String) {
        if required {
            expiredAccountIDs.insert(accountID)
        } else {
            expiredAccountIDs.remove(accountID)
        }
    }
}

private struct MockSecretStore: AccountSecretStoring {
    var secretsByAccountID: [String: AccountSecrets] = [:]
    var deleteError: Error?

    func load(accountID: String) throws -> AccountSecrets? {
        secretsByAccountID[accountID]
    }

    func save(_ secrets: AccountSecrets, accountID: String) throws {}

    func delete(accountID: String) throws {
        if let deleteError { throw deleteError }
    }
}
