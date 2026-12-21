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

// swiftlint:disable file_length

import CodedError
import Combine
import ComposableArchitecture
import eRpKit
import eRpResources
import FeatureHelpers
import Foundation
import IDP
import UIKit // for UIApplication.openSettingsURLString
import UserNotifications

@Reducer
struct MedicationReminderSetupDomain {
    @Reducer
    enum Destination {
        @ReducerCaseEphemeral
        // sourcery: AnalyticsScreen = alert
        case alert(ErpAlertState<Never>)
        // sourcery: AnalyticsScreen = medicationReminder_repetitionDetails
        case repetitionDetails(EmptyDomain)
        // sourcery: AnalyticsScreen = medicationReminder_dosageInstruction
        case dosageInstructionsInfo(DosageInstructionsDomain)
    }

    @CodedError("036")
    enum Error: Swift.Error, Equatable {
        @ErrorCode("01")
        case generic(String)
    }

    @ObservableState
    struct State: Equatable {
        init(
            medicationSchedule: MedicationSchedule,
            destination: Destination.State? = nil
        ) {
            self.destination = destination
            self.medicationSchedule = medicationSchedule
        }

        @Presents var destination: Destination.State?
        /// Alert shown when notifications are disabled at the OS level (routes to system settings).
        @Presents var alert: AlertState<Action.Alert>?

        var medicationSchedule: MedicationSchedule
        var focus: Field?
        /// `true` when OS notifications are not authorized (denied / not determined). While set, the activation
        /// toggle is displayed as "off" (the reminder cannot fire); tapping it triggers the settings alert /
        /// system prompt. Set on `onAppear` and updated when the user resolves authorization.
        var notificationsDisabled = false

        /// The activation toggle's displayed value: the reminder's persisted `isActive`, forced off while
        /// notifications are unavailable. Tapping the toggle (see `activeToggled`) resolves authorization.
        var reminderActiveDisplayed: Bool {
            medicationSchedule.isActive && !notificationsDisabled
        }

        enum Field: Hashable {
            case time(UUID)
            case dose(UUID)
        }

        var repetitionValue: String {
            if medicationSchedule.weekdays.isEmpty {
                return L10n.medReminderTxtWeekdayNone.text
            } else if medicationSchedule.weekdays.count == MedicationSchedule.Weekday.allCases.count {
                return L10n.medReminderTxtWeekdayEveryDay.text
            } else {
                return medicationSchedule.weekdays
                    .sorted { $0.rawValue < $1.rawValue }
                    .map(\.nameAbbreviated)
                    .joined(separator: ", ")
            }
        }

        var isWeekdaySelected: (MedicationSchedule.Weekday) -> Bool {
            { weekday in
                medicationSchedule.weekdays.contains(weekday)
            }
        }
    }

    enum Action: BindableAction, Equatable {
        case onAppear
        case addButtonPressed
        case delete(IndexSet)
        case save

        /// The "active" toggle was changed by the user.
        case activeToggled(Bool)
        /// Result of the on-appear authorization check: whether notifications are disabled (denied / not determined).
        case notificationsDisabledChanged(Bool)
        /// Result of resolving authorization after the user tried to turn the reminder on.
        case activationAuthorizationResolved(granted: Bool)
        /// Notifications are denied at the OS level: keep the reminder shown as off and route to settings.
        case notificationsDenied

        case showRepetitionDetails
        case repetitionWeekdayButtonTapped(MedicationSchedule.Weekday)
        case repetitionTypeChanged(MedicationSchedule.RepetitionType)

        case showDosageInstructionsInfo

        /// testing example, should be moved to appDelegate didFinishLaunching
        case authorizationErrorReceived(Error)

        case delegate(Delegate)
        case binding(BindingAction<State>)
        case destination(PresentationAction<Destination.Action>)
        case alert(PresentationAction<Alert>)

        enum Delegate: Equatable {
            case saveButtonTapped(MedicationSchedule)
        }

