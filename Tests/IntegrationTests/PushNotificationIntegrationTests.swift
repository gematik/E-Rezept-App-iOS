//
//  Copyright (Change Date see Readme), gematik GmbH
//
//  Licensed under the EUPL, Version 1.2 or - as soon they will be approved by the
//  European Commission – subsequent versions of the EUPL (the "Licence").
//  You may not use this work except in compliance with the Licence.
//
//  You find a copy of the Licence in the "Licence" file or at
//  https://joinup.ec.europa.eu/collection/eupl/eupl-text-eupl-12
//
//  Unless required by applicable law or agreed to in writing,
//  software distributed under the Licence is distributed on an "AS IS" basis,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either expressed or implied.
//  In case of changes by gematik find details in the "Readme" file.
//
//  See the Licence for the specific language governing permissions and limitations under the Licence.
//
//  *******
//
// For additional notes and disclaimer from gematik and in case of changes by gematik find details in the "Readme" file.
//

import AsyncHelpers
import Combine
import Dependencies
@testable import eRpFeatures
import eRpKit
import eRpLocalStorage
import FeatureCardWall
import FHIRClient
import Foundation
import HTTPClient
import HTTPClientLive
import IDP
import IDPLive
import Nimble
import PushNotificationCrypto
import Settings
import Sharing
import TestUtils
import TrustStore
import VAUClient
import XCTest

/// Runs the push-notification registration lifecycle against the live E-Rezept Fachdienst:
/// register → configure all channels on → configure a subset off → configure the rest off → deregister.
///
/// The pusher is always /// removed again, so the live server does not accumulate stale registrations.
final class PushNotificationIntegrationTests: XCTestCase {
    var environment: IntegrationTestsConfiguration!

    var appConfName: String?

    var serverEnvironmentKey: String? {
        environment.appConfiguration.name
    }

    override func setUp() {
        super.setUp()

        appConfName = ProcessInfo.processInfo.environment["APP_CONF"]
        environment = appConfName.flatMap { integrationTestsAppConfigurations[$0] }
            ?? integrationTestsEnvironmentDummy
    }

    let testProfileId = UUID()

    /// Synthetic APNs device token. A real token is unobtainable in a test process, and the eight leading
    /// zero bytes give the pushkey a `0000000000000000` prefix that no real token has - that prefix is
    /// what the opening sweep uses to recognise and delete leftovers from crashed runs. Random tail so
    /// concurrent runs (the signing identity is shared) never collide.
    let testPushkeyData = Data(repeating: 0, count: 8)
        + Data((0 ..< 24).map { _ in UInt8.random(in: UInt8.min ... UInt8.max) })

    static let testPushkeyPrefix = String(repeating: "0", count: 16)

