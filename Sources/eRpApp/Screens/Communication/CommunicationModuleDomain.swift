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
import ComposableArchitecture
import eRpKit
import eRpStyleKit
import FeatureCardWall
import FeatureCommunication
import FeatureEURedeem
import FeatureHelpers
import Foundation
import Pharmacy

@Reducer
struct CommunicationModuleDomain {
    @ObservableState
    struct State: Equatable {
        @Shared(.selectedProfileId) var profileId
        init() {
            path = StackState([])
            list = MessageThreadListDomain.Dummies.state
        }

        var list: MessageThreadListDomain.State

        var path = StackState<Path.State>()
        @Presents var destination: Destination.State?
        /// Whether the EU access code was revoked, which switches the revoke sheet to its
        /// confirmation state.
        var isEuAccessCodeDeleted = false
        /// When the messages were last synced from remote, shared between the list and any open
        /// thread so navigating between them doesn't re-trigger the debounced automatic refresh.
        var lastRefreshedAt: Date?
    }

    @CasePathable
    enum Action: Equatable {
        case list(MessageThreadListDomain.Action)
        case path(StackActionOf<Path>)
        case destination(PresentationAction<Destination.Action>)
        case euRevokePermission
        /// Starts observing the active profile, which is what the connection badge and the empty
        /// state's button reflect.
        case registerActiveUserProfileListener
        case unregisterActiveUserProfileListener
        case response(Response)

        @CasePathable
        enum Response: Equatable {
            case euAccessCodeDeletedReceived(Result<Bool, EuRedeemServiceError>)
            case activeUserProfileReceived(Result<UserProfile, UserProfileServiceError>)
            case refreshReceived(origin: RefreshOrigin)
            case refreshSkipped(origin: RefreshOrigin)
            case showCardWallReceived(CardWallIntroductionDomain.State)
        }
    }

    /// Where a remote refresh was triggered from, so the response can be routed back to the right
    /// place (the list reload vs. a specific open thread), and whether it was explicitly requested
    /// by the user (pull-to-refresh) or fired automatically (debounced, on appear) — automatic
    /// refreshes stay silent on failure since the user never asked for them.
    @CasePathable
    enum RefreshOrigin: Equatable {
        case list(trigger: RefreshTrigger)
        case detail(id: StackElementID, orderId: String, trigger: RefreshTrigger)
    }

    enum RefreshTrigger: Equatable {
        case manual
        case automatic
    }

    @Reducer
    enum Path {
        case threadDetail(MessageThreadDomain)
        case internalMessageDetail(InternalMessageThreadDomain)
        case prescriptionDetail(PrescriptionDetailDomain)
        case chargeItemDetail(ChargeItemDomain)
        case pharmacyDetail(PharmacyDetailDomain)
        case pickupCode(PickupCodeDomain)
        case euAccessCode(CodeDomain)
    }

    static let refreshDebounceInterval: TimeInterval = 60

    /// Presented modally rather than pushed, matching the old order detail screen.
    @Reducer
    enum Destination {
        case euRevoke
        // sourcery: AnalyticsScreen = cardWall
        case cardWall(CardWallIntroductionDomain)
    }

    enum CancelID: Int {
        case activeUserProfile
        case refresh
    }

    @Dependency(\.dateProvider) var date: () -> Date
    @Dependency(\.communicationsRepository) var communicationsRepository: CommunicationsRepository
    @Dependency(\.userDataStore) var userDataStore: UserDataStore
    @Dependency(\.euRedeemService) var euRedeemService: EuRedeemService
    @Dependency(\.userProfileService) var userProfileService: UserProfileService
    @Dependency(\.prescriptionRepository) var prescriptionRepository: PrescriptionRepository
    @Dependency(\.serviceLocator) var serviceLocator: ServiceLocator
    @Dependency(\.userSession) var userSession: UserSession
    @Dependency(\.schedulers) var schedulers: Schedulers

    var body: some Reducer<State, Action> {
        Scope(state: \.list, action: \.list) {
            MessageThreadListDomain()
        }
        Reduce(core)
            .forEach(\.path, action: \.path)
            .ifLet(\.$destination, action: \.destination)
    }
}