        enum Alert: Equatable {
            /// The user opens the system settings to re-enable notifications.
            case openSettings
        }
    }

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce(core)
            .ifLet(\.$destination, action: \.destination)
            .ifLet(\.$alert, action: \.alert)
    }

    @Dependency(\.uuid) var uuid
    @Dependency(\.date) var date
    @Dependency(\.calendar) var calendar
    @Dependency(\.notificationScheduler) var notificationScheduler
    @Dependency(\.medicationScheduleRepository) var medicationScheduleRepository
    @Dependency(\.userNotificationAuthorization) var userNotificationAuthorization
    @Dependency(\.openURLHandler) var openURLHandler

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func core(into state: inout State, action: Action) -> Effect<Action> {
        switch action {
        case .onAppear:
            // Reflect the OS notification-authorization state on the activation toggle: when notifications are
            // not authorized (denied / not determined) the toggle is displayed as "off" (the reminder cannot
            // fire). No alert is shown on appear — only tapping the toggle triggers it.
            return .run { send in
                let status = await userNotificationAuthorization.status()
                await send(.notificationsDisabledChanged(status == .denied || status == .notDetermined))
            }
        case let .notificationsDisabledChanged(disabled):
            state.notificationsDisabled = disabled
            return .none
        case let .activeToggled(isOn):
            // Turning off is always allowed and immediate. Turning on requires notification permission, so we
            // resolve it before activating (the toggle is displayed off until then via `notificationsDisabled`).
            guard isOn else {
                state.medicationSchedule.isActive = false
                return .none
            }
            return .run { send in
                switch await userNotificationAuthorization.status() {
                case .denied:
                    // Cannot re-prompt → keep the reminder shown as off and route the user to the settings.
                    await send(.notificationsDenied)
                case .notDetermined:
                    // First time: ask via the system prompt (no "go to settings" alert here).
                    let granted = await (try? userNotificationAuthorization
                        .request([.alert, .sound, .badge])) ?? false
                    await send(.activationAuthorizationResolved(granted: granted))
                default: // .authorized / provisional / ephemeral
                    await send(.activationAuthorizationResolved(granted: true))
                }
            }
        case let .activationAuthorizationResolved(granted):
            state.notificationsDisabled = !granted
            if granted {
                state.medicationSchedule.isActive = true
            }
            return .none
        case .notificationsDenied:
            state.notificationsDisabled = true
            state.alert = Self.notificationsDisabledAlert
            return .none
        case .alert(.presented(.openSettings)):
            return .run { _ in
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    _ = await openURLHandler.open(url)
                }
            }
        case .alert:
            return .none
        case .addButtonPressed:
            let hourComponentSuggestion: Int
            let minuteComponentSuggestion: Int
            let amountSuggestion: String
            if let lastEntry = state.medicationSchedule.entries.last {
                hourComponentSuggestion = lastEntry.hourComponent
                minuteComponentSuggestion = lastEntry.minuteComponent
                amountSuggestion = lastEntry.amount
            } else {
                let date = date.now
                hourComponentSuggestion = calendar.component(.hour, from: date)
                minuteComponentSuggestion = calendar.component(.minute, from: date)
                amountSuggestion = "1"
            }
            let scheduleEntry = MedicationSchedule.Entry(
                id: uuid(),
                title: "1",
                hourComponent: hourComponentSuggestion,
                minuteComponent: minuteComponentSuggestion,
                dosageForm: L10n.medReminderTxtTimeScheduleDosageLabel.text,
                amount: amountSuggestion
            )
            state.medicationSchedule.entries.append(scheduleEntry)
            return .none
        case let .delete(indexSet):
            state.medicationSchedule.entries.remove(atOffsets: indexSet)
            return .none
        case let .binding(action):
            switch action {
            case \.medicationSchedule:
                // Prevents that the user can set a start date after the end date
                if state.medicationSchedule.end < state.medicationSchedule.start {
                    state.medicationSchedule.end = state.medicationSchedule.start
                }
            default:
                break
            }
            return .none
        case .destination(.presented(.dosageInstructionsInfo(.delegate(.close)))):
            state.destination = nil
            return .none
        case .destination:
            return .none
        case let .authorizationErrorReceived(error):
            // todomedicationReminder maybe a more specific error?
            state.destination = .alert(ErpAlertState(
                for: error,
                title: nil
            ) {
                ButtonState(role: .cancel) {
                    .init(L10n.alertBtnOk)
                }
            })
            return .none
        case .save:
            return .run { [medicationSchedule = state.medicationSchedule] send in
                do {
                    _ = try await notificationScheduler.requestAuthorization([.alert, .sound, .badge])
                } catch {
                    await send(.authorizationErrorReceived(.generic(error.localizedDescription)))
                    return
                }
                do {
                    try await medicationScheduleRepository.create(medicationSchedule)
                } catch {
                    // todomedicationReminder maybe another (specific) error?
                    await send(.authorizationErrorReceived(.generic(error.localizedDescription)))
                    return
                }
                await send(.delegate(.saveButtonTapped(medicationSchedule)))
            }
        case let .repetitionWeekdayButtonTapped(weekday):
            if state.medicationSchedule.weekdays.contains(weekday) {
                state.medicationSchedule.weekdays.remove(weekday)
            } else {
                state.medicationSchedule.weekdays.insert(weekday)
            }
            return .none
        case let .repetitionTypeChanged(type):
            switch type {
            case .finite:
                state.medicationSchedule.end = date.now
            case .infinite:
                state.medicationSchedule.end = Date.distantFuture
            }
            return .none
        case .showRepetitionDetails:
            state.destination = .repetitionDetails(.init())
            return .none
        case .showDosageInstructionsInfo:
            let dosageInstructionsState = DosageInstructionsDomain.State(
                dosageInstructions: state.medicationSchedule.dosageInstructions
            )
            state.destination = .dosageInstructionsInfo(dosageInstructionsState)
            return .none
        case .delegate:
            return .none
        }
    }
}

