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

import CodedError
import Combine
import ComposableArchitecture
import eRpKit
import eRpLocalStorage
import eRpResources
import ErxTaskRepository
import FeatureHelpers
import Foundation
import SwiftUI

@Reducer
struct MedicationReminderListDomain {
    @Reducer
    enum Destination {
        case medicationReminder(MedicationReminderSetupDomain)
        @ReducerCaseEphemeral
        // sourcery: AnalyticsScreen = alert
        case alert(ErpAlertState<Never>)
    }

    @CodedError("042")
    enum Error: Swift.Error, Equatable {
        @ErrorCode("01")
        case generic(String)
    }

    @ObservableState
    struct State: Equatable {
        var profileMedicationReminder: [ProfileMedicationReminder] = []
        @Presents var destination: Destination.State?
        /// `true` when OS notifications are not authorized (denied / not determined). While set, every list
        /// entry is displayed as "off" — the reminders cannot fire, regardless of their persisted `isActive`.
        var notificationsDisabled = false

        /// Display-only projection of `profileMedicationReminder`: identical, except every schedule's
        /// `isActive` is forced off while notifications are unavailable (`notificationsDisabled`) — the
        /// reminders cannot fire, so they must read as "off". The persisted `profileMedicationReminder` is
        /// left untouched (it is the source of truth for selection/deletion); `selectMedicationReminder`
        /// resolves the real schedule by id so navigation/save never see the forced-off copy.
        var profileMedicationRemindersToDisplay: [ProfileMedicationReminder] {
            guard notificationsDisabled else { return profileMedicationReminder }
            return profileMedicationReminder.map { entry in
                ProfileMedicationReminder(
                    profile: entry.profile,
                    medicationProfileReminderList: entry.medicationProfileReminderList.map { schedule in
                        var displayed = schedule
                        displayed.isActive = false
                        return displayed
                    }
                )
            }
        }
    }

    struct ProfileMedicationReminder: Identifiable, Equatable {
        var id: UUID {
            profile.id
        }

        var profile: UserProfile
        var medicationProfileReminderList: [MedicationSchedule]
    }

    enum Action: Equatable {
        case loadAllProfiles
        case loadReceived(Result<[UserProfile], UserProfileServiceError>)

        case loadProfileMedicationReminder([UserProfile])
        case profileMedicationReminderReceived([MedicationSchedule], UserProfile)
        case profileMedicationReminderFailed(Error)
        /// All profiles' reminders have been loaded — evaluate the notification-authorization state.
        case finishedLoadingReminders
        /// Result of the authorization check: whether notifications are disabled (denied / not determined).
        case notificationsDisabledChanged(Bool)

        case deleteFromProfileMedicationReminderList(UUID, IndexSet)

        case selectMedicationReminder(MedicationSchedule)
        case destination(PresentationAction<Destination.Action>)
    }

    var body: some ReducerOf<Self> {
        Reduce(core)
            .ifLet(\.$destination, action: \.destination)
    }

