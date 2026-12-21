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

import Combine
import ConcurrencyExtras
import Dependencies
@testable import eRpFeatures
import eRpKit
import FHIRClient
import HTTPClient
import Nimble
import PushNotificationCrypto
import Sharing
import XCTest

/// The Fachdienst answer once the pusher is gone: 404 on `/channels/v1/{pushkey}`. At file scope so the
/// `@Sendable` dependency closures can throw it without crossing the test case's main-actor isolation.
private let pusherGoneError = FHIRClient.Error.http(FHIRClientHttpError(
    httpClientError: .httpError(URLError(URLError.Code(rawValue: HTTPStatusCode.notFound.rawValue))),
    operationOutcome: nil
))

@MainActor
final class PushNotificationRegistrationServiceTests: XCTestCase {
    static let testProfileId = UUID()
    static let testKeyIdentifier = UUID(uuidString: "f47ac10b-58cc-4372-a567-0e02b2c3d479")!

    var mockUserSessionProvider: UserSessionProviderMock!
    var mockUserSession: MockUserSession!
    var mockLoginHandler: LoginHandlerMock!
    var mockUserDataStore: UserDataStoreMock!

    override func invokeTest() {
        mockUserSessionProvider = UserSessionProviderMock()
        mockUserDataStore = UserDataStoreMock()
        // Selects an `AppConfiguration` whose `pushGateway` host is populated.
        mockUserDataStore.serverEnvironmentName = "RU"

        withDependencies { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.userDataStore = mockUserDataStore
        } operation: {
            super.invokeTest()
        }
    }

    override func setUp() {
        super.setUp()
        mockUserSession = MockUserSession()
        mockLoginHandler = LoginHandlerMock()
        mockUserSession.idpSessionLoginHandler = mockLoginHandler
        mockUserSessionProvider.userSessionForUuidUUIDUserSessionReturnValue = mockUserSession
    }

    private func authenticated(_ value: Bool) {
        mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
            Just(.success(value)).eraseToAnyPublisher()
    }

    // MARK: - register

    func testRegister_happyPath_postsPusherAndInitializesKeyChain() async throws {
        authenticated(true)

        let iss = Data([0x01, 0x02, 0x03, 0x04])
        let capturedRegistration = LockIsolated<PusherRegistration?>(nil)
        let capturedKeyChain = LockIsolated<CapturedKeyChain?>(nil)

        let result = try await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = {
                Data([0xAB, 0xCD, 0xEF])
            }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: iss, timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { iss, time, keyId in
                capturedKeyChain.setValue(CapturedKeyChain(iss: iss, time: time, keyId: keyId))
            }
            dependencies.pushNotificationClient.setPusher = { _, registration in
                capturedRegistration.setValue(registration)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.register(Self.testProfileId)
        }

        expect(result) == .registered

        let registration = try XCTUnwrap(capturedRegistration.value)
        expect(registration.pushkey) == "abcdef"
        expect(registration.initialSharedSecret) == "01020304"
        expect(registration.timeISSCreated) == "2023-10"
        expect(registration.keyIdentifier) == Self.testKeyIdentifier.uuidString
        expect(registration.appId) == "\(Bundle.main.bundleIdentifier ?? "").apns"
        expect(registration.pushGatewayURL).to(endWith("/push/v1/"))

        // Key chain is initialised with the same iss/time/keyIdentifier after the FD response.
        let keyChain = try XCTUnwrap(capturedKeyChain.value)
        expect(keyChain.iss) == iss
        expect(keyChain.time) == "2023-10"
        expect(keyChain.keyId) == Self.testKeyIdentifier.uuidString

        // The registration is persisted locally for later deregistration / channel config.
        @Shared(.pushNotificationRegistrations) var registrations
        let stored = try XCTUnwrap(registrations[Self.testProfileId.uuidString])
        expect(stored.keyIdentifier) == Self.testKeyIdentifier.uuidString
        expect(stored.pushkey) == "abcdef"
        expect(stored.channels).to(beEmpty())
    }

    func testRegister_notAuthenticated_doesNotCallFachdienst() async throws {
        authenticated(false)

        let setPusherCalled = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.pushNotificationClient.setPusher = { _, _ in
                setPusherCalled.setValue(true)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.register(Self.testProfileId)
        }

        expect(result) == .notAuthenticated
        expect(setPusherCalled.value) == false

        @Shared(.pushNotificationRegistrations) var registrations
        expect(registrations[Self.testProfileId.uuidString]).to(beNil())
    }

