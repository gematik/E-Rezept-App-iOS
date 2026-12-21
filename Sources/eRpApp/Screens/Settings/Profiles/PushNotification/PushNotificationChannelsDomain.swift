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

// swiftlint:disable type_body_length file_length

import CasePaths
import ComposableArchitecture
import eRpKit
import eRpResources
import FeatureCardWall
import Foundation
import UIKit // for UIApplication.openSettingsURLString

@Reducer
struct PushNotificationChannelsDomain {
    @ObservableState
    struct State: Equatable {
        let profileId: UUID
        var channels: [NotificationChannel]
        var isRegistered: Bool
        var isProcessing = false
        var needsAuthentication = false
        @Presents var alert: AlertState<Action.Alert>?
        @Presents var destination: Destination.State?

        init(
            profileId: UUID,
            isRegistered: Bool = false,
            channels: [NotificationChannel] = NotificationChannel.defaultChannels
        ) {
            self.profileId = profileId
            self.isRegistered = isRegistered
            self.channels = channels
        }

        struct NotificationChannel: Equatable, Identifiable {
            let id: ChannelID
            var value: Bool

            var name: String {
                id.displayName
            }

            static let defaultChannels: [NotificationChannel] = ChannelID.allCases
                .map { .init(id: $0, value: false) }
        }
    }

    /// User-facing notification toggle. The Fachdienst exposes 13 granular event-level channels
    /// (`GET /channels/v1`); we group them under 5 friendly toggles. Toggling a group applies the
    /// same subscription state to every Fachdienst `channel_id` it maps to.
    enum ChannelID: String, CaseIterable, Equatable {
        case newPrescription
        case newMessage
        case statusChange
        case newPharmacyInvoice
        case externalAccess

        /// The Fachdienst `channel_id`s controlled by this toggle. Every id here receives the same
        /// enabled/disabled state when the toggle is switched, and the toggle reads as "on" only when
        /// all of its channels are enabled server-side. Covers the full 13-channel FD contract.
        var pushNotificationServiceChannelIds: [String] {
            switch self {
            case .newPrescription:
                return ["erp.task.activate"]
            case .newMessage:
                return ["erp.communication.new"]
            case .statusChange:
                return [
                    "erp.task.accept",
                    "erp.task.close",
                    "erp.task.dispense",
                    "erp.task.reject",
                    "erp.task.abort",
                ]
            case .newPharmacyInvoice:
                return ["erp.chargeitem.create", "erp.chargeitem.update"]
            case .externalAccess:
                return [
                    "erp.task.vertreter",
                    "erp.eu.prescription.close",
                    "erp.eu.prescription.get",
                    "erp.eu.prescription.redeem",
                ]
            }
        }

        var displayName: String {
            switch self {
            case .newPrescription: return L10n.stgTxtNotificationChannelNewPrescription.text
            case .newMessage: return L10n.stgTxtNotificationChannelNewMessage.text
            case .statusChange: return L10n.stgTxtNotificationChannelStatusChange.text
            case .newPharmacyInvoice: return L10n.stgTxtNotificationChannelNewPharmacyInvoice.text
            case .externalAccess: return L10n.stgTxtNotificationChannelExternalAccess.text
            }
        }

        var accessibilityIdentifier: String {
            switch self {
            case .newPrescription: return A11y.settings.notificationChannels
                .stgTogNotificationChannelNewPrescription
            case .newMessage: return A11y.settings.notificationChannels.stgTogNotificationChannelNewMessage
            case .statusChange: return A11y.settings.notificationChannels.stgTogNotificationChannelStatusChange
            case .newPharmacyInvoice: return A11y.settings.notificationChannels
                .stgTogNotificationChannelNewPharmacyInvoice
            case .externalAccess: return A11y.settings.notificationChannels.stgTogNotificationChannelExternalAccess
            }
        }
    }

    enum Action: Equatable {
        case task
        /// A channel toggle was changed by the user.
        case channelToggled(id: ChannelID, enabled: Bool)
        /// The user tapped the row that opens the registered pushers/devices list.
        case registeredPushersTapped
        /// The user tapped the "Anmelden" button on the not-authenticated bottom banner.
        case showCardWall
        case response(Response)
        case alert(PresentationAction<Alert>)
        case destination(PresentationAction<Destination.Action>)