    var testPushkey: String {
        testPushkeyData.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Live stack

    let memStorage = MemStorage()

    lazy var trustStoreSession: TrustStoreSession = DefaultTrustStoreSession(
        serverURL: environment.appConfiguration.erp,
        trustAnchor: environment.appConfiguration.trustAnchor,
        trustStoreStorage: memStorage,
        httpClient: DefaultHTTPClient(
            urlSessionConfiguration: .ephemeral,
            interceptors: [
                AdditionalHeaderInterceptor(additionalHeader: environment.appConfiguration.erpAdditionalHeader),
                LoggingInterceptor(log: .body),
            ]
        )
    )

    lazy var idpSession: IDPSession = {
        let schedulers = Schedulers(computeScheduler: DispatchQueue(label: "serial-test").eraseToAnyScheduler())

        let idpSessionConfiguration = DefaultIDPSession.Configuration(
            clientId: "eRezeptApp",
            redirectURI: environment.appConfiguration.redirectUri,
            extAuthRedirectURI: environment.appConfiguration.extAuthRedirectUri,
            discoveryURL: environment.appConfiguration.idp,
            scopes: environment.appConfiguration.idpDefaultScopes
        )

        return DefaultIDPSession(
            config: idpSessionConfiguration,
            storage: memStorage,
            schedulers: schedulers,
            httpClient: DefaultHTTPClient(
                urlSessionConfiguration: .ephemeral,
                interceptors: [
                    AdditionalHeaderInterceptor(additionalHeader: environment.appConfiguration.idpAdditionalHeader),
                    LoggingInterceptor(log: .body),
                ]
            ),
            trustStoreSession: trustStoreSession,
            extAuthRequestStorage: PersistentExtAuthRequestStorage()
        )
    }()

    lazy var vauSession: VAUSession = .init(
        vauServer: environment.appConfiguration.erp,
        vauAccessTokenProvider: idpSession.asVAUAccessTokenProvider(),
        vauStorage: memStorage,
        trustStoreSession: trustStoreSession
    )

    /// Captures the plaintext registration payload additional to `LoggingInterceptor`.
    /// `LoggingInterceptor` writes to the unified log, so this is the only way to assert on the body
    /// from the test itself.
    let payloadCapture = PusherRegistrationCaptureInterceptor()

    /// The push endpoints resolve against `appConfiguration.base` (the *inner* VAU request URL); the
    /// `VAUInterceptor` re-targets the outer request at `appConfiguration.erp`.
    lazy var fhirClient: FHIRClient = {
        let erpHttpClient = DefaultHTTPClient(
            urlSessionConfiguration: .ephemeral,
            interceptors: [
                AdditionalHeaderInterceptor(additionalHeader: environment.appConfiguration.erpAdditionalHeader),
                IDPInterceptor(session: idpSession),
                LoggingInterceptor(log: .body),
                // must sit before the VAU interceptor to see the request unencrypted
                payloadCapture,
                VAUInterceptor(vauSession: vauSession),
                AdditionalHeaderInterceptor(additionalHeader: environment.appConfiguration.erpAdditionalHeader),
                LoggingInterceptor(log: .body),
            ]
        )

        return FHIRClient(
            server: environment.appConfiguration.base,
            httpClient: erpHttpClient,
            // keep the receive queue off main, matching the sibling integration tests
            receiveQueue: DispatchQueue.global().eraseToAnyScheduler()
        )
    }()

    // MARK: - Test

    func testRegisterConfigureChannelsAndDeregisterCycle() async throws {
        try XCTSkipUnless(
            serverEnvironmentKey == "RU_DEV",
            "Push notification integration tests run only in RU_DEV"
        )
        guard let signer = environment.brainpool256r1Signer else {
            throw XCTSkip("Skip test because no signing entity available")
        }

        try await login(with: signer)

        let suiteName = "de.gematik.erp.pushIntegrationTests.\(UUID().uuidString)"
        let userDataStore = try makeUserDataStore(suiteName: suiteName)
        let storedGenerations = LockIsolated<[String: [KeyGeneration]]>([:])
        let appId = try XCTUnwrap(PushNotificationRegistrationService.appId())
        let client = fhirClient
        let pushkey = testPushkey
        let profileId = testProfileId

        addTeardownBlock {
            // Runs outside the `withDependencies` scope below, so it has to re-establish the client
            // override itself: the test value of `erpClientForProfile` traps.
            try? await withDependencies {
                $0.fhirClientServiceFactory.erpClientForProfile = { _ in client }
            } operation: {
                try await PushNotificationClient.liveValue.deletePusher(profileId, pushkey, appId)
            }
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        try await withDependencies { dependencies in
            dependencies.fhirClientServiceFactory.erpClientForProfile = { _ in client }
            // A real APNs token cannot be obtained here: `registerAndAwaitToken()` suspends on a
            // continuation until the AppDelegate posts a token, which never happens in a test process.
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { [testPushkeyData] in
                testPushkeyData
            }
            dependencies.userSessionProvider = makeUserSessionProvider()
            dependencies.userDataStore = userDataStore
            // Required even though the transport would fall back to `liveValue` anyway: a `DependencyKey`
            // without a `testValue` reports an issue on first access, which XCTest records as a failure.
            dependencies.pushNotificationClient = .liveValue
            dependencies.pushNotificationCryptoStorage = Self.inMemoryCryptoStorage(storedGenerations)
            // Real ISS generation and HKDF derivation — that is what the Fachdienst validates.
            dependencies.pushNotificationCrypto = .liveValue
            dependencies.uuid = UUIDGenerator { UUID() }
        } operation: {
            try await runLifecycle(appId: appId, userDataStore: userDataStore, generations: storedGenerations)
        }
    }
}

// MARK: - Lifecycle steps

extension PushNotificationIntegrationTests {
    private func runLifecycle(
        appId: String,
        userDataStore: UserDataStore,
        generations: LockIsolated<[String: [KeyGeneration]]>
    ) async throws {
        // The gateway comes from `userDataStore`, not from the harness config. A mismatch would mean the
        // lookup fell back to `defaultConfiguration` (TU under TEST_ENVIRONMENT).
        expect(userDataStore.appConfiguration.pushGateway) == environment.appConfiguration.pushGateway

        let push = PushNotificationClient.liveValue
        let service = PushNotificationRegistrationService.liveValue
        let allIds = PushNotificationRegistrationService.allChannelIds
        let subset = Array(allIds.prefix(3))
        let rest = allIds.filter { !subset.contains($0) }

        try await sweepStaleTestPushers(push, fallbackAppId: appId)

        do {
            try await stepRegister(service, push, generations: generations, allIds: allIds)
            try await stepConfigure(service, push, ids: allIds, enabled: true, expected: expected(allIds, .enabled))
            expect(Set(self.localChannels())) == Set(allIds)

            // A_27184 "spezifisch": absent channels keep their status (OpenAPI 1.2.0, POST /channels/v1).
            let mixed = expected(subset, .disabled).merging(expected(rest, .enabled)) { first, _ in first }
            try await stepConfigure(service, push, ids: subset, enabled: false, expected: mixed)
            expect(Set(self.localChannels())) == Set(rest)

            try await stepConfigure(service, push, ids: rest, enabled: false, expected: expected(allIds, .disabled))
            expect(self.localChannels()).to(beEmpty())

            try await stepDeregister(service, push, generations: generations)
        } catch {
            try? await push.deletePusher(testProfileId, testPushkey, appId)
            throw error
        }
    }

    /// A_27172 / A_27175: "FdV-Instanz registrieren" — `POST /pushers/v1/set`.
    private func stepRegister(
        _ service: PushNotificationRegistrationService,
        _ push: PushNotificationClient,
        generations: LockIsolated<[String: [KeyGeneration]]>,
        allIds: [String]
    ) async throws {
        let result = try await service.register(testProfileId)
        expect(result) == .registered

        let local = try XCTUnwrap(localRegistration(), "no local registration after register")
        expect(local.pushkey) == testPushkey
        expect(local.keyIdentifier).toNot(beEmpty())
        expect(local.channels).to(beEmpty())
        // A_27176 / A_27177: initial derivation happened and the generation was persisted.
        expect(generations.value[local.keyIdentifier]?.count) == 1

        // A_27664: the pusher is visible to the user.
        let pushkeys = try await push.getPushers(testProfileId).map(\.pushkey)
        expect(pushkeys).to(contain(testPushkey))

        // A_27193-02 says the FD stores `not_set` for every channel; OpenAPI 1.2.0 (GET /channels/v1)
        // says the default is `disabled`. Accept either — what matters is that nothing is live yet.
        try await expectChannels(push, expected(allIds, .notSet, .disabled), step: "after register")

        try assertRegistrationPayload(keyIdentifier: local.keyIdentifier)
    }

    /// Asserts the payload actually put on the wire by `POST /pushers/v1/set`.
    private func assertRegistrationPayload(keyIdentifier: String) throws {
        let body = try XCTUnwrap(payloadCapture.bodies.value.last, "no /pushers/v1/set request captured")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])

        expect(json["kind"] as? String) == "http"
        expect(json["pushkey"] as? String) == testPushkey
        // A_27168: app_id is the host bundle identifier.
        expect(json["app_id"] as? String) == PushNotificationRegistrationService.appId()

        let expectedGateway = try XCTUnwrap(environment.appConfiguration.pushGateway)
        let data = try XCTUnwrap(json["data"] as? [String: Any])
        expect(data["url"] as? String) == PushNotificationRegistrationService.pushGatewayURL(for: expectedGateway)

        let encryption = try XCTUnwrap(json["encryption"] as? [String: Any])
        expect(encryption["method"] as? String) == "aes-hmac-sha256"
        expect(encryption["key_identifier"] as? String) == keyIdentifier
        // A_27174: iss is a 32 byte (64 character) hex string, time_iss_created is "yyyy-MM".
        let iss = try XCTUnwrap(encryption["iss"] as? String)
        expect(iss.count) == 64
        expect(iss.allSatisfy(\.isHexDigit)).to(beTrue())
        let timeISSCreated = try XCTUnwrap(encryption["time_iss_created"] as? String)
        expect(timeISSCreated).to(match("^[0-9]{4}-[0-9]{2}$"))

        // A_27396: no personal data, in particular no KVNR, in the registration payload.
        let payload = try XCTUnwrap(String(data: body, encoding: .utf8))
        expect(payload).toNot(match("[A-Z][0-9]{9}"))
    }

