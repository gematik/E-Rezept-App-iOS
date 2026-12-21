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

import ComposableArchitecture
import ConcurrencyExtras
@testable import eRpFeatures
import eRpResources
import Nimble
import XCTest

@MainActor
final class RegisteredPushersDomainTests: XCTestCase {
    let testProfileId = UUID()

    func testTask_loadsPushers_marksThisDeviceByPushkey() async {
        let pushers = [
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

        let store = TestStore(initialState: .init(profileId: testProfileId)) {
            RegisteredPushersDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.registeredPushkey = { _ in "pk-2" }
            dependencies.pushNotificationRegistrationService.listPushers = { _ in pushers }
        }

        await store.send(.task) { state in
            state.content = .loading([])
        }
        await store.receive(.response(.pushersLoaded(pushers: pushers, thisDevicePushkey: "pk-2"))) { state in
            state.content = .loaded([
                .init(
                    id: "pk-1",
                    deviceName: "iPhone",
                    appName: "E-Rezept",
                    isThisDevice: false,
                    pushkey: "pk-1",
                    appId: "de.gematik.erp4ios.eRezept.apns"
                ),
                .init(
                    id: "pk-2",
                    deviceName: "iPad",
                    appName: "E-Rezept",
                    isThisDevice: true,
                    pushkey: "pk-2",
                    appId: "de.gematik.erp4ios.eRezept.apns"
                ),
            ])
        }
    }

    func testTask_emptyDeviceName_fallsBackToAppNameThenUnknown() async {
        let pushers = [
            PusherInfo(appId: "app", pushkey: "pk-1", appDisplayName: "E-Rezept", deviceDisplayName: ""),
            PusherInfo(appId: "app", pushkey: "pk-2", appDisplayName: "", deviceDisplayName: ""),
        ]

        let store = TestStore(initialState: .init(profileId: testProfileId)) {
            RegisteredPushersDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.registeredPushkey = { _ in nil }
            dependencies.pushNotificationRegistrationService.listPushers = { _ in pushers }
        }

        await store.send(.task) { state in
            state.content = .loading([])
        }
        await store.receive(.response(.pushersLoaded(pushers: pushers, thisDevicePushkey: nil))) { state in
            state.content = .loaded([
                .init(
                    id: "pk-1",
                    deviceName: "E-Rezept",
                    appName: "E-Rezept",
                    isThisDevice: false,
                    pushkey: "pk-1",
                    appId: "app"
                ),
                .init(
                    id: "pk-2",
                    deviceName: L10n.stgTxtRegPushersUnknownDevice.text,
                    appName: "",
                    isThisDevice: false,
                    pushkey: "pk-2",
                    appId: "app"
                ),
            ])
        }
    }

    func testTask_loadFails_presentsAlert() async {
        let store = TestStore(initialState: .init(profileId: testProfileId)) {
            RegisteredPushersDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.registeredPushkey = { _ in nil }
            dependencies.pushNotificationRegistrationService.listPushers = { _ in
                struct LoadError: Error {}
                throw LoadError()
            }
        }

        await store.send(.task) { state in
            state.content = .loading([])
        }
        await store.receive(.response(.loadFailed)) { state in
            state.content = .notLoaded
            state.alert = RegisteredPushersDomain.loadErrorAlert
        }
    }

    // MARK: - delete

    private static let otherDeviceEntry = RegisteredPushersDomain.State.Entry(
        id: "pk-other",
        deviceName: "iPad",
        appName: "E-Rezept",
        isThisDevice: false,
        pushkey: "pk-other",
        appId: "de.gematik.erp4ios.eRezept.apns"
    )

    func testDeleteButtonTapped_presentsConfirmAlert() async {
        let store = TestStore(
            initialState: .init(profileId: testProfileId, content: .loaded([Self.otherDeviceEntry]))
        ) {
            RegisteredPushersDomain()
        }

        await store.send(.deleteButtonTapped(Self.otherDeviceEntry)) { state in
            state.alert = RegisteredPushersDomain.confirmDeleteAlert(for: Self.otherDeviceEntry)
        }
    }

    func testConfirmDelete_success_callsDeletePusherAndReloadsList() async {
        // swiftlint:disable:next large_tuple
        let capturedArgs = LockIsolated<(profileId: UUID, pushkey: String, appId: String)?>(nil)
        var initialState = RegisteredPushersDomain.State(
            profileId: testProfileId, content: .loaded([Self.otherDeviceEntry])
        )
        initialState.alert = RegisteredPushersDomain.confirmDeleteAlert(for: Self.otherDeviceEntry)

        let store = TestStore(initialState: initialState) {
            RegisteredPushersDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.deletePusher = { profileId, pushkey, appId in
                capturedArgs.setValue((profileId, pushkey, appId))
            }
            dependencies.pushNotificationRegistrationService.registeredPushkey = { _ in nil }
            dependencies.pushNotificationRegistrationService.listPushers = { _ in [] }
        }

        await store.send(.alert(.presented(.confirmDelete(Self.otherDeviceEntry)))) { state in
            state.alert = nil
        }
        // Not this device: no `.delegate(.thisDeviceDeregistered)` — only reloads the list.
        await store.receive(.response(.deleteSucceeded(wasThisDevice: false)))
        await store.receive(.task) { state in
            state.content = .loading([Self.otherDeviceEntry])
        }
        await store.receive(.response(.pushersLoaded(pushers: [], thisDevicePushkey: nil))) { state in
            state.content = .loaded([])
        }

        expect(capturedArgs.value?.profileId) == testProfileId
        expect(capturedArgs.value?.pushkey) == "pk-other"
        expect(capturedArgs.value?.appId) == "de.gematik.erp4ios.eRezept.apns"
    }

    func testConfirmDelete_thisDevice_sendsDelegateThenReloadsList() async {
        let thisDeviceEntry = RegisteredPushersDomain.State.Entry(
            id: "pk-this",
            deviceName: "iPhone",
            appName: "E-Rezept",
            isThisDevice: true,
            pushkey: "pk-this",
            appId: "de.gematik.erp4ios.eRezept.apns"
        )
        var initialState = RegisteredPushersDomain.State(
            profileId: testProfileId, content: .loaded([thisDeviceEntry])
        )
        initialState.alert = RegisteredPushersDomain.confirmDeleteAlert(for: thisDeviceEntry)

        let store = TestStore(initialState: initialState) {
            RegisteredPushersDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.deletePusher = { _, _, _ in }
            dependencies.pushNotificationRegistrationService.registeredPushkey = { _ in nil }
            dependencies.pushNotificationRegistrationService.listPushers = { _ in [] }
        }

        await store.send(.alert(.presented(.confirmDelete(thisDeviceEntry)))) { state in
            state.alert = nil
        }
        // This device: the presenter (PushNotificationChannelsDomain) is notified its cached
        // registration/toggle state is stale, so it doesn't keep showing outdated channel toggles.
        await store.receive(.response(.deleteSucceeded(wasThisDevice: true)))
        await store.receive(.delegate(.thisDeviceDeregistered))
        await store.receive(.task) { state in
            state.content = .loading([thisDeviceEntry])
        }
        await store.receive(.response(.pushersLoaded(pushers: [], thisDevicePushkey: nil))) { state in
            state.content = .loaded([])
        }
    }

    func testConfirmDelete_failure_presentsDeleteErrorAlert() async {
        var initialState = RegisteredPushersDomain.State(
            profileId: testProfileId, content: .loaded([Self.otherDeviceEntry])
        )
        initialState.alert = RegisteredPushersDomain.confirmDeleteAlert(for: Self.otherDeviceEntry)

        let store = TestStore(initialState: initialState) {
            RegisteredPushersDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.deletePusher = { _, _, _ in
                struct DeleteError: Error {}
                throw DeleteError()
            }
        }

        await store.send(.alert(.presented(.confirmDelete(Self.otherDeviceEntry)))) { state in
            state.alert = nil
        }
        await store.receive(.response(.deleteFailed)) { state in
            state.alert = RegisteredPushersDomain.deleteErrorAlert
        }
    }

    func testCancelDelete_dismissesAlertWithoutDeleting() async {
        let deleteCalled = LockIsolated(false)
        var initialState = RegisteredPushersDomain.State(
            profileId: testProfileId, content: .loaded([Self.otherDeviceEntry])
        )
        initialState.alert = RegisteredPushersDomain.confirmDeleteAlert(for: Self.otherDeviceEntry)

        let store = TestStore(initialState: initialState) {
            RegisteredPushersDomain()
        } withDependencies: { dependencies in
            dependencies.pushNotificationRegistrationService.deletePusher = { _, _, _ in
                deleteCalled.setValue(true)
            }
        }

        await store.send(.alert(.presented(.cancelDelete))) { state in
            state.alert = nil
        }
        expect(deleteCalled.value) == false
    }
}