extension CommunicationModuleDomain {
    /// Loads from remote if the user is logged in. Auth failure is routed differently depending on
    /// `origin`: the list (which has its own remote sync affordance) sends the user through the
    /// card wall on a manual pull, while a single thread has no card wall of its own and shows a
    /// simple alert instead; either way, an automatic (debounced) refresh fails silently.
    ///
    /// Mirrors what the prescription list does on its own refresh — messages are a by-product of
    /// the task sync, so the same remote load fills them.
    func refresh(profileId: UUID, origin: RefreshOrigin) -> Effect<Action> {
        .publisher(
            prescriptionRepository
                .forcedLoadRemote(
                    for: Locale.current.language.languageCode?.identifier ?? "de",
                    for: profileId
                )
                .catchUnauthorizedToShowCardwall()
                .map { [serviceLocator, userSession] status -> Action in
                    switch status {
                    case .prescriptions:
                        return .response(.refreshReceived(origin: origin))
                    case .notAuthenticated,
                         .authenticationRequired:
                        switch origin {
                        case .list(trigger: .manual):
                            return .response(.showCardWallReceived(CardWallIntroductionDomain.State(
                                isNFCReady: serviceLocator.deviceCapabilities.isNFCReady,
                                profileId: userSession.profileId
                            )))
                        case let .detail(id, _, .manual):
                            return .path(.element(id: id, action: .threadDetail(.showLoginRequiredAlert)))
                        case .list(trigger: .automatic),
                             .detail(_, _, trigger: .automatic):
                            return .response(.refreshSkipped(origin: origin))
                        }
                    }
                }
                .catch { _ in Just(Action.response(.refreshSkipped(origin: origin))) }
                .receive(on: schedulers.main)
                .eraseToAnyPublisher
        )
        .cancellable(id: CancelID.refresh, cancelInFlight: true)
    }

    /// Looks up the given thread's freshly-synced `CommunicationMessage` from the same repository
    /// the list uses, and hands it to that specific (still open) thread on the navigation stack.
    func refreshThreadDetail(id: StackElementID, orderId: String, profileId: UUID) -> Effect<Action> {
        .run { send in
            for try await orders in communicationsRepository.loadAllOrders() {
                if let order = orders[id: orderId] {
                    await send(.path(.element(id: id, action: .threadDetail(.refreshed(.order(order))))))
                    return
                }
            }
            for try await euOrders in communicationsRepository.loadEuOrders(profileId: profileId) {
                if let euOrder = euOrders[id: orderId] {
                    await send(.path(.element(id: id, action: .threadDetail(.refreshed(.euOrder(euOrder))))))
                    return
                }
            }
        }
    }

    /// Whether enough time has passed since the last remote refresh (manual or automatic) to allow
    /// another automatic one, so opening the list and then a thread right after doesn't hit the
    /// server twice in a row.
    func shouldAutoRefresh(_ state: State) -> Bool {
        guard let lastRefreshedAt = state.lastRefreshedAt else { return true }
        return date().timeIntervalSince(lastRefreshedAt) >= Self.refreshDebounceInterval
    }
}