    /// A_28210 / A_27666: channel configuration via `POST /channels/v1/{pushkey}`.
    private func stepConfigure(
        _ service: PushNotificationRegistrationService,
        _ push: PushNotificationClient,
        ids: [String],
        enabled: Bool,
        expected: [String: Set<ChannelState.Status>]
    ) async throws {
        try await service.configureChannel(testProfileId, ids, enabled)
        try await expectChannels(push, expected, step: "after configuring \(ids.count) channel(s) \(enabled)")
    }

    /// A_27184 "allgemein" / A_27197-01: `POST /pushers/v1/set` with `kind: null`.
    ///
    /// `GET /channels/v1/{pushkey}` is deliberately not called afterwards — A_27197-01 mandates that the
    /// channel status list is deleted but neither spec defines what a subsequent read returns, and the
    /// OpenAPI documents no 404 for that path.
    private func stepDeregister(
        _ service: PushNotificationRegistrationService,
        _ push: PushNotificationClient,
        generations: LockIsolated<[String: [KeyGeneration]]>
    ) async throws {
        let keyIdentifier = try XCTUnwrap(localRegistration()?.keyIdentifier, "no local registration")

        try await service.deregister(testProfileId)

        let pushkeys = try await push.getPushers(testProfileId).map(\.pushkey)
        expect(pushkeys).toNot(contain(testPushkey))
        expect(self.localRegistration()).to(beNil())
        expect(generations.value[keyIdentifier]).to(beNil())
    }
}

