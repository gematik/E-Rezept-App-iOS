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
import ComposableArchitecture
import ConcurrencyExtras
@testable import eRpFeatures
import Nimble
import UIKit
import XCTest

@MainActor
final class PushNotificationChannelsDomainTests: XCTestCase {
    let testProfileId = UUID()

    let mockUserSessionProvider = UserSessionProviderMock()
    let mockUserSession = MockUserSession()
    let mockLoginHandler = LoginHandlerMock()

    override func setUp() {
        super.setUp()
        mockUserSession.idpSessionLoginHandler = mockLoginHandler
        mockUserSessionProvider.userSessionForUuidUUIDUserSessionReturnValue = mockUserSession
        // Default every test to an authenticated session; individual tests override to simulate
        // the not-authenticated / mid-visit-expiry cases.
        mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
            Just(.success(true)).eraseToAnyPublisher()
    }

    private static func index(
        of channelId: PushNotificationChannelsDomain.ChannelID,
        in state: PushNotificationChannelsDomain.State
    ) -> Int {
        state.channels.firstIndex { $0.id == channelId }! // swiftlint:disable:this force_unwrapping
    }

    // MARK: - Entry: which alert to present

    func testTask_notRegistered_notYetPresented_authorizationNotDenied_presentsConsentAlert() async {
        let markedProfileId = LockIsolated<UUID?>(nil)
        let store = TestStore(initialState: PushNotificationChannelsDomain.State(profileId: testProfileId)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.pushNotificationRegistrationService.hasPresentedConsentAlert = { _ in false }
            dependencies.pushNotificationRegistrationService.markConsentAlertPresented = {
                markedProfileId.setValue($0)
            }
            dependencies.apnsRegistrationService.isAuthorizationDenied = { false }
        }

        await store.send(.task)
        await store.receive(.response(.authenticationChecked(true)))
        await store.receive(.response(.presentConsent(authorizationDenied: false))) { state in
            state.alert = PushNotificationChannelsDomain.consentAlert
        }
        // The real consent question was actually shown, so it's now marked as presented.
        expect(markedProfileId.value) == testProfileId
    }

    func testTask_notRegistered_notYetPresented_authorizationDenied_presentsSettingsAlert() async {
        let markedProfileId = LockIsolated<UUID?>(nil)
        let store = TestStore(initialState: PushNotificationChannelsDomain.State(profileId: testProfileId)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.pushNotificationRegistrationService.hasPresentedConsentAlert = { _ in false }
            dependencies.pushNotificationRegistrationService.markConsentAlertPresented = {
                markedProfileId.setValue($0)
            }
            dependencies.apnsRegistrationService.isAuthorizationDenied = { true }
        }

        await store.send(.task)
        await store.receive(.response(.authenticationChecked(true)))
        await store.receive(.response(.presentConsent(authorizationDenied: true))) { state in
            state.alert = PushNotificationChannelsDomain.settingsAlert
        }
        // Only the settings redirect was shown, not the real consent question — must not be marked as
        // presented, so the real question still gets asked once OS permission is fixed.
        expect(markedProfileId.value).to(beNil())
    }

    func testTask_notRegistered_alreadyPresentedOnce_doesNotPresentConsentAgain() async {
        let markCalled = LockIsolated(false)
        let store = TestStore(initialState: PushNotificationChannelsDomain.State(profileId: testProfileId)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.pushNotificationRegistrationService.hasPresentedConsentAlert = { _ in true }
            dependencies.pushNotificationRegistrationService.markConsentAlertPresented = { _ in
                markCalled.setValue(true)
            }
            dependencies.apnsRegistrationService.isAuthorizationDenied = { false }
        }

        // No alert is presented on entry, and the "presented" flag is not re-marked.
        await store.send(.task)
        await store.receive(.response(.authenticationChecked(true)))
        expect(markCalled.value) == false
    }