    func testRegister_permissionDenied_doesNotCallFachdienstOrInitKeyChain() async throws {
        authenticated(true)

        let setPusherCalled = LockIsolated(false)
        let initKeyChainCalled = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = {
                throw APNSRegistrationError.permissionDenied
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in
                initKeyChainCalled.setValue(true)
            }
            dependencies.pushNotificationClient.setPusher = { _, _ in
                setPusherCalled.setValue(true)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.register(Self.testProfileId)
        }

        expect(result) == .permissionDenied
        expect(setPusherCalled.value) == false
        expect(initKeyChainCalled.value) == false
    }

    // MARK: - registerAndSubscribeAllChannels

    func testRegisterAndSubscribeAllChannels_registersThenSubscribesAllChannels() async throws {
        authenticated(true)
        let capturedSetChannels = LockIsolated<[ChannelSubscription]>([])

        let result = try await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: Data([0x01]), timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in }
            dependencies.pushNotificationClient.setPusher = { _, _ in }
            dependencies.pushNotificationClient.setChannels = { _, _, channels in
                capturedSetChannels.setValue(channels)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.registerAndSubscribeAllChannels(Self.testProfileId)
        }

        expect(result) == .registeredAndSubscribed
        // The full static channel set is enabled in a single call.
        expect(capturedSetChannels.value.map(\.channelId)) == PushNotificationRegistrationService.allChannelIds
        expect(capturedSetChannels.value.allSatisfy(\.enabled)) == true