// MARK: - Helpers

extension PushNotificationIntegrationTests {
    private func login(with signer: Brainpool256r1Signer) async throws {
        let provider = IntegrationTestsIDPSessionTokenProvider(idpSession: idpSession, signer: signer)
        let bearerToken = try await provider.vauBearerToken.async()
        Swift.print("✅ Loaded vauBearerToken:", bearerToken)
    }

    /// Removes pushers left behind by a run that crashed before deregistering. Mirrors the precautionary
    /// `revokeConsent` in `ErxTaskFHIRDataStoreIntegrationTests.testConsentFlow`.
    private func sweepStaleTestPushers(_ push: PushNotificationClient, fallbackAppId: String) async throws {
        let pushers = try await push.getPushers(testProfileId)
        for pusher in pushers where pusher.pushkey.hasPrefix(Self.testPushkeyPrefix) {
            Swift.print("🧹 Removing stale test pusher:", pusher.pushkey)
            let appId = pusher.appId.isEmpty ? fallbackAppId : pusher.appId
            try? await push.deletePusher(testProfileId, pusher.pushkey, appId)
        }
    }

    /// Asserts the Fachdienst status of every channel the app knows about. Additional channels the FD
    /// advertises are logged rather than failed: the FD's channel set is not pinned anywhere in this repo.
    private func expectChannels(
        _ push: PushNotificationClient,
        _ expected: [String: Set<ChannelState.Status>],
        step: String
    ) async throws {
        let channels = try await push.getChannels(testProfileId, testPushkey)
        let byId = Dictionary(channels.map { ($0.id, $0.status) }) { first, _ in first }

        for (id, allowed) in expected {
            guard let status = byId[id] else {
                fail("\(step): the Fachdienst did not report channel \(id)")
                continue
            }
            if !allowed.contains(status) {
                fail("\(step): channel \(id) is \(status), expected one of \(allowed.map(\.rawValue).sorted())")
            }
        }

        let extras = Set(byId.keys).subtracting(expected.keys)
        if !extras.isEmpty {
            Swift.print("ℹ️ \(step): Fachdienst advertises channels unknown to the app:", extras.sorted())
        }
        Swift.print("ℹ️ \(step): statuses:", byId.mapValues(\.rawValue).sorted { $0.key < $1.key })
    }