    func testTask_alreadyRegistered_loadsChannelStatesAndUpdatesToggles() async {
        // A grouped toggle reads as "on" only when ALL of its Fachdienst channels are enabled:
        // - newPrescription (all its channels enabled) -> on
        // - statusChange (only one of its channels enabled) -> stays off
        let loaded: [ChannelState] =
            PushNotificationChannelsDomain.ChannelID.newPrescription.pushNotificationServiceChannelIds
                .map { ChannelState(id: $0, status: .enabled) }
                + [ChannelState(
                    id: PushNotificationChannelsDomain.ChannelID.statusChange.pushNotificationServiceChannelIds[0],
                    status: .enabled
                )]

        let store = TestStore(initialState: .init(profileId: testProfileId, isRegistered: true)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.pushNotificationRegistrationService.loadChannels = { _ in loaded }
        }

        await store.send(.task)
        await store.receive(.response(.authenticationChecked(true)))
        await store.receive(.response(.channelsLoaded(loaded))) { state in
            state.channels[Self.index(of: .newPrescription, in: state)].value = true
        }
    }

    func testTask_alreadyRegistered_loadChannelsFails_failsSilently() async {
        let store = TestStore(initialState: .init(profileId: testProfileId, isRegistered: true)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.pushNotificationRegistrationService.loadChannels = { _ in
                struct LoadError: Error {}
                throw LoadError()
            }
        }

        // The error is swallowed: no response is emitted and no alert is presented.
        await store.send(.task)
        await store.receive(.response(.authenticationChecked(true)))
    }