    @Dependency(\.schedulers) var schedulers: Schedulers
    @Dependency(\.medicationScheduleRepository) var medicationScheduleRepository: MedicationScheduleRepository
    @Dependency(\.userProfileService) var userProfileService: UserProfileService
    @Dependency(\.userNotificationAuthorization) var userNotificationAuthorization

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func core(state: inout State, action: Action) -> Effect<Action> {
        switch action {
        case .loadAllProfiles:
            return .publisher(
                userProfileService.userProfilesPublisher()
                    .first()
                    .catchToPublisher()
                    .map(Action.loadReceived)
                    .receive(on: schedulers.main)
                    .eraseToAnyPublisher
            )
        case let .loadReceived(.failure(error)):
            state.destination = .alert(ErpAlertState(
                for: error,
                title: nil
            ) {
                ButtonState(role: .cancel) {
                    .init(L10n.alertBtnOk)
                }
            })
            return .none
        case let .loadReceived(.success(profiles)):
            state.profileMedicationReminder = []
            return .send(.loadProfileMedicationReminder(profiles))
        case let .loadProfileMedicationReminder(profiles):
            return .run { send in
                do {
                    for userProfile in profiles {
                        var schedule: [MedicationSchedule] = []
                        // sort the schedules in the same order the data store would order the corresponding tasks
                        // to the MainView
                        let tasksSorted = userProfile.profile.erxTasks.sorted { task1, task2 in
                            guard let authoredOn1 = task1.authoredOn,
                                  let authoredOn2 = task2.authoredOn
                            else { return true }
                            return authoredOn1 > authoredOn2
                        }
                        for task in tasksSorted {
                            if let single = try await medicationScheduleRepository.read(task.identifier) {
                                schedule.append(single)
                            }
                        }
                        await send(.profileMedicationReminderReceived(schedule, userProfile))
                    }
                    await send(.finishedLoadingReminders)
                } catch {
                    await send(.profileMedicationReminderFailed(.generic(error.localizedDescription)))
                }
            }
        case let .profileMedicationReminderReceived(reminder, profile):
            state.profileMedicationReminder
                .append(ProfileMedicationReminder(profile: profile, medicationProfileReminderList: reminder))
            return .none
        case .finishedLoadingReminders:
            // Reflect the OS notification-authorization state on the list: when notifications are not
            // authorized (denied / not determined) every entry is shown as "off" (see `notificationsDisabled`),
            // because the reminders cannot fire regardless of their persisted `isActive`.
            return .run { send in
                let status = await userNotificationAuthorization.status()
                let disabled = status == .denied || status == .notDetermined
                await send(.notificationsDisabledChanged(disabled))
            }
        case let .notificationsDisabledChanged(disabled):
            state.notificationsDisabled = disabled
            return .none
        case let .profileMedicationReminderFailed(error):
            state.destination = .alert(ErpAlertState(
                for: error,
                title: nil
            ) {
                ButtonState(role: .cancel) {
                    .init(L10n.alertBtnOk)
                }
            })
            return .none
        case let .deleteFromProfileMedicationReminderList(
            profileMedicationReminderId,
            profileMedicationReminderListIndexSet
        ):
            guard let index = state.profileMedicationReminder
                .firstIndex(where: { $0.id == profileMedicationReminderId }) else {
                return .none
            }
            let profile = state.profileMedicationReminder[index]
            let schedulesToDelete = profile.medicationProfileReminderList
                .enumerated()
                .filter { profileMedicationReminderListIndexSet.contains($0.offset) }
                .map(\.element)
            state.profileMedicationReminder[index].medicationProfileReminderList
                .removeAll { schedulesToDelete.contains($0) }
            if state.profileMedicationReminder[index].medicationProfileReminderList.isEmpty {
                state.profileMedicationReminder.remove(at: index)
            }
            return .run { _ in
                try await medicationScheduleRepository.delete(schedulesToDelete)
            }
        case let .selectMedicationReminder(reminder):
            // `reminder` may be a display copy (with `isActive` forced off, see `profileMedicationRemindersToDisplay`).
            // Open the setup with the persisted schedule so its real `isActive` is preserved.
            let persisted = state.profileMedicationReminder
                .flatMap(\.medicationProfileReminderList)
                .first { $0.id == reminder.id } ?? reminder
            state.destination = .medicationReminder(.init(medicationSchedule: persisted))
            return .none
        case let .destination(.presented(.medicationReminder(.delegate(action)))):
            switch action {
            case .saveButtonTapped:
                state.destination = nil
                return .none
            }
        case .destination:
            return .none
        }
    }
}

extension MedicationReminderListDomain {
    enum Dummies {
        static let state = State()

        static let store = storeFor(state)

        static func storeFor(_ state: State) -> StoreOf<MedicationReminderListDomain> {
            Store(
                initialState: state
            ) {
                MedicationReminderListDomain()
            }
        }
    }
}

extension MedicationReminderListDomain.Destination.State: Equatable {}
extension MedicationReminderListDomain.Destination.Action: Equatable {}