    private func expected(_ ids: [String], _ allowed: ChannelState.Status...) -> [String: Set<ChannelState.Status>] {
        Dictionary(uniqueKeysWithValues: ids.map { ($0, Set(allowed)) })
    }

    private func localRegistration() -> PushNotificationRegistrationState? {
        @Shared(.pushNotificationRegistrations) var registrations
        return registrations[testProfileId.uuidString]
    }

    private func localChannels() -> [String] {
        localRegistration()?.channels ?? []
    }

    private func makeUserDataStore(suiteName: String) throws -> UserDataStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let store = UserDefaultsStore(userDefaults: defaults)
        try store.set(serverEnvironmentConfiguration: XCTUnwrap(serverEnvironmentKey))
        return store
    }

    /// `isAuthenticated()` is only a gate — the real authentication rides on `IDPInterceptor`. Wiring the
    /// genuine `DefaultLoginHandler` to the live IDP session keeps the check real instead of stubbing it.
    private func makeUserSessionProvider() -> UserSessionProvider {
        let container = DummySessionContainer()
        container.idpSessionLoginHandler = DefaultLoginHandler(
            idpSession: idpSession,
            signatureProvider: DefaultSecureEnclaveSignatureProvider(storage: memStorage)
        )
        return IntegrationTestsPushUserSessionProvider(profileId: testProfileId, session: container)
    }

    /// In-memory stand-in for the Keychain-backed storage: keeps the real derivation math while avoiding
    /// access-group/entitlement flakiness in the test host.
    private static func inMemoryCryptoStorage(
        _ store: LockIsolated<[String: [KeyGeneration]]>
    ) -> PushNotificationCryptoStorage {
        var storage = PushNotificationCryptoStorage()
        storage.storeKeyGeneration = { keyIdentifier, generation in
            store.withValue { generations in
                var kept = (generations[keyIdentifier] ?? []).filter { $0.yearMonth != generation.yearMonth }
                kept.append(generation)
                generations[keyIdentifier] = kept.sorted { $0.yearMonth < $1.yearMonth }
            }
        }
        storage.loadKeyGeneration = { keyIdentifier, timeMessageEncrypted in
            (store.value[keyIdentifier] ?? []).last { $0.yearMonth <= timeMessageEncrypted }
        }
        storage.loadAllKeyGenerations = { keyIdentifier in
            store.value[keyIdentifier] ?? []
        }
        storage.deleteKeyGenerations = { keyIdentifier, yearMonths in
            store.withValue { generations in
                let kept = (generations[keyIdentifier] ?? []).filter { !yearMonths.contains($0.yearMonth) }
                generations[keyIdentifier] = kept.isEmpty ? nil : kept
            }
        }
        return storage
    }
}

/// Records the body of every `POST /pushers/v1/set`. Placed before the `VAUInterceptor` in the chain, so
/// it observes the inner request while it is still plaintext.
final class PusherRegistrationCaptureInterceptor: Interceptor {
    let bodies = LockIsolated<[Data]>([])

    func intercept(chain: Chain) async throws -> HTTPResponse {
        if let url = chain.request.url,
           url.absoluteString.hasSuffix("pushers/v1/set"),
           let body = chain.request.httpBody {
            bodies.withValue { $0.append(body) }
        }
        return try await chain.proceed(request: chain.request)
    }
}

/// Serves the session this test logged in with, for the one profile it registers.
///
/// The session is authenticated, so handing it out for an id the test never logged in with would let
/// `isAuthenticated(_:)` (`PushNotificationRegistrationService.swift:148`) pass for the wrong profile.
/// The id is asserted rather than ignored so that a second profile — added, say, to cover
/// `reconcileAllPushkeysIfNeeded` — fails loudly instead of silently authenticating.
final class IntegrationTestsPushUserSessionProvider: UserSessionProvider {
    let profileId: UUID
    let session: UserSession

    init(profileId: UUID, session: UserSession) {
        self.profileId = profileId
        self.session = session
    }

    func userSession(for uuid: UUID) -> UserSession {
        if uuid != profileId {
            XCTFail("no session for profile \(uuid); this provider only serves \(profileId)")
        }
        return session
    }
}