extension MedicationReminderSetupDomain {
    /// Alert prompting the user to re-enable notifications in the system settings (shown when the OS-level
    /// notification authorization is `.denied`).
    static let notificationsDisabledAlert: AlertState<Action.Alert> = AlertState {
        TextState(L10n.medReminderTxtNotificationsDisabledAlertTitle)
    } actions: {
        ButtonState(action: .openSettings) {
            TextState(L10n.medReminderBtnNotificationsDisabledAlertOpenSettings)
        }
        ButtonState(role: .cancel) {
            TextState(L10n.medReminderBtnNotificationsDisabledAlertCancel)
        }
    } message: {
        TextState(L10n.medReminderTxtNotificationsDisabledAlertMessage)
    }
}

extension MedicationSchedule {
    enum RepetitionType {
        case finite
        case infinite
    }

    var repetitionType: RepetitionType {
        end == Date.distantFuture ? .infinite : .finite
    }
}

@Reducer
struct DosageInstructionsDomain {
    @ObservableState
    struct State: Equatable {
        let title: String
        let description: String

        init(dosageInstructions: String?) {
            title = L10n.prscDtlTxtDosageInstructions.text

            guard let dosageInstructions, !dosageInstructions.isEmpty else {
                description = L10n.prscDtlTxtMissingDosageInstructions.text
                return
            }
            let instructions = MedicationReminderParser.parseFromDosageInstructions(dosageInstructions)

            if !instructions.isEmpty {
                var description = L10n.prscDtlTxtDosageInstructionsFormatted.text + "\n\n"
                description += instructions.map(\.description).joined(separator: "\n")
                self.description = description
            } else if dosageInstructions
                .localizedCaseInsensitiveContains(ErpPrescription.Key.MedicationRequest.dosageInstructionDj) {
                description = L10n.prscDtlTxtDosageInstructionsDf.text
            } else {
                description = L10n.prscDtlTxtDosageInstructionsNote.text
            }
        }
    }

    enum Action: Equatable {
        case delegate(Delegate)

        enum Delegate: Equatable {
            case close
        }
    }

    var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .delegate:
                return .none
            }
        }
    }
}

extension MedicationReminderSetupDomain {
    enum Dummies {
        static let state = State(medicationSchedule: MedicationSchedule.mock1)

        static let store = Store(
            initialState: state
        ) {
            MedicationReminderSetupDomain()
        }

        static func storeFor(_ state: State) -> StoreOf<MedicationReminderSetupDomain> {
            Store(
                initialState: state
            ) {
                MedicationReminderSetupDomain()
            }
        }
    }
}

extension MedicationSchedule {
    static var mock1: Self {
        @Dependency(\.uuid) var uuid
        @Dependency(\.date) var date

        return MedicationSchedule(
            id: uuid(),
            start: date(),
            end: date().addingTimeInterval(60 * 60 * 24 * 7),
            title: "Medication Title",
            dosageInstructions: "Medication Instructions",
            taskId: "123.4567.890",
            isActive: true,
            weekdays: [.monday, .wednesday, .friday],
            entries: IdentifiedArray(
                uniqueElements: [
                    .mock1,
                ]
            )
        )
    }