extension CommunicationModuleDomain {
    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func core(into state: inout State, action: Action) -> Effect<Action> {
        switch action {
        case let .list(action):
            switch action {
            case let .delegate(.threadSelected(thread)):
                state.path.append(.threadDetail(.init(message: thread)))
                return .none
            case let .delegate(.internalMessageSelected(communication)):
                state.path.append(.internalMessageDetail(.init(communication: communication)))
                return .none
            case .task:
                // The list is the screen's entry point, so its own load is what starts the
                // profile observation the connection badge needs.
                var effects: [Effect<Action>] = [.send(.registerActiveUserProfileListener)]
                if shouldAutoRefresh(state) {
                    effects.append(refresh(profileId: state.profileId, origin: .list(trigger: .automatic)))
                }
                return .merge(effects)
            case .delegate(.refreshRequested):
                return refresh(profileId: state.profileId, origin: .list(trigger: .manual))
            case let .delegate(.internalMessagesArchived(ids, isArchived)):
                return .run { [userDataStore] _ in
                    for id in ids {
                        userDataStore.setInternalCommunication(messageId: id, isArchived: isArchived)
                    }
                }
            default:
                return .none
            }
        case .registerActiveUserProfileListener:
            return .publisher(
                userProfileService.activeUserProfilePublisher()
                    .removeDuplicates()
                    .catchToPublisher()
                    .map { Action.response(.activeUserProfileReceived($0)) }
                    .receive(on: schedulers.main)
                    .eraseToAnyPublisher
            )
            .cancellable(id: CancelID.activeUserProfile, cancelInFlight: true)
        case .unregisterActiveUserProfileListener:
            return .cancel(id: CancelID.activeUserProfile)
        case let .response(.activeUserProfileReceived(.success(profile))):
            state.list.connectionStatus = profile.connectionStatus
            return .none
        case .response(.activeUserProfileReceived(.failure)):
            state.list.connectionStatus = .never
            return .none
        case let .response(.refreshReceived(origin)):
            state.lastRefreshedAt = date()
            switch origin {
            case .list:
                // The messages come from the local store, which the remote load has just filled.
                return .send(.list(.task))
            case let .detail(id, orderId, _):
                return .merge(
                    .send(.list(.task)),
                    refreshThreadDetail(id: id, orderId: orderId, profileId: state.profileId)
                )
            }
        case .response(.refreshSkipped):
            // Throttles further automatic attempts even though this one didn't succeed.
            state.lastRefreshedAt = date()
            return .none
        case let .response(.showCardWallReceived(cardWallState)):
            state.destination = .cardWall(cardWallState)
            return .none
        case .destination(.presented(.cardWall(.delegate(.close)))):
            state.destination = nil
            return .send(.list(.task))
        case let .path(.element(id: elementID, action: .threadDetail(.delegate(action)))):
            switch action {
            case let .taskSelected(prescription):
                state.path.append(.prescriptionDetail(.init(
                    prescription: Prescription(erxTask: prescription, date: Date()),
                    isArchived: false
                )))
                return .none
            case let .chargeItemSelected(chargeItem):
                state.path.append(.chargeItemDetail(.init(profileId: state.profileId, chargeItem: chargeItem)))
                return .none
            case let .pharmacySelected(pharmacy):
                state.path.append(.pharmacyDetail(.init(
                    prescriptions: Shared(value: []),
                    selectedPrescriptions: Shared(value: []),
                    inRedeemProcess: false,
                    inOrdersMessage: false,
                    pharmacyViewModel: PharmacyLocationViewModel(
                        pharmacy: pharmacy,
                        referenceLocation: nil,
                        referenceDate: nil,
                        timeOnlyFormatter: nil
                    ),
                    hasRedeemableTasks: false
                )))
                return .none
            case let .pickupCodeSelected(pharmacyName, hrCode, dmcCode):
                state.path.append(.pickupCode(.init(
                    pharmacyName: pharmacyName,
                    pickupCodeHR: hrCode,
                    pickupCodeDMC: dmcCode
                )))
                return .none
            case let .euAccessCodeSelected(euAccessCode, countryCode):
                state.path.append(.euAccessCode(.init(
                    euAccessCode: euAccessCode,
                    countryCode: countryCode,
                    isLoading: false
                )))
                return .none
            case .euRevokeRequested:
                state.isEuAccessCodeDeleted = false
                state.destination = .euRevoke
                return .none
            case .refreshRequested:
                guard case let .threadDetail(detailState) = state.path[id: elementID] else { return .none }
                return refresh(
                    profileId: state.profileId,
                    origin: .detail(id: elementID, orderId: detailState.communication.id, trigger: .manual)
                )
            }
        case let .path(.element(id: elementID, action: .threadDetail(.task))):
            guard case let .threadDetail(detailState) = state.path[id: elementID],
                  shouldAutoRefresh(state) else { return .none }
            return refresh(
                profileId: state.profileId,
                origin: .detail(id: elementID, orderId: detailState.communication.id, trigger: .automatic)
            )
        case .path(.element(id: _, action: .internalMessageDetail(.delegate(let action)))):
            switch action {
            case let .messagesRead(ids):
                // `InternalMessageThreadDomain` cannot reach `userDataStore`, so the write happens here.
                return .run { [userDataStore] _ in
                    for messageId in ids {
                        userDataStore.markInternalCommunicationAsRead(messageId: messageId)
                    }
                }
            }
        case .euRevokePermission:
            return .run { [profileId = state.profileId] send in
                do {
                    try await euRedeemService.deleteEuAccessCode(profileId: profileId)
                    await send(.response(.euAccessCodeDeletedReceived(.success(true))))
                } catch let error as EuRedeemServiceError {
                    await send(.response(.euAccessCodeDeletedReceived(.failure(error))))
                }
            }
        case let .response(.euAccessCodeDeletedReceived(result)):
            switch result {
            case .success:
                state.isEuAccessCodeDeleted = true
            case .failure:
                state.destination = nil
            }
            return .none
        case .path, .destination:
            return .none
        }
    }
}

extension CommunicationModuleDomain.Path.State: Equatable {}
extension CommunicationModuleDomain.Path.Action: Equatable {}
extension CommunicationModuleDomain.Destination.State: Equatable {}
extension CommunicationModuleDomain.Destination.Action: Equatable {}