        enum Response: Equatable {
            /// Result of the proactive authentication check performed on entry.
            case authenticationChecked(Bool)
            /// Result of evaluating which consent dialog to present on entry.
            case presentConsent(authorizationDenied: Bool)
            case registered(PushNotificationChannelsDomain.RegistrationOutcome)
            /// Channel configuration finished; `success` reflects the outcome for the given channel.
            case channelConfigured(id: ChannelID, enabled: Bool, success: Bool)
            /// Result of renewing the pusher after the user turned a toggle on while unregistered.
            case channelReenabled(id: ChannelID, outcome: PushNotificationChannelsDomain.RegistrationOutcome)
            /// The pusher was de-registered at the Fachdienst (triggered when the last channel is disabled).
            case pusherDeregistered(success: Bool)
            /// Current channel subscription states loaded from the Fachdienst on entry.
            case channelsLoaded([ChannelState])
            /// This device's pusher no longer exists at the Fachdienst — deleted from another device, or
            /// dropped there after the push gateway rejected the pushkey. The local record has already
            /// been purged by the service, so the cached registration/toggle state must be reset.
            case registrationVanished
        }

        @CasePathable
        enum Alert: Equatable {
            /// [REQ:gemF_PushNotification:A_27183#1] User consents to receiving push notifications
            case confirmEnable
            case decline
            /// [REQ:gemF_PushNotification:A_27183#2] User opens the system settings to enable notifications
            case openSettings
        }
    }

    /// Mirrors `PushNotificationRegistrationService.RegistrationResult` for use in `Equatable` actions.
    enum RegistrationOutcome: Equatable {
        case registered
        case registeredAndSubscribed
        case notAuthenticated
        case permissionDenied
        case failed
    }

    @Reducer
    enum Destination {
        // sourcery: AnalyticsScreen = profile_registeredPushers
        case registeredPushers(RegisteredPushersDomain)
        // sourcery: AnalyticsScreen = cardWall
        case cardWall(CardWallIntroductionDomain)
    }

    @Dependency(\.pushNotificationRegistrationService) var registrationService
    @Dependency(\.apnsRegistrationService) var apnsRegistrationService
    @Dependency(\.openURLHandler) var openURLHandler
    @Dependency(\.userSessionProvider) var userSessionProvider
    @Dependency(\.serviceLocator) var serviceLocator

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .task:
                // Every meaningful action on this screen requires an authenticated Fachdienst
                // session; check proactively on entry so the bottom banner can be shown instead
                // of silently failing later.
                let profileId = state.profileId
                return .run { send in
                    let loginHandler = userSessionProvider.userSession(for: profileId).idpSessionLoginHandler
                    let isAuthenticated: Bool
                    do {
                        switch try await loginHandler.isAuthenticated().async() {
                        case .success(true): isAuthenticated = true
                        default: isAuthenticated = false
                        }
                    } catch {
                        isAuthenticated = false
                    }
                    await send(.response(.authenticationChecked(isAuthenticated)))
                }

            case let .response(.authenticationChecked(isAuthenticated)):
                state.needsAuthentication = !isAuthenticated
                guard isAuthenticated else { return .none }
                // [REQ:gemF_PushNotification:A_27182#1] Push notifications are disabled by default; the user
                // must actively consent via the dialog shown on entry per profile.
                let profileId = state.profileId
                if state.isRegistered {
                    // Already registered: load the current channel subscription states from the Fachdienst
                    // (GET /channels/{pushkey}) so the toggles reflect the server-side configuration.
                    return .run { send in
                        let states = try await registrationService.loadChannels(profileId)
                        await send(.response(.channelsLoaded(states)))
                    } catch: { error, send in
                        // A vanished pusher is not a transient failure: reflect it so the toggles offer
                        // re-registration. Everything else keeps the last known values — a network blip
                        // must not reset state.
                        if case PushNotificationRegistrationError.notRegistered = error {
                            await send(.response(.registrationVanished))
                        }
                        // TODO: surface channel-load errors/timeouts to the user once error handling is defined // swiftlint:disable:this todo line_length
                    }
                }
                // Present the consent dialog automatically only the first time per user, ever. After that,
                // entering the screen shows the (off) toggles without nagging; the user can still opt in by
                // flipping a toggle, which re-evaluates consent.
                return .run { send in
                    guard !registrationService.hasPresentedConsentAlert(profileId) else { return }
                    let denied = await apnsRegistrationService.isAuthorizationDenied()
                    await send(.response(.presentConsent(authorizationDenied: denied)))
                }

            case let .response(.presentConsent(authorizationDenied)):
                // If the user previously denied notifications at the OS level, the app can no longer
                // re-prompt; point them to the system settings instead of the consent dialog. Only mark
                // as presented once the real yes/no consent question is actually shown — the settings
                // redirect doesn't count, so the real question still gets asked once permission is fixed.
                if authorizationDenied {
                    state.alert = Self.settingsAlert
                } else {
                    registrationService.markConsentAlertPresented(state.profileId)
                    state.alert = Self.consentAlert
                }
                return .none

