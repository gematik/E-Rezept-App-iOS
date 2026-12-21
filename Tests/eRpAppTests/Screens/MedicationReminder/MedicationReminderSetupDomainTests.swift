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
import eRpKit
import Nimble
import UIKit
import UserNotifications
import XCTest

@MainActor
final class MedicationReminderSetupDomainTests: XCTestCase {
    typealias TestStore = TestStoreOf<MedicationReminderSetupDomain>

    static let now = Date()
    let calendar = Calendar.autoupdatingCurrent

    override func setUp() {
        super.setUp()
    }

    func testStore(
        with state: MedicationReminderSetupDomain.State = MedicationReminderSetupDomain.State(
            medicationSchedule: MedicationReminderSetupDomainTests.Fixtures.medicationScheduleZeroEntries,
            destination: nil
        )
    ) -> TestStore {
        TestStore(
            initialState: state
        ) {
            MedicationReminderSetupDomain()
        } withDependencies: { dependencies in
            dependencies.uuid = UUIDGenerator.incrementing
            dependencies.date = DateGenerator.constant(Self.now)
            dependencies.calendar = calendar
            dependencies.medicationScheduleRepository = .init(
                create: { _ in },
                readAll: { [] },
                read: { _ in nil },
                delete: { _ in }
            )
            dependencies.notificationScheduler = .init(
                schedule: { _ in },
                cancelAllPendingRequests: {},
                removeDeliveredNotification: { _ in },
                requestAuthorization: { _ in true },
                isAuthorized: { true }
            )
        }
    }

    func testAddButtonTapped() async {
        // given
        let sut = testStore()

        let expectedNewEntry = MedicationSchedule.Entry(
            id: UUID(0),
            title: "1",
            hourComponent: calendar.component(.hour, from: Self.now),
            minuteComponent: calendar.component(.minute, from: Self.now),
            dosageForm: "Dosis",
            amount: "1"
        )

        // then
        await sut.send(.addButtonPressed) { state in
            state.medicationSchedule.entries = [expectedNewEntry]
        }

        var schedule = sut.state.medicationSchedule
        // when setting the time of the first entry to 12:00
        var expectedNewEntry1200 = expectedNewEntry
        expectedNewEntry1200.hourComponent = 12
        expectedNewEntry1200.minuteComponent = 00
        schedule.entries = [expectedNewEntry1200]

        await sut.send(.set(\.medicationSchedule, schedule)) { state in
            // then the time is updated
            state.medicationSchedule.entries = [expectedNewEntry1200]
        }

        // when tapping the add button again
        var expectedSecondEntry = expectedNewEntry1200
        expectedSecondEntry.id = UUID(1)

        await sut.send(.addButtonPressed) { state in
            // then time and amount are carried over from the last entry expectedNewEntry1200
            state.medicationSchedule.entries = [expectedNewEntry1200, expectedSecondEntry]
        }
    }

    func testSaveButtonTapped() async {
        let sut = testStore()

        await sut.send(.save)
        await sut.receive(.delegate(.saveButtonTapped(
            Self.Fixtures.medicationScheduleZeroEntries
        )))
        await sut.finish()
    }

    func testRepetitionTypeChanged() async {
        let sut = testStore()

        await sut.send(.repetitionTypeChanged(.infinite)) { state in
            state.medicationSchedule.end = Date.distantFuture
        }

        await sut.send(.repetitionTypeChanged(.finite)) { state in
            state.medicationSchedule.end = MedicationReminderSetupDomainTests.now
        }
    }

    func testBindingEndDateBeforeStartDate() async {
        let sut = testStore()
        var medicationScheduleWithFutureStartDate = Fixtures.medicationScheduleZeroEntries
        medicationScheduleWithFutureStartDate.start = Self.now.addingTimeInterval(60 * 60 * 24 * 7 * 3)

        await sut.send(.binding(.set(\.medicationSchedule, medicationScheduleWithFutureStartDate))) { state in
            state.medicationSchedule.start = medicationScheduleWithFutureStartDate.start
            state.medicationSchedule.end = medicationScheduleWithFutureStartDate.start
        }
        await sut.finish()
    }

    // MARK: - Notification authorization

    private func inactiveScheduleState() -> MedicationReminderSetupDomain.State {
        var schedule = Fixtures.medicationScheduleZeroEntries
        schedule.isActive = false
        return .init(medicationSchedule: schedule)
    }

