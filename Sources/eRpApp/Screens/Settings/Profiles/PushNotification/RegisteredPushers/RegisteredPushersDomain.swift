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

import CasePaths
import ComposableArchitecture
import eRpResources
import Foundation

/// Lists the pushers (devices) registered for the profile's user at the Fachdienst.
/// [REQ:gemF_PushNotification:A_27664#1] Displays the registered pushers to the user
@Reducer
struct RegisteredPushersDomain {
    @ObservableState
    struct State: Equatable {
        let profileId: UUID
        var content: Content
        @Presents var alert: AlertState<Action.Alert>?

        init(profileId: UUID, content: Content = .notLoaded) {
            self.profileId = profileId
            self.content = content
        }

        @CasePathable
        enum Content: Equatable {
            case notLoaded
            case loading([Entry])
            case loaded([Entry])
        }

        struct Entry: Identifiable, Equatable {
            /// Stable per device — the pusher `pushkey` (falls back to app_id + device name if absent).
            let id: String
            let deviceName: String
            let appName: String
            /// `true` when this pusher's `pushkey` matches the one this install registered locally.
            let isThisDevice: Bool
            /// The pusher's actual `pushkey`/`appId` — needed to target this specific pusher for
            /// deletion. May be empty if the Fachdienst returned an incomplete entry.
            let pushkey: String
            let appId: String
        }
    }

    enum Action: Equatable {
        case task
        case deleteButtonTapped(State.Entry)
        case response(Response)
        case alert(PresentationAction<Alert>)
        case delegate(Delegate)

        enum Response: Equatable {
            case pushersLoaded(pushers: [PusherInfo], thisDevicePushkey: String?)
            case loadFailed
            case deleteSucceeded(wasThisDevice: Bool)
            case deleteFailed
        }

        enum Alert: Equatable {
            case confirmDelete(State.Entry)
            case cancelDelete
        }

        /// Notifies the presenting screen (`PushNotificationChannelsDomain`) about events it needs to
        /// react to, since it doesn't otherwise observe this list.
        enum Delegate: Equatable {
            /// This device's own pusher was deleted from the list — the presenter's cached
            /// `isRegistered`/channel-toggle state is now stale and must be reset.
            case thisDeviceDeregistered
        }
    }

    @Dependency(\.pushNotificationRegistrationService) var registrationService

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .task:
                // Keep any previously loaded entries visible while refreshing.
                let currentEntries = state.content[case: \State.Content.Cases.loaded] ?? []
                state.content = .loading(currentEntries)
                let profileId = state.profileId
                return .run { send in
                    let thisDevicePushkey = registrationService.registeredPushkey(profileId)
                    let pushers = try await registrationService.listPushers(profileId)
                    await send(.response(.pushersLoaded(pushers: pushers, thisDevicePushkey: thisDevicePushkey)))
                } catch: { _, send in
                    await send(.response(.loadFailed))
                }

            case let .response(.pushersLoaded(pushers, thisDevicePushkey)):
                state.content = .loaded(pushers.map { Self.entry(for: $0, thisDevicePushkey: thisDevicePushkey) })
                return .none

            case .response(.loadFailed):
                state.content = .notLoaded
                state.alert = Self.loadErrorAlert
                return .none

            case let .deleteButtonTapped(entry):
                state.alert = Self.confirmDeleteAlert(for: entry)
                return .none

            case let .alert(.presented(.confirmDelete(entry))):
                let profileId = state.profileId
                let wasThisDevice = entry.isThisDevice
                return .run { send in
                    try await registrationService.deletePusher(profileId, entry.pushkey, entry.appId)
                    await send(.response(.deleteSucceeded(wasThisDevice: wasThisDevice)))
                } catch: { _, send in
                    await send(.response(.deleteFailed))
                }

            case .alert(.presented(.cancelDelete)), .alert(.dismiss):
                return .none

            case let .response(.deleteSucceeded(wasThisDevice)):
                guard wasThisDevice else { return .send(.task) }
                // Tell the presenter its cached registration/toggle state is now stale before
                // reloading this list, so it doesn't keep showing outdated channel toggles.
                return .merge(.send(.delegate(.thisDeviceDeregistered)), .send(.task))

            case .response(.deleteFailed):
                state.alert = Self.deleteErrorAlert
                return .none

            case .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    static func entry(for pusher: PusherInfo, thisDevicePushkey: String?) -> State.Entry {
        let deviceName: String
        if !pusher.deviceDisplayName.isEmpty {
            deviceName = pusher.deviceDisplayName
        } else if !pusher.appDisplayName.isEmpty {
            deviceName = pusher.appDisplayName
        } else {
            deviceName = L10n.stgTxtRegPushersUnknownDevice.text
        }
        let id = pusher.pushkey.isEmpty ? "\(pusher.appId)-\(pusher.deviceDisplayName)" : pusher.pushkey
        return State.Entry(
            id: id,
            deviceName: deviceName,
            appName: pusher.appDisplayName,
            isThisDevice: thisDevicePushkey != nil && pusher.pushkey == thisDevicePushkey,
            pushkey: pusher.pushkey,
            appId: pusher.appId
        )
    }
}

extension RegisteredPushersDomain {
    static let loadErrorAlert: AlertState<Action.Alert> = AlertState {
        TextState(L10n.stgTxtRegPushersErrorTitle)
    } actions: {
        ButtonState(role: .cancel) {
            TextState(L10n.alertBtnOk)
        }
    } message: {
        TextState(L10n.stgTxtRegPushersErrorMessage)
    }

    /// [REQ:gemF_PushNotification:A_27665#3] Confirmation before deleting a registered pusher.
    static func confirmDeleteAlert(for entry: State.Entry) -> AlertState<Action.Alert> {
        AlertState {
            TextState(L10n.stgTxtRegPushersDeleteConfirmTitle)
        } actions: {
            ButtonState(role: .destructive, action: .confirmDelete(entry)) {
                TextState(L10n.stgBtnRegPushersDeleteConfirmDelete)
            }
            ButtonState(role: .cancel, action: .cancelDelete) {
                TextState(L10n.stgBtnRegPushersDeleteConfirmCancel)
            }
        } message: {
            TextState(L10n.stgTxtRegPushersDeleteConfirmMessage)
        }
    }

    static let deleteErrorAlert: AlertState<Action.Alert> = AlertState {
        TextState(L10n.stgTxtRegPushersDeleteErrorTitle)
    } actions: {
        ButtonState(role: .cancel, action: .cancelDelete) {
            TextState(L10n.alertBtnOk)
        }
    } message: {
        TextState(L10n.stgTxtRegPushersDeleteErrorMessage)
    }
}

extension RegisteredPushersDomain {
    enum Dummies {
        static let entries: [State.Entry] = [
            .init(
                id: "pk-this",
                deviceName: "iPhone",
                appName: "E-Rezept",
                isThisDevice: true,
                pushkey: "pk-this",
                appId: "de.gematik.erp4ios.eRezept.apns"
            ),
            .init(
                id: "pk-other",
                deviceName: "iPad",
                appName: "E-Rezept",
                isThisDevice: false,
                pushkey: "pk-other",
                appId: "de.gematik.erp4ios.eRezept.apns"
            ),
        ]

        static let loadedState = State(profileId: UUID(), content: .loaded(entries))
        static let loadingState = State(profileId: UUID(), content: .loading([]))
        static let emptyState = State(profileId: UUID(), content: .loaded([]))

        static let store = Store(initialState: loadedState) {
            RegisteredPushersDomain()
        }
    }
}