            case .alert(.presented(.confirmEnable)):
                state.isProcessing = true
                let profileId = state.profileId
                // [REQ:gemF_PushNotification:A_27172#2] Register the pusher and subscribe to all channels in
                // one reusable service operation.
                return .run { send in
                    let outcome: RegistrationOutcome
                    do {
                        switch try await registrationService.registerAndSubscribeAllChannels(profileId) {
                        case .registered: outcome = .registered
                        case .registeredAndSubscribed: outcome = .registeredAndSubscribed
                        case .notAuthenticated: outcome = .notAuthenticated
                        case .permissionDenied: outcome = .permissionDenied
                        }
                    } catch {
                        outcome = .failed
                    }
                    await send(.response(.registered(outcome)))
                }

            case .alert(.presented(.openSettings)):
                return .run { _ in
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        _ = await openURLHandler.open(url)
                    }
                }

            case .alert(.presented(.decline)), .alert(.dismiss):
                return .none

            case let .response(.registered(outcome)):
                state.isProcessing = false
                // Both outcomes mean the pusher is registered; the "…AllChannelsSubscribed" variant also
                // subscribed every channel server-side, so reflect that by turning all toggles on.
                state.isRegistered = outcome == .registered || outcome == .registeredAndSubscribed
                // The user denied the OS-level prompt: guide them to the system settings.
                if outcome == .permissionDenied {
                    state.alert = Self.settingsAlert
                }
                if outcome == .registeredAndSubscribed {
                    for index in state.channels.indices {
                        state.channels[index].value = true
                    }
                }
                return .none

            case let .channelToggled(id, enabled):
                guard let index = state.channels.firstIndex(where: { $0.id == id }) else { return .none }
                let profileId = state.profileId
                let channelIds = id.pushNotificationServiceChannelIds
                // Not registered (fresh, or after de-registration): consent was already given once, so
                // turning a toggle ON renews the pusher (set pusher) and subscribes that channel. Turning
                // off while unregistered is a no-op (everything is already off).
                guard state.isRegistered else {
                    guard enabled else { return .none }
                    // [REQ:gemF_PushNotification:A_27183#3] If the user turned notifications off at the OS level
                    // (`.denied`), we can no longer register: route them to the system settings instead of
                    // attempting (and failing) a registration. The toggle stays off until the effect confirms
                    // success (pessimistic), so nothing flickers on the denied path.
                    return .run { send in
                        if await apnsRegistrationService.isAuthorizationDenied() {
                            await send(.response(.channelReenabled(id: id, outcome: .permissionDenied)))
                            return
                        }
                        let outcome: RegistrationOutcome
                        do {
                            switch try await registrationService.registerAndSubscribeChannels(profileId, channelIds) {
                            case .registered: outcome = .registered
                            case .registeredAndSubscribed: outcome = .registeredAndSubscribed
                            case .notAuthenticated: outcome = .notAuthenticated
                            case .permissionDenied: outcome = .permissionDenied
                            }
                        } catch {
                            outcome = .failed
                        }
                        await send(.response(.channelReenabled(id: id, outcome: outcome)))
                    }
                }
                state.channels[index].value = enabled // optimistic
                return .run { send in
                    do {
                        try await registrationService.configureChannel(profileId, channelIds, enabled)
                        await send(.response(.channelConfigured(id: id, enabled: enabled, success: true)))
                    } catch PushNotificationRegistrationError.notRegistered {
                        // The pusher vanished while this screen was open. Reset, then replay the tap:
                        // `isRegistered` is false by then, so it takes the re-registration path instead.
                        await send(.response(.registrationVanished))
                        if enabled {
                            await send(.channelToggled(id: id, enabled: true))
                        }
                    } catch {
                        await send(.response(.channelConfigured(id: id, enabled: enabled, success: false)))
                    }
                }

            case let .response(.channelConfigured(id, enabled, success)):
                guard success else {
                    // Revert the optimistic toggle when the configure call failed.
                    if let index = state.channels.firstIndex(where: { $0.id == id }) {
                        state.channels[index].value = !enabled
                    }
                    return .none
                }
                // [REQ:gemF_PushNotification:A_27184#2] Disabling the last remaining channel revokes push
                // for this profile entirely: de-register the pusher (POST /pushers/v1/set, kind = null).
                // This is currently the only trigger for de-registration.
                guard !enabled, state.channels.allSatisfy({ !$0.value }) else { return .none }
                let profileId = state.profileId
                return .run { send in
                    do {
                        try await registrationService.deregister(profileId)
                        await send(.response(.pusherDeregistered(success: true)))
                    } catch {
                        await send(.response(.pusherDeregistered(success: false)))
                    }
                }

            case let .response(.pusherDeregistered(success)):
                // The pusher was removed at the Fachdienst; mark the profile as no longer registered so
                // the consent dialog is presented again on next entry. Keep the state on failure.
                if success {
                    state.isRegistered = false
                }
                return .none

            case .response(.registrationVanished):
                state.isRegistered = false
                for index in state.channels.indices {
                    state.channels[index].value = false
                }
                return .none

            case let .response(.channelReenabled(id, outcome)):
                // The unregistered toggle path is pessimistic: the toggle stayed off during the effect, so
                // only full success turns it on. All other outcomes leave it off (its existing value).
                switch outcome {
                case .registeredAndSubscribed:
                    // Pusher renewed and the channel subscribed: turn the toggle on.
                    state.isRegistered = true
                    if let index = state.channels.firstIndex(where: { $0.id == id }) {
                        state.channels[index].value = true
                    }
                case .registered:
                    // Renewed, but subscribing the channel failed: registration stands, toggle stays off.
                    state.isRegistered = true
                case .permissionDenied:
                    // OS-level notifications are off (denied): route the user to the system settings.
                    state.alert = Self.settingsAlert
                case .notAuthenticated, .failed:
                    break
                }
                return .none

            case let .response(.channelsLoaded(states)):
                // Reflect the server-side subscription state on the grouped toggles. A toggle reads as
                // "on" only when every Fachdienst channel it maps to is enabled; any disabled / not_set /
                // missing channel keeps it off (matching how toggling applies one state to the whole group).
                let statusById = Dictionary(states.map { ($0.id, $0.status) }) { first, _ in first }
                for index in state.channels.indices {
                    let groupIds = state.channels[index].id.pushNotificationServiceChannelIds
                    state.channels[index].value = groupIds.allSatisfy { statusById[$0] == .enabled }
                }
                return .none

            case .registeredPushersTapped:
                state.destination = .registeredPushers(.init(profileId: state.profileId))
                return .none

            case .showCardWall:
                state.destination = .cardWall(.init(
                    isNFCReady: serviceLocator.deviceCapabilities.isNFCReady,
                    profileId: state.profileId
                ))
                return .none

            case .destination(.presented(.cardWall(.delegate(.close)))):
                state.destination = nil
                return .send(.task)

            case .destination(.presented(.registeredPushers(.delegate(.thisDeviceDeregistered)))):
                // This device's pusher was deleted from the registered-devices list — same stale state as
                // a pusher that vanished server-side, so reuse that reset.
                return .send(.response(.registrationVanished))

            case .destination(.dismiss):
                // NFC/CAN+PIN card wall logins dismiss themselves via `@Dependency(\.dismiss)`
                // instead of sending `.delegate(.close)`, which only surfaces here as a plain
                // `.dismiss` — re-check auth/reload once that was the card wall being dismissed.
                if case .cardWall = state.destination {
                    return .send(.task)
                }
                return .none

            case .alert, .destination:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$destination, action: \.destination)
    }
}