        // Local channels reflect the subscribed set.
        @Shared(.pushNotificationRegistrations) var registrations
        expect(registrations[Self.testProfileId.uuidString]?.channels) == PushNotificationRegistrationService
            .allChannelIds
    }

    func testRegisterAndSubscribeAllChannels_subscribeFails_returnsRegistered() async throws {
        authenticated(true)

        let result = try await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: Data([0x01]), timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in }
            dependencies.pushNotificationClient.setPusher = { _, _ in }
            dependencies.pushNotificationClient.setChannels = { _, _, _ in
                struct SubscribeError: Error {}
                throw SubscribeError()
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.registerAndSubscribeAllChannels(Self.testProfileId)
        }

        // Pusher registered, but the subscribe step failed → partial success reported as `.registered`.
        expect(result) == .registered
        @Shared(.pushNotificationRegistrations) var registrations
        expect(registrations[Self.testProfileId.uuidString]).toNot(beNil())
    }

    func testAllChannelIds_matchesUIChannelGrouping() {
        // The static list must cover exactly the ids behind the UI's 5 grouped toggles.
        let groupingIds = Set(PushNotificationChannelsDomain.ChannelID.allCases
            .flatMap(\.pushNotificationServiceChannelIds))
        expect(Set(PushNotificationRegistrationService.allChannelIds)) == groupingIds
    }

    func testRegisterAndSubscribeAllChannels_notAuthenticated_doesNotSubscribe() async throws {
        authenticated(false)
        let setChannelsCalled = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.pushNotificationClient.setChannels = { _, _, _ in setChannelsCalled.setValue(true) }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.registerAndSubscribeAllChannels(Self.testProfileId)
        }

        expect(result) == .notAuthenticated
        expect(setChannelsCalled.value) == false
    }

    // MARK: - registerAndSubscribeChannels

    func testRegisterAndSubscribeChannels_registersThenSubscribesOnlyGivenChannels() async throws {
        authenticated(true)
        let capturedSetChannels = LockIsolated<[ChannelSubscription]>([])
        let requested = ["erp.task.accept", "erp.task.close"]

        let result = try await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: Data([0x01]), timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in }
            dependencies.pushNotificationClient.setPusher = { _, _ in }
            dependencies.pushNotificationClient.setChannels = { _, _, channels in
                capturedSetChannels.setValue(channels)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue
                .registerAndSubscribeChannels(Self.testProfileId, requested)
        }

        expect(result) == .registeredAndSubscribed
        // Only the requested channels are enabled — not the full set.
        expect(capturedSetChannels.value.map(\.channelId)) == requested
        expect(capturedSetChannels.value.allSatisfy(\.enabled)) == true

        @Shared(.pushNotificationRegistrations) var registrations
        expect(registrations[Self.testProfileId.uuidString]?.channels) == requested
    }

    // MARK: - deregister

    func testDeregister_callsDeletePusherAndClearsLocalState() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "the-pushkey", channels: ["c1"])
        }

        let capturedPushkey = LockIsolated<String?>(nil)
        let purgedKeyIdentifier = LockIsolated<String?>(nil)

        try await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, pushkey, _ in
                capturedPushkey.setValue(pushkey)
            }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.deregister(Self.testProfileId)
        }

        expect(capturedPushkey.value) == "the-pushkey"
        // The obsolete key material is purged for the stored key identifier.
        expect(purgedKeyIdentifier.value) == "kid"
        expect(registrations[Self.testProfileId.uuidString]).to(beNil())
    }

    func testDeregister_whenNotRegistered_isNoOp() async throws {
        let deleteCalled = LockIsolated(false)

        try await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in
                deleteCalled.setValue(true)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.deregister(Self.testProfileId)
        }

        expect(deleteCalled.value) == false
    }

    // MARK: - deregisterAndPurgeOnProfileDeletion

    func testDeregisterAndPurgeOnProfileDeletion_authenticated_deletesPusherAndPurgesLocalState() async {
        authenticated(true)

        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "the-pushkey", channels: ["c1"])
        }

        let capturedPushkey = LockIsolated<String?>(nil)
        let purgedKeyIdentifier = LockIsolated<String?>(nil)

        await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, pushkey, _ in
                capturedPushkey.setValue(pushkey)
            }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
        } operation: {
            await PushNotificationRegistrationService.liveValue
                .deregisterAndPurgeOnProfileDeletion(Self.testProfileId)
        }

        expect(capturedPushkey.value) == "the-pushkey"
        expect(purgedKeyIdentifier.value) == "kid"
        expect(registrations[Self.testProfileId.uuidString]).to(beNil())
    }

    func testDeregisterAndPurgeOnProfileDeletion_notAuthenticated_purgesLocalStateWithoutFachdienstCall(
    ) async {
        authenticated(false)

        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "the-pushkey", channels: ["c1"])
        }

        let deleteCalled = LockIsolated(false)
        let purgedKeyIdentifier = LockIsolated<String?>(nil)

        await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in
                deleteCalled.setValue(true)
            }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
        } operation: {
            await PushNotificationRegistrationService.liveValue
                .deregisterAndPurgeOnProfileDeletion(Self.testProfileId)
        }

        // No tokens → no Fachdienst call; local key material must still disappear.
        expect(deleteCalled.value) == false
        expect(purgedKeyIdentifier.value) == "kid"
        expect(registrations[Self.testProfileId.uuidString]).to(beNil())
    }

    func testDeregisterAndPurgeOnProfileDeletion_fachdienstFails_stillPurgesLocalState() async {
        authenticated(true)

        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "the-pushkey", channels: ["c1"])
        }

        let purgedKeyIdentifier = LockIsolated<String?>(nil)

        await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in
                throw HTTPClientError.internalError("boom")
            }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
        } operation: {
            await PushNotificationRegistrationService.liveValue
                .deregisterAndPurgeOnProfileDeletion(Self.testProfileId)
        }

        // Best-effort: an orphaned pusher at the Fachdienst is acceptable, lingering key material is not.
        expect(purgedKeyIdentifier.value) == "kid"
        expect(registrations[Self.testProfileId.uuidString]).to(beNil())
    }

    func testDeregisterAndPurgeOnProfileDeletion_whenNotRegistered_isNoOp() async {
        let deleteCalled = LockIsolated(false)
        let purgeCalled = LockIsolated(false)

        await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in
                deleteCalled.setValue(true)
            }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { _ in
                purgeCalled.setValue(true)
            }
        } operation: {
            await PushNotificationRegistrationService.liveValue
                .deregisterAndPurgeOnProfileDeletion(Self.testProfileId)
        }

        expect(deleteCalled.value) == false
        expect(purgeCalled.value) == false
    }

    // MARK: - deletePusher

    func testDeletePusher_otherDevice_doesNotPurgeLocalState() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(
                keyIdentifier: "kid", pushkey: "this-devices-pushkey", channels: ["c1"]
            )
        }

        let capturedArgs = LockIsolated<(pushkey: String, appId: String)?>(nil)
        let purgeCalled = LockIsolated(false)

        try await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, pushkey, appId in
                capturedArgs.setValue((pushkey, appId))
            }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { _ in
                purgeCalled.setValue(true)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue
                .deletePusher(Self.testProfileId, "some-other-devices-pushkey", "de.gematik.erp4ios.eRezept.apns")
        }

        expect(capturedArgs.value?.pushkey) == "some-other-devices-pushkey"
        expect(capturedArgs.value?.appId) == "de.gematik.erp4ios.eRezept.apns"
        // Deleting a DIFFERENT device's pusher must not touch this device's own local state.
        expect(purgeCalled.value) == false
        expect(registrations[Self.testProfileId.uuidString]?.pushkey) == "this-devices-pushkey"
    }

    func testDeletePusher_thisDevice_purgesLocalKeyMaterialAndRegistration() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "the-pushkey", channels: ["c1"])
        }

        let purgedKeyIdentifier = LockIsolated<String?>(nil)

        try await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue
                .deletePusher(Self.testProfileId, "the-pushkey", "de.gematik.erp4ios.eRezept.apns")
        }

        // Deleting THIS device's own pusher (from the registered-devices list) mirrors `deregister`.
        expect(purgedKeyIdentifier.value) == "kid"
        expect(registrations[Self.testProfileId.uuidString]).to(beNil())
    }

    // MARK: - configureChannel

    func testConfigureChannel_enable_updatesLocalChannels() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "pk", channels: [])
        }

        let capturedChannels = LockIsolated<[ChannelSubscription]>([])

        // A user-facing toggle maps to a group of Fachdienst channels; all are set together.
        let group = ["erp.task.accept", "erp.task.close"]

        try await withDependencies { dependencies in
            dependencies.pushNotificationClient.setChannels = { _, _, channels in
                capturedChannels.setValue(channels)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue
                .configureChannel(Self.testProfileId, group, true)
        }

        let channels = capturedChannels.value
        expect(channels.count) == 2
        expect(channels.map(\.channelId)) == group
        expect(channels.allSatisfy(\.enabled)) == true
        expect(Set(registrations[Self.testProfileId.uuidString]?.channels ?? [])) == Set(group)
    }

    func testConfigureChannel_whenNotRegistered_throwsNotRegistered() async {
        var didThrow = false
        do {
            try await PushNotificationRegistrationService.liveValue
                .configureChannel(Self.testProfileId, ["erp.task.activate"], true)
        } catch {
            expect { throw error }.to(throwError(PushNotificationRegistrationError.notRegistered))
            didThrow = true
        }
        expect(didThrow) == true
    }

    // MARK: - loadChannels

    func testLoadChannels_delegatesToFachdienstWithLocalPushkey() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "the-pushkey", channels: [])
        }

        let capturedPushkey = LockIsolated<String?>(nil)
        let expected = [ChannelState(id: "erp.task.activate", status: .enabled)]

        let result = try await withDependencies { dependencies in
            dependencies.pushNotificationClient.getChannels = { _, pushkey in
                capturedPushkey.setValue(pushkey)
                return expected
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.loadChannels(Self.testProfileId)
        }

        expect(capturedPushkey.value) == "the-pushkey"
        expect(result) == expected
    }

    func testLoadChannels_whenNotRegistered_throwsNotRegistered() async {
        var didThrow = false
        do {
            _ = try await PushNotificationRegistrationService.liveValue.loadChannels(Self.testProfileId)
        } catch {
            expect { throw error }.to(throwError(PushNotificationRegistrationError.notRegistered))
            didThrow = true
        }
        expect(didThrow) == true
    }

    // MARK: - stale registration (pusher gone at the Fachdienst)

    func testLoadChannels_pusherGoneAtFachdienst_purgesLocalStateAndThrowsNotRegistered() async {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "dead-pushkey", channels: ["c1"])
        }

        let purgedKeyIdentifier = LockIsolated<String?>(nil)
        var didThrow = false

        await withDependencies { dependencies in
            dependencies.pushNotificationClient.getChannels = { _, _ in throw pusherGoneError }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
        } operation: {
            do {
                _ = try await PushNotificationRegistrationService.liveValue.loadChannels(Self.testProfileId)
            } catch {
                expect { throw error }.to(throwError(PushNotificationRegistrationError.notRegistered))
                didThrow = true
            }
        }

        expect(didThrow) == true
        // The pusher was deleted from another device (or dropped by the FD): the local record and its key
        // material are stale, so the app must stop believing it is registered.
        expect(purgedKeyIdentifier.value) == "kid"
        expect(registrations[Self.testProfileId.uuidString]).to(beNil())
    }

    func testLoadChannels_otherFailure_keepsLocalState() async {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "the-pushkey", channels: ["c1"])
        }

        let purgeCalled = LockIsolated(false)

        await withDependencies { dependencies in
            dependencies.pushNotificationClient.getChannels = { _, _ in throw URLError(.timedOut) }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { _ in purgeCalled.setValue(true) }
        } operation: {
            _ = try? await PushNotificationRegistrationService.liveValue.loadChannels(Self.testProfileId)
        }

        // A transient failure must not wipe the registration.
        expect(purgeCalled.value) == false
        expect(registrations[Self.testProfileId.uuidString]?.pushkey) == "the-pushkey"
    }

    func testConfigureChannel_pusherGoneAtFachdienst_purgesLocalStateAndThrowsNotRegistered() async {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "dead-pushkey", channels: [])
        }

        let purgedKeyIdentifier = LockIsolated<String?>(nil)
        var didThrow = false

        await withDependencies { dependencies in
            dependencies.pushNotificationClient.setChannels = { _, _, _ in throw pusherGoneError }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
        } operation: {
            do {
                try await PushNotificationRegistrationService.liveValue
                    .configureChannel(Self.testProfileId, ["erp.task.activate"], true)
            } catch {
                expect { throw error }.to(throwError(PushNotificationRegistrationError.notRegistered))
                didThrow = true
            }
        }

        expect(didThrow) == true
        expect(purgedKeyIdentifier.value) == "kid"
        expect(registrations[Self.testProfileId.uuidString]).to(beNil())
    }

    func testRegister_overExistingRegistration_purgesPreviousKeyMaterial() async throws {
        authenticated(true)

        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "old-kid", pushkey: "pk", channels: [])
        }

        let purgedKeyIdentifier = LockIsolated<String?>(nil)

        _ = try await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB]) }
            dependencies.pushNotificationCrypto
                .createInitialSharedSecret = { (iss: Data([0x01]), timeCreated: "2023-10") }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
            dependencies.pushNotificationClient.setPusher = { _, _ in }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.register(Self.testProfileId)
        }

        // The superseded key generation would otherwise stay in the keychain forever.
        expect(purgedKeyIdentifier.value) == "old-kid"
        expect(registrations[Self.testProfileId.uuidString]?.keyIdentifier) == Self.testKeyIdentifier.uuidString
    }

    // MARK: - getChannels (transport)

    func testGetChannels_getsPushkeyPathAndDecodesChannelStates() async throws {
        let json = Data("""
        {
          "channels": [
            { "id": "erp.task.activate", "status": "enabled" },
            { "id": "erp.communication.new", "status": "disabled" },
            { "id": "erp.task.close", "status": "not_set" }
          ]
        }
        """.utf8)

        let capturedRequest = LockIsolated<URLRequest?>(nil)
        let stub = StubHTTPClient(capturedRequest: capturedRequest, responseData: json, status: .ok)
        let fhirClient = try FHIRClient(
            server: XCTUnwrap(URL(string: "https://this.is.the.inner.vau.request/")),
            httpClient: stub,
            receiveQueue: .immediate
        )

        let result = try await withDependencies { dependencies in
            dependencies.fhirClientServiceFactory.erpClientForProfile = { _ in fhirClient }
        } operation: {
            try await PushNotificationClient.liveValue.getChannels(Self.testProfileId, "device pushkey")
        }

        expect(result) == [
            ChannelState(id: "erp.task.activate", status: .enabled),
            ChannelState(id: "erp.communication.new", status: .disabled),
            ChannelState(id: "erp.task.close", status: .notSet),
        ]

        // GET against the percent-encoded pushkey path under /channels/v1/.
        let request = try XCTUnwrap(capturedRequest.value)
        expect(request.httpMethod) == "GET"
        expect(request.url?.absoluteString) ==
            "https://this.is.the.inner.vau.request/channels/v1/device%20pushkey"
    }

    // MARK: - setPusher (transport)

    func testSetPusher_postsWithContentLengthHeaderMatchingBody() async throws {
        let capturedRequest = LockIsolated<URLRequest?>(nil)
        let stub = StubHTTPClient(capturedRequest: capturedRequest, responseData: Data("{}".utf8), status: .ok)
        let fhirClient = try FHIRClient(
            server: XCTUnwrap(URL(string: "https://this.is.the.inner.vau.request/")),
            httpClient: stub,
            receiveQueue: .immediate
        )

        let registration = PusherRegistration(
            appId: "de.gematik.erp4ios.eRezept.apns",
            pushkey: "abc123",
            appDisplayName: "E-Rezept",
            deviceDisplayName: "iPhone",
            lang: "de",
            pushGatewayURL: "https://gw.example.com/push/v1/",
            initialSharedSecret: "00112233",
            timeISSCreated: "2026-07",
            keyIdentifier: "5EBB1486-7430-42C0-B9AA-B57CA6C90EA4"
        )

        try await withDependencies { dependencies in
            dependencies.fhirClientServiceFactory.erpClientForProfile = { _ in fhirClient }
        } operation: {
            try await PushNotificationClient.liveValue.setPusher(Self.testProfileId, registration)
        }

        let request = try XCTUnwrap(capturedRequest.value)
        expect(request.httpMethod) == "POST"
        expect(request.url?.absoluteString) == "https://this.is.the.inner.vau.request/pushers/v1/set"
        // Content-Length must be set explicitly: the VAU inner request is serialized manually and the
        // FD's HTTP parser rejects the body ("Content-Length missing or too low") without it.
        let body = try XCTUnwrap(request.httpBody)
        expect(request.value(forHTTPHeaderField: "Content-Length")) == String(body.count)
    }

    // MARK: - pushGatewayURL helper

    func testPushGatewayURL_appendsPushV1Path() throws {
        let withSlash = try XCTUnwrap(URL(string: "https://gw.example.com/"))
        let withoutSlash = try XCTUnwrap(URL(string: "https://gw.example.com"))

        expect(PushNotificationRegistrationService.pushGatewayURL(for: withSlash)) ==
            "https://gw.example.com/push/v1/"
        expect(PushNotificationRegistrationService.pushGatewayURL(for: withoutSlash)) ==
            "https://gw.example.com/push/v1/"
    }

    // MARK: - getPushers (transport)

    func testGetPushers_getsPushersPathAndDecodesEntries() async throws {
        let json = Data("""
        {
          "pushers": [
            { "app_id": "de.gematik.erp4ios.eRezept.apns", "pushkey": "pk-1",
              "app_display_name": "E-Rezept", "device_display_name": "iPhone" },
            { "app_id": "de.gematik.erp4ios.eRezept.apns", "pushkey": "pk-2",
              "app_display_name": "E-Rezept", "device_display_name": "iPad" }
          ]
        }
        """.utf8)

        let capturedRequest = LockIsolated<URLRequest?>(nil)
        let stub = StubHTTPClient(capturedRequest: capturedRequest, responseData: json, status: .ok)
        let fhirClient = try FHIRClient(
            server: XCTUnwrap(URL(string: "https://this.is.the.inner.vau.request/")),
            httpClient: stub,
            receiveQueue: .immediate
        )

        let result = try await withDependencies { dependencies in
            dependencies.fhirClientServiceFactory.erpClientForProfile = { _ in fhirClient }
        } operation: {
            try await PushNotificationClient.liveValue.getPushers(Self.testProfileId)
        }

        expect(result) == [
            PusherInfo(
                appId: "de.gematik.erp4ios.eRezept.apns",
                pushkey: "pk-1",
                appDisplayName: "E-Rezept",
                deviceDisplayName: "iPhone"
            ),
            PusherInfo(
                appId: "de.gematik.erp4ios.eRezept.apns",
                pushkey: "pk-2",
                appDisplayName: "E-Rezept",
                deviceDisplayName: "iPad"
            ),
        ]

        let request = try XCTUnwrap(capturedRequest.value)
        expect(request.httpMethod) == "GET"
        expect(request.url?.absoluteString) == "https://this.is.the.inner.vau.request/pushers/v1"
    }

    // MARK: - listPushers / registeredPushkey (service)

    func testListPushers_delegatesToFachdienst() async throws {
        let expected = [
            PusherInfo(appId: "app", pushkey: "pk", appDisplayName: "E-Rezept", deviceDisplayName: "iPhone"),
        ]
        let result = try await withDependencies { dependencies in
            dependencies.pushNotificationClient.getPushers = { _ in expected }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.listPushers(Self.testProfileId)
        }
        expect(result) == expected
    }

    func testRegisteredPushkey_returnsLocallyStoredPushkey() {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "local-pk", channels: [])
        }
        expect(PushNotificationRegistrationService.liveValue.registeredPushkey(Self.testProfileId)) == "local-pk"
    }

    // MARK: - consent alert presented flag

    func testConsentAlertPresented_marksAndReadsPerProfile() {
        let service = PushNotificationRegistrationService.liveValue
        let profileId = UUID()

        // Fresh profile: not yet presented.
        expect(service.hasPresentedConsentAlert(profileId)) == false

        service.markConsentAlertPresented(profileId)

        // Now reported as presented — and a different profile is unaffected.
        expect(service.hasPresentedConsentAlert(profileId)) == true
        expect(service.hasPresentedConsentAlert(UUID())) == false
    }

    // MARK: - reconcilePushkeyIfNeeded / reconcileAllPushkeysIfNeeded (A_27171)

    func testReconcilePushkeyIfNeeded_noLocalRegistration_returnsNilAndDoesNothing() async throws {
        authenticated(true)
        let tokenRequested = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = {
                tokenRequested.setValue(true)
                return Data([0xAB, 0xCD, 0xEF])
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.reconcilePushkeyIfNeeded(Self.testProfileId)
        }

        expect(result).to(beNil())
        expect(tokenRequested.value) == false
    }

    func testReconcilePushkeyIfNeeded_notAuthenticated_returnsNilBeforeAnyFachdienstCall() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "old-pk", channels: ["c1"])
        }
        authenticated(false)
        let deleteCalled = LockIsolated(false)
        let setPusherCalled = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in deleteCalled.setValue(true) }
            dependencies.pushNotificationClient.setPusher = { _, _ in setPusherCalled.setValue(true) }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.reconcilePushkeyIfNeeded(Self.testProfileId)
        }

        expect(result).to(beNil())
        expect(deleteCalled.value) == false
        expect(setPusherCalled.value) == false
        // Local state untouched — the old pusher is never deleted without a confirmed re-registration.
        expect(registrations[Self.testProfileId.uuidString]?.pushkey) == "old-pk"
    }

    func testReconcilePushkeyIfNeeded_permissionDenied_returnsNil() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "old-pk", channels: [])
        }
        authenticated(true)
        let deleteCalled = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = {
                throw APNSRegistrationError.permissionDenied
            }
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in deleteCalled.setValue(true) }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.reconcilePushkeyIfNeeded(Self.testProfileId)
        }

        expect(result).to(beNil())
        expect(deleteCalled.value) == false
    }

    func testReconcilePushkeyIfNeeded_pushkeyUnchanged_returnsNilAndDoesNotReregister() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            // Matches the hex encoding of Data([0xAB, 0xCD, 0xEF]) below.
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "kid", pushkey: "abcdef", channels: ["c1"])
        }
        authenticated(true)
        let deleteCalled = LockIsolated(false)
        let setPusherCalled = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in deleteCalled.setValue(true) }
            dependencies.pushNotificationClient.setPusher = { _, _ in setPusherCalled.setValue(true) }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.reconcilePushkeyIfNeeded(Self.testProfileId)
        }

        expect(result).to(beNil())
        expect(deleteCalled.value) == false
        expect(setPusherCalled.value) == false
    }

    func testReconcilePushkeyIfNeeded_pushkeyChanged_deletesOldRegistersNewAndResubscribesChannels() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(
                keyIdentifier: "old-kid",
                pushkey: "old-pk",
                channels: ["c1", "c2"]
            )
        }
        authenticated(true)
        let capturedDeletePushkey = LockIsolated<String?>(nil)
        let purgedKeyIdentifier = LockIsolated<String?>(nil)
        let capturedRegistration = LockIsolated<PusherRegistration?>(nil)
        let capturedSetChannels = LockIsolated<[ChannelSubscription]>([])

        let result = try await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: Data([0x01]), timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { keyIdentifier in
                purgedKeyIdentifier.setValue(keyIdentifier)
            }
            dependencies.pushNotificationClient.deletePusher = { _, pushkey, _ in
                capturedDeletePushkey.setValue(pushkey)
            }
            dependencies.pushNotificationClient.setPusher = { _, registration in
                capturedRegistration.setValue(registration)
            }
            dependencies.pushNotificationClient.setChannels = { _, _, channels in
                capturedSetChannels.setValue(channels)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.reconcilePushkeyIfNeeded(Self.testProfileId)
        }

        expect(result) == .registeredAndSubscribed
        // The old pushkey is deleted first, and its key material purged.
        expect(capturedDeletePushkey.value) == "old-pk"
        expect(purgedKeyIdentifier.value) == "old-kid"
        // Re-registration uses the new (current) pushkey.
        expect(capturedRegistration.value?.pushkey) == "abcdef"
        // Previously-subscribed channels are transparently re-subscribed under the new pushkey.
        expect(capturedSetChannels.value.map(\.channelId)) == ["c1", "c2"]

        let stored = try XCTUnwrap(registrations[Self.testProfileId.uuidString])
        expect(stored.pushkey) == "abcdef"
        expect(stored.keyIdentifier) == Self.testKeyIdentifier.uuidString
        expect(stored.channels) == ["c1", "c2"]
    }

    func testReconcilePushkeyIfNeeded_pushkeyChanged_noPreviousChannels_returnsRegisteredWithoutResubscribing()
        async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "old-kid", pushkey: "old-pk", channels: [])
        }
        authenticated(true)
        let setChannelsCalled = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: Data([0x01]), timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { _ in }
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in }
            dependencies.pushNotificationClient.setPusher = { _, _ in }
            dependencies.pushNotificationClient.setChannels = { _, _, _ in
                setChannelsCalled.setValue(true)
            }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.reconcilePushkeyIfNeeded(Self.testProfileId)
        }

        expect(result) == .registered
        expect(setChannelsCalled.value) == false
    }

    func testReconcilePushkeyIfNeeded_deleteFails_stillRegistersNewPushkey() async throws {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "old-kid", pushkey: "old-pk", channels: [])
        }
        authenticated(true)
        let setPusherCalled = LockIsolated(false)

        let result = try await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: Data([0x01]), timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { _ in }
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in
                struct DeleteError: Error {}
                throw DeleteError()
            }
            dependencies.pushNotificationClient.setPusher = { _, _ in setPusherCalled.setValue(true) }
        } operation: {
            try await PushNotificationRegistrationService.liveValue.reconcilePushkeyIfNeeded(Self.testProfileId)
        }

        // Best-effort delete: the failure is swallowed and registration proceeds regardless.
        expect(result) == .registered
        expect(setPusherCalled.value) == true

        let stored = try XCTUnwrap(registrations[Self.testProfileId.uuidString])
        expect(stored.pushkey) == "abcdef"
    }

    func testReconcilePushkeyIfNeeded_registerFails_localStateUnchangedForRetry() async {
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[Self.testProfileId.uuidString] = .init(keyIdentifier: "old-kid", pushkey: "old-pk", channels: [])
        }
        authenticated(true)

        await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: Data([0x01]), timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { _ in }
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in }
            dependencies.pushNotificationClient.setPusher = { _, _ in
                struct SetPusherError: Error {}
                throw SetPusherError()
            }
        } operation: {
            do {
                _ = try await PushNotificationRegistrationService.liveValue
                    .reconcilePushkeyIfNeeded(Self.testProfileId)
                XCTFail("expected the register failure to propagate")
            } catch {
                // Expected — the error propagates so the caller (MainDomain) can swallow/retry.
            }
        }

        // Local state is untouched (still the old, now-orphaned pushkey) so the next call retries.
        expect(registrations[Self.testProfileId.uuidString]?.pushkey) == "old-pk"
    }

    func testReconcileAllPushkeysIfNeeded_isolatesFailuresAcrossProfiles() async {
        let profileA = UUID()
        let profileB = UUID()
        @Shared(.pushNotificationRegistrations) var registrations
        $registrations.withLock {
            $0[profileA.uuidString] = .init(keyIdentifier: "kidA", pushkey: "old-pkA", channels: [])
            $0[profileB.uuidString] = .init(keyIdentifier: "kidB", pushkey: "old-pkB", channels: [])
        }

        // profileA is not authenticated (nothing to reconcile there); profileB is authenticated and has
        // a changed pushkey, so its reconcile should still complete regardless of profileA's outcome.
        let mockSessionA = MockUserSession()
        let mockLoginHandlerA = LoginHandlerMock()
        mockLoginHandlerA.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
            Just(.success(false)).eraseToAnyPublisher()
        mockSessionA.idpSessionLoginHandler = mockLoginHandlerA

        let mockSessionB = MockUserSession()
        let mockLoginHandlerB = LoginHandlerMock()
        mockLoginHandlerB.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
            Just(.success(true)).eraseToAnyPublisher()
        mockSessionB.idpSessionLoginHandler = mockLoginHandlerB

        mockUserSessionProvider.userSessionForUuidUUIDUserSessionClosure = { profileId in
            profileId == profileA ? mockSessionA : mockSessionB
        }

        let setPusherCalledForB = LockIsolated(false)

        await withDependencies { dependencies in
            dependencies.uuid = .constant(Self.testKeyIdentifier)
            dependencies.apnsRegistrationService.requestAuthorizationAndRegister = { Data([0xAB, 0xCD, 0xEF]) }
            dependencies.pushNotificationCrypto.createInitialSharedSecret = {
                (iss: Data([0x01]), timeCreated: "2023-10")
            }
            dependencies.pushNotificationCrypto.initializeKeyGeneration = { _, _, _ in }
            dependencies.pushNotificationCrypto.purgeKeyGenerations = { _ in }
            dependencies.pushNotificationClient.deletePusher = { _, _, _ in }
            dependencies.pushNotificationClient.setPusher = { profileId, _ in
                if profileId == profileB {
                    setPusherCalledForB.setValue(true)
                }
            }
        } operation: {
            await PushNotificationRegistrationService.liveValue.reconcileAllPushkeysIfNeeded()
        }

        expect(setPusherCalledForB.value) == true
        expect(registrations[profileB.uuidString]?.pushkey) == "abcdef"
        // profileA's local state is left untouched after its own reconcile failed.
        expect(registrations[profileA.uuidString]?.pushkey) == "old-pkA"
    }
}

extension PushNotificationRegistrationServiceTests {
    /// Captures the arguments passed to `pushNotificationCrypto.initializeKeyGeneration`.
    struct CapturedKeyChain {
        let iss: Data
        let time: String
        let keyId: String
    }
}

/// Minimal `HTTPClient` stub that records the outgoing request and returns a canned response.
private struct StubHTTPClient: HTTPClient {
    let capturedRequest: LockIsolated<URLRequest?>
    let responseData: Data
    let status: HTTPStatusCode

    var interceptors: [Interceptor] {
        []
    }

    func send(
        request: URLRequest,
        interceptors _: [Interceptor],
        redirect _: RedirectHandler?
    ) async throws -> HTTPResponse {
        capturedRequest.setValue(request)
        let httpResponse = HTTPURLResponse(
            url: request.url!,
            statusCode: status.rawValue,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (responseData, httpResponse, status)
    }
}