    func testTask_alreadyRegistered_pusherGone_resetsRegistration() async {
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId, isRegistered: true)
        for index in initialState.channels.indices {
            initialState.channels[index].value = true
        }
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.pushNotificationRegistrationService.loadChannels = { _ in
                throw PushNotificationRegistrationError.notRegistered
            }
        }

        // Unlike a transient failure, a vanished pusher is reflected: the toggles must offer
        // re-registration instead of configuring a pusher that no longer exists.
        await store.send(.task)
        await store.receive(.response(.authenticationChecked(true)))
        await store.receive(.response(.registrationVanished)) { state in
            state.isRegistered = false
            for index in state.channels.indices {
                state.channels[index].value = false
            }
        }
    }

    // MARK: - Consent confirmed

    func testConfirmEnable_registeredAndSubscribed_setsRegisteredAndAllTogglesOn() async {
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId)
        initialState.alert = PushNotificationChannelsDomain.consentAlert
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.registerAndSubscribeAllChannels = { _ in
                .registeredAndSubscribed
            }
        }

        await store.send(.alert(.presented(.confirmEnable))) { state in
            state.isProcessing = true
            state.alert = nil // the alert is dismissed automatically after the button action
        }
        // Full success: registered and all channels subscribed → every toggle on. No follow-up effect.
        await store.receive(.response(.registered(.registeredAndSubscribed))) { state in
            state.isProcessing = false
            state.isRegistered = true
            for index in state.channels.indices {
                state.channels[index].value = true
            }
        }
    }

    func testConfirmEnable_registeredButSubscribeFailed_setsRegisteredButTogglesStayOff() async {
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId)
        initialState.alert = PushNotificationChannelsDomain.consentAlert
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            // Partial success: the service registered the pusher but the channel-subscribe step failed.
            dependencies.pushNotificationRegistrationService.registerAndSubscribeAllChannels = { _ in .registered }
        }

        await store.send(.alert(.presented(.confirmEnable))) { state in
            state.isProcessing = true
            state.alert = nil
        }
        await store.receive(.response(.registered(.registered))) { state in
            state.isProcessing = false
            state.isRegistered = true
            // Toggles stay off because the subscription did not complete.
        }
    }

    func testConfirmEnable_permissionDenied_presentsSettingsAlert() async {
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId)
        initialState.alert = PushNotificationChannelsDomain.consentAlert
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.registerAndSubscribeAllChannels = { _ in
                .permissionDenied
            }
        }

        await store.send(.alert(.presented(.confirmEnable))) { state in
            state.isProcessing = true
            state.alert = nil // the consent alert is dismissed automatically after the button action
        }
        await store.receive(.response(.registered(.permissionDenied))) { state in
            state.isProcessing = false
            state.alert = PushNotificationChannelsDomain.settingsAlert
        }
    }

    // MARK: - Open settings

    func testOpenSettings_opensSystemSettingsURL() async {
        let openedURL = LockIsolated<URL?>(nil)
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId)
        initialState.alert = PushNotificationChannelsDomain.settingsAlert
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.openURLHandler.open = { url in
                openedURL.setValue(url)
                return true
            }
        }

        await store.send(.alert(.presented(.openSettings))) { state in
            state.alert = nil // the settings alert is dismissed automatically after the button action
        }

        expect(openedURL.value?.absoluteString) == UIApplication.openSettingsURLString
    }

    // MARK: - Channel toggles

    func testChannelToggled_registered_success_keepsOptimisticValue() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let store = TestStore(initialState: .init(profileId: testProfileId, isRegistered: true)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.configureChannel = { _, _, _ in }
        }

        await store.send(.channelToggled(id: channelId, enabled: true)) { state in
            state.channels[Self.index(of: channelId, in: state)].value = true
        }
        await store.receive(.response(.channelConfigured(id: channelId, enabled: true, success: true)))
    }

    func testChannelToggled_registered_failure_revertsValue() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let store = TestStore(initialState: .init(profileId: testProfileId, isRegistered: true)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.configureChannel = { _, _, _ in
                struct ConfigureError: Error {}
                throw ConfigureError()
            }
        }

        await store.send(.channelToggled(id: channelId, enabled: true)) { state in
            state.channels[Self.index(of: channelId, in: state)].value = true
        }
        await store.receive(.response(.channelConfigured(id: channelId, enabled: true, success: false))) { state in
            state.channels[Self.index(of: channelId, in: state)].value = false
        }
    }

    func testChannelToggled_registered_pusherGone_resetsThenReregisters() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let capturedChannelIds = LockIsolated<[String]>([])
        let store = TestStore(initialState: .init(profileId: testProfileId, isRegistered: true)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.configureChannel = { _, _, _ in
                throw PushNotificationRegistrationError.notRegistered
            }
            dependencies.pushNotificationRegistrationService.registerAndSubscribeChannels = { _, channelIds in
                capturedChannelIds.setValue(channelIds)
                return .registeredAndSubscribed
            }
            dependencies.apnsRegistrationService.isAuthorizationDenied = { false }
        }

        await store.send(.channelToggled(id: channelId, enabled: true)) { state in
            state.channels[Self.index(of: channelId, in: state)].value = true
        }
        // The pusher was deleted from another device while this screen was open.
        await store.receive(.response(.registrationVanished)) { state in
            state.isRegistered = false
            for index in state.channels.indices {
                state.channels[index].value = false
            }
        }
        // The tap is replayed and now takes the re-registration path, so the user only taps once.
        await store.receive(.channelToggled(id: channelId, enabled: true))
        await store.receive(.response(.channelReenabled(id: channelId, outcome: .registeredAndSubscribed))) { state in
            state.isRegistered = true
            state.channels[Self.index(of: channelId, in: state)].value = true
        }
        expect(capturedChannelIds.value) == channelId.pushNotificationServiceChannelIds
    }

    private static func channels(
        on enabledIds: Set<PushNotificationChannelsDomain.ChannelID>
    ) -> [PushNotificationChannelsDomain.State.NotificationChannel] {
        PushNotificationChannelsDomain.State.NotificationChannel.defaultChannels
            .map { .init(id: $0.id, value: enabledIds.contains($0.id)) }
    }

    func testChannelToggled_disablingLastEnabledChannel_deregistersPusher() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let deregisteredProfile = LockIsolated<UUID?>(nil)
        // Only this channel is on; turning it off leaves every toggle off -> pusher is de-registered.
        let store = TestStore(
            initialState: .init(profileId: testProfileId, isRegistered: true, channels: Self.channels(on: [channelId]))
        ) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.configureChannel = { _, _, _ in }
            dependencies.pushNotificationRegistrationService.deregister = { profileId in
                deregisteredProfile.setValue(profileId)
            }
        }

        await store.send(.channelToggled(id: channelId, enabled: false)) { state in
            state.channels[Self.index(of: channelId, in: state)].value = false
        }
        await store.receive(.response(.channelConfigured(id: channelId, enabled: false, success: true)))
        await store.receive(.response(.pusherDeregistered(success: true))) { state in
            state.isRegistered = false
        }
        expect(deregisteredProfile.value) == testProfileId
    }

    func testChannelToggled_disablingChannel_whileOthersRemainOn_doesNotDeregister() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        // A second channel stays on, so disabling this one must NOT de-register the pusher.
        // `deregister` is left unimplemented; the reducer calling it would fail the test.
        let store = TestStore(
            initialState: .init(
                profileId: testProfileId,
                isRegistered: true,
                channels: Self.channels(on: [channelId, .newMessage])
            )
        ) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.configureChannel = { _, _, _ in }
        }

        await store.send(.channelToggled(id: channelId, enabled: false)) { state in
            state.channels[Self.index(of: channelId, in: state)].value = false
        }
        await store.receive(.response(.channelConfigured(id: channelId, enabled: false, success: true)))
    }

    func testChannelToggled_notRegistered_enablingRenewsPusherAndSubscribesChannel() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let capturedRenewIds = LockIsolated<[String]>([])
        let store = TestStore(initialState: PushNotificationChannelsDomain.State(profileId: testProfileId)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.apnsRegistrationService.isAuthorizationDenied = { false }
            dependencies.pushNotificationRegistrationService.registerAndSubscribeChannels = { _, ids in
                capturedRenewIds.setValue(ids)
                return .registeredAndSubscribed
            }
        }

        // Turning a toggle on while unregistered renews the pusher + subscribes that channel group. The
        // toggle stays off during the effect (pessimistic) and only turns on on confirmed full success.
        await store.send(.channelToggled(id: channelId, enabled: true))
        await store.receive(.response(.channelReenabled(id: channelId, outcome: .registeredAndSubscribed))) { state in
            state.isRegistered = true
            state.channels[Self.index(of: channelId, in: state)].value = true
        }
        expect(capturedRenewIds.value) == channelId.pushNotificationServiceChannelIds
    }

    func testChannelToggled_notRegistered_renewSubscribeFails_togglesStayOff() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let store = TestStore(initialState: PushNotificationChannelsDomain.State(profileId: testProfileId)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.apnsRegistrationService.isAuthorizationDenied = { false }
            // Registered, but the channel subscribe step failed → registration stands, toggle stays off.
            dependencies.pushNotificationRegistrationService.registerAndSubscribeChannels = { _, _ in .registered }
        }

        await store.send(.channelToggled(id: channelId, enabled: true))
        await store.receive(.response(.channelReenabled(id: channelId, outcome: .registered))) { state in
            state.isRegistered = true
        }
    }

    func testChannelToggled_notRegistered_renewPermissionDenied_showsSettings() async {
        // The OS prompt was shown (authorization was not denied up front) but the user denied it, so the
        // registration attempt returns `.permissionDenied`: the toggle stays off and the settings alert shows.
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let store = TestStore(initialState: PushNotificationChannelsDomain.State(profileId: testProfileId)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.apnsRegistrationService.isAuthorizationDenied = { false }
            dependencies.pushNotificationRegistrationService
                .registerAndSubscribeChannels = { _, _ in .permissionDenied }
        }

        await store.send(.channelToggled(id: channelId, enabled: true))
        await store.receive(.response(.channelReenabled(id: channelId, outcome: .permissionDenied))) { state in
            state.alert = PushNotificationChannelsDomain.settingsAlert
        }
    }

    /// OS notifications already off (`.denied`) → flipping a toggle routes to the system settings
    ///  WITHOUT attempting a registration.
    func testChannelToggled_notRegistered_osAuthorizationDenied_showsSettingsWithoutRegistering() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let store = TestStore(initialState: PushNotificationChannelsDomain.State(profileId: testProfileId)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.apnsRegistrationService.isAuthorizationDenied = { true }
            // `registerAndSubscribeChannels` is left unimplemented: the reducer must NOT call it.
        }

        await store.send(.channelToggled(id: channelId, enabled: true))
        await store.receive(.response(.channelReenabled(id: channelId, outcome: .permissionDenied))) { state in
            state.alert = PushNotificationChannelsDomain.settingsAlert
        }
    }

    func testChannelToggled_notRegistered_afterEnablingInSettings_registersSilently() async {
        let channelId = PushNotificationChannelsDomain.ChannelID.newPrescription
        let store = TestStore(initialState: PushNotificationChannelsDomain.State(profileId: testProfileId)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.apnsRegistrationService.isAuthorizationDenied = { false }
            dependencies.pushNotificationRegistrationService
                .registerAndSubscribeChannels = { _, _ in .registeredAndSubscribed }
        }

        await store.send(.channelToggled(id: channelId, enabled: true))
        await store.receive(.response(.channelReenabled(id: channelId, outcome: .registeredAndSubscribed))) { state in
            state.isRegistered = true
            state.channels[Self.index(of: channelId, in: state)].value = true
        }
    }

    // MARK: - Registered pushers navigation

    func testRegisteredPushersTapped_presentsRegisteredPushersDestination() async {
        let profileId = testProfileId
        let store = TestStore(initialState: .init(profileId: profileId, isRegistered: true)) {
            PushNotificationChannelsDomain()
        }

        await store.send(.registeredPushersTapped) { state in
            state.destination = .registeredPushers(.init(profileId: profileId))
        }
    }

    func testThisDeviceDeregisteredDelegate_resetsRegistrationAndTogglesOff() async {
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId, isRegistered: true)
        for index in initialState.channels.indices {
            initialState.channels[index].value = true
        }
        initialState.destination = .registeredPushers(.init(profileId: testProfileId))
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        }

        // The registered-devices list reports that THIS device's pusher was just deleted — the
        // cached registration/toggle state here is now stale and must not keep showing it as on.
        await store.send(.destination(.presented(.registeredPushers(.delegate(.thisDeviceDeregistered)))))
        await store.receive(.response(.registrationVanished)) { state in
            state.isRegistered = false
            for index in state.channels.indices {
                state.channels[index].value = false
            }
        }
    }

    // MARK: - Not authenticated banner / CardWall

    func testTask_notAuthenticated_setsNeedsAuthenticationAndSkipsContentLoad() async {
        mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
            Just(.success(false)).eraseToAnyPublisher()
        // Neither the consent-alert nor the channel-load effect may run while unauthenticated:
        // `hasPresentedConsentAlert`/`loadChannels` are left unimplemented, so the reducer calling
        // them would fail the test.
        let store = TestStore(initialState: .init(profileId: testProfileId, isRegistered: true)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
        }

        await store.send(.task)
        await store.receive(.response(.authenticationChecked(false))) { state in
            state.needsAuthentication = true
        }
    }

    func testShowCardWall_presentsCardWallDestination() async {
        let profileId = testProfileId
        let store = TestStore(initialState: .init(profileId: profileId, isRegistered: true)) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.serviceLocator = ServiceLocator()
        }

        await store.send(.showCardWall) { state in
            state.destination = .cardWall(.init(isNFCReady: true, profileId: profileId))
        }
    }

    func testCardWallDelegateClose_dismissesDestinationAndResendsTask() async {
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId, isRegistered: true)
        initialState.destination = .cardWall(.init(isNFCReady: true, profileId: testProfileId))
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.pushNotificationRegistrationService.loadChannels = { _ in [] }
        }

        await store.send(.destination(.presented(.cardWall(.delegate(.close))))) { state in
            state.destination = nil
        }
        await store.receive(.task)
        await store.receive(.response(.authenticationChecked(true)))
        await store.receive(.response(.channelsLoaded([])))
    }

    /// NFC/CAN+PIN card wall logins dismiss themselves via `@Dependency(\.dismiss)` instead of
    /// sending `.delegate(.close)`, which only surfaces to the parent as a plain `.dismiss`.
    func testCardWallDismissedViaNFCSuccess_resendsTask() async {
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId, isRegistered: true)
        initialState.destination = .cardWall(.init(isNFCReady: true, profileId: testProfileId))
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        } withDependencies: { dependencies in
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.pushNotificationRegistrationService.loadChannels = { _ in [] }
        }

        await store.send(.destination(.dismiss)) { state in
            state.destination = nil
        }
        await store.receive(.task)
        await store.receive(.response(.authenticationChecked(true)))
        await store.receive(.response(.channelsLoaded([])))
    }

    func testDestinationDismissed_whenNotCardWall_doesNothing() async {
        var initialState = PushNotificationChannelsDomain.State(profileId: testProfileId, isRegistered: true)
        initialState.destination = .registeredPushers(.init(profileId: testProfileId))
        let store = TestStore(initialState: initialState) {
            PushNotificationChannelsDomain()
        }

        // `.task` must NOT be re-sent when the dismissed destination wasn't the card wall.
        await store.send(.destination(.dismiss)) { state in
            state.destination = nil
        }
    }
}