extension PushNotificationChannelsDomain.Destination.State: Equatable {}
extension PushNotificationChannelsDomain.Destination.Action: Equatable {}

extension PushNotificationChannelsDomain {
    static let consentAlert: AlertState<Action.Alert> = AlertState {
        TextState(L10n.stgTxtNotificationsConsentTitle)
    } actions: {
        ButtonState(role: .cancel, action: .decline) {
            TextState(L10n.stgBtnNotificationsConsentNo)
        }
        ButtonState(action: .confirmEnable) {
            TextState(L10n.stgBtnNotificationsConsentYes)
        }
    } message: {
        TextState(L10n.stgTxtNotificationsConsentMessage)
    }

    /// Shown when the user has already denied notifications at the OS level and must enable them in
    /// the system settings (the app can no longer present the permission prompt itself).
    static let settingsAlert: AlertState<Action.Alert> = AlertState {
        TextState(L10n.stgTxtNotificationsSettingsTitle)
    } actions: {
        ButtonState(role: .cancel, action: .decline) {
            TextState(L10n.stgBtnNotificationsConsentNo)
        }
        ButtonState(action: .openSettings) {
            TextState(L10n.stgBtnNotificationsSettingsOpen)
        }
    } message: {
        TextState(L10n.stgTxtNotificationsSettingsMessage)
    }
}

extension PushNotificationChannelsDomain {
    enum Dummies {
        static let state = State(profileId: UUID())

        static let store = Store(
            initialState: state
        ) {
            PushNotificationChannelsDomain()
        }
    }
}

// swiftlint:enable type_body_length file_length