    static var mock2: Self {
        @Dependency(\.uuid) var uuid
        @Dependency(\.date) var date

        let entryMock1 = Entry(
            id: uuid(),
            title: "Entry1 Title",
            hourComponent: 10,
            minuteComponent: 5,
            dosageForm: "Dosage(s)",
            amount: "2"
        )
        let entryMock2 = Entry(
            id: uuid(),
            title: "Entry2 Title",
            hourComponent: 14,
            minuteComponent: 5,
            dosageForm: "Dosage(s)",
            amount: "1"
        )
        let entryMock3 = Entry(
            id: uuid(),
            title: "Entry3 Title",
            hourComponent: 0,
            minuteComponent: 0,
            dosageForm: "Dosage(s)",
            amount: "3"
        )
        let entryMock4 = Entry(
            id: uuid(),
            title: "Entry4 Title",
            hourComponent: 16,
            minuteComponent: 0,
            dosageForm: "Dosage(s)",
            amount: "2"
        )

        return MedicationSchedule(
            id: uuid(),
            start: date(),
            end: date().addingTimeInterval(60 * 60 * 24 * 7),
            title: "Gerafenac Salbe 30 mg",
            dosageInstructions: "Some Medication Instructions",
            taskId: "123.4567.891",
            isActive: true,
            entries: IdentifiedArray(
                uniqueElements: [
                    entryMock1,
                    entryMock2,
                    entryMock3,
                    entryMock4,
                ]
            )
        )
    }
}

extension MedicationSchedule.Entry {
    static var mock1: Self {
        @Dependency(\.uuid) var uuid
        @Dependency(\.date) var date
        @Dependency(\.calendar) var calendar

        let entryDate = date().addingTimeInterval(60 * 5)
        return MedicationSchedule.Entry(
            id: uuid(),
            title: "Entry Title",
            hourComponent: calendar.component(.hour, from: entryDate),
            minuteComponent: calendar.component(.minute, from: entryDate),
            dosageForm: "Dosage(s)",
            amount: "1"
        )
    }
}

extension MedicationSchedule.Weekday {
    var name: String {
        switch self {
        case .monday: return L10n.medReminderTxtWeekdayMonday.text
        case .tuesday: return L10n.medReminderTxtWeekdayTuesday.text
        case .wednesday: return L10n.medReminderTxtWeekdayWednesday.text
        case .thursday: return L10n.medReminderTxtWeekdayThursday.text
        case .friday: return L10n.medReminderTxtWeekdayFriday.text
        case .saturday: return L10n.medReminderTxtWeekdaySaturday.text
        case .sunday: return L10n.medReminderTxtWeekdaySunday.text
        }
    }

    var nameAbbreviated: String {
        switch self {
        case .monday: return L10n.medReminderTxtWeekdayMondayAbbreviated.text
        case .tuesday: return L10n.medReminderTxtWeekdayTuesdayAbbreviated.text
        case .wednesday: return L10n.medReminderTxtWeekdayWednesdayAbbreviated.text
        case .thursday: return L10n.medReminderTxtWeekdayThursdayAbbreviated.text
        case .friday: return L10n.medReminderTxtWeekdayFridayAbbreviated.text
        case .saturday: return L10n.medReminderTxtWeekdaySaturdayAbbreviated.text
        case .sunday: return L10n.medReminderTxtWeekdaySundayAbbreviated.text
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .monday: return A11y.medicationReminder.medReminderBtnWeekdayMonday
        case .tuesday: return A11y.medicationReminder.medReminderBtnWeekdayTuesday
        case .wednesday: return A11y.medicationReminder.medReminderBtnWeekdayWednesday
        case .thursday: return A11y.medicationReminder.medReminderBtnWeekdayThursday
        case .friday: return A11y.medicationReminder.medReminderBtnWeekdayFriday
        case .saturday: return A11y.medicationReminder.medReminderBtnWeekdaySaturday
        case .sunday: return A11y.medicationReminder.medReminderBtnWeekdaySunday
        }
    }
}

extension MedicationReminderSetupDomain.Destination.State: Equatable {}
extension MedicationReminderSetupDomain.Destination.Action: Equatable {}

// swiftlint:enable file_length