    func testOnAppear_whenDenied_setsNotificationsDisabled() async {
        let store = TestStore(initialState: inactiveScheduleState()) {
            MedicationReminderSetupDomain()
        } withDependencies: { dependencies in
            dependencies.userNotificationAuthorization.status = { .denied }
        }

        // No alert on appear — only the display flag is set, so the toggle reads as "off".
        await store.send(.onAppear)
        await store.receive(.notificationsDisabledChanged(true)) { state in
            state.notificationsDisabled = true
        }
    }

    func testOnAppear_whenAuthorized_clearsNotificationsDisabled() async {
        var state = inactiveScheduleState()
        state.notificationsDisabled = true
        let store = TestStore(initialState: state) {
            MedicationReminderSetupDomain()
        } withDependencies: { dependencies in
            dependencies.userNotificationAuthorization.status = { .authorized }
        }

        await store.send(.onAppear)
        await store.receive(.notificationsDisabledChanged(false)) { state in
            state.notificationsDisabled = false
        }
    }

    func testActiveToggled_on_whenDenied_showsAlertAndStaysOff() async {
        let store = TestStore(initialState: inactiveScheduleState()) {
            MedicationReminderSetupDomain()
        } withDependencies: { dependencies in
            dependencies.userNotificationAuthorization.status = { .denied }
        }

        // Pessimistic: state does not change until authorization is resolved. Denied → shown off + alert.
        await store.send(.activeToggled(true))
        await store.receive(.notificationsDenied) { state in
            state.notificationsDisabled = true
            state.alert = MedicationReminderSetupDomain.notificationsDisabledAlert
        }
    }

    func testActiveToggled_on_whenAuthorized_activates() async {
        let store = TestStore(initialState: inactiveScheduleState()) {
            MedicationReminderSetupDomain()
        } withDependencies: { dependencies in
            dependencies.userNotificationAuthorization.status = { .authorized }
        }

        await store.send(.activeToggled(true))
        await store.receive(.activationAuthorizationResolved(granted: true)) { state in
            state.medicationSchedule.isActive = true
        }
    }

    func testActiveToggled_on_whenNotDetermined_granted_activates() async {
        let store = TestStore(initialState: inactiveScheduleState()) {
            MedicationReminderSetupDomain()
        } withDependencies: { dependencies in
            dependencies.userNotificationAuthorization.status = { .notDetermined }
            dependencies.userNotificationAuthorization.request = { _ in true }
        }

        await store.send(.activeToggled(true))
        await store.receive(.activationAuthorizationResolved(granted: true)) { state in
            state.medicationSchedule.isActive = true
        }
    }

    func testActiveToggled_on_whenNotDetermined_deniedAtPrompt_staysOffNoAlert() async {
        let store = TestStore(initialState: inactiveScheduleState()) {
            MedicationReminderSetupDomain()
        } withDependencies: { dependencies in
            dependencies.userNotificationAuthorization.status = { .notDetermined }
            dependencies.userNotificationAuthorization.request = { _ in false }
        }

        await store.send(.activeToggled(true))
        // Denied at the system prompt → shown as off (no alert); a retry hits the `.denied` branch.
        await store.receive(.activationAuthorizationResolved(granted: false)) { state in
            state.notificationsDisabled = true
        }
    }

    func testActiveToggled_off_deactivates() async {
        // Fixtures.medicationScheduleZeroEntries is active.
        let store = TestStore(initialState: .init(medicationSchedule: Fixtures.medicationScheduleZeroEntries)) {
            MedicationReminderSetupDomain()
        }

        await store.send(.activeToggled(false)) { state in
            state.medicationSchedule.isActive = false
        }
    }

    func testOpenSettings_opensSystemSettingsURL() async {
        let openedURL = LockIsolated<URL?>(nil)
        var state = inactiveScheduleState()
        state.alert = MedicationReminderSetupDomain.notificationsDisabledAlert
        let store = TestStore(initialState: state) {
            MedicationReminderSetupDomain()
        } withDependencies: { dependencies in
            dependencies.openURLHandler.open = { url in
                openedURL.setValue(url)
                return true
            }
        }

        await store.send(.alert(.presented(.openSettings))) { state in
            state.alert = nil // dismissed automatically after the button action
        }
        expect(openedURL.value?.absoluteString) == UIApplication.openSettingsURLString
    }
}

extension MedicationReminderSetupDomainTests {
    enum Fixtures {
        static let medicationScheduleZeroEntries: MedicationSchedule = {
            let now = Date()
            return MedicationSchedule(
                id: UUID(),
                start: now,
                end: now.addingTimeInterval(60 * 60 * 24 * 7),
                title: "",
                dosageInstructions: "",
                taskId: "123.4567.8901",
                isActive: true,
                entries: []
            )
        }()
    }
}
