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
import eRpKit
import eRpLocalStorage
import eRpStyleKit
import ErxTaskRepository
import FeatureHelpers
import Foundation
import IdentifiedCollections
import Profiles

// swiftlint:disable type_body_length

/// The domain of the messages list screen, which shows all messages related to orders and internal communications.
@Reducer
public struct MessageThreadListDomain {
    /// The type of the store of the messages list domain.
    public init() {}

    /// The possible destinations of the messages list screen, which is an alert shown when loading fails.
    @Reducer
    public enum Destination {
        /// An alert screen, which shows an error message when loading fails.
        @ReducerCaseEphemeral
        // sourcery: AnalyticsScreen = alert
        case alert(ErpAlertState<Alert>)
    }

    /// The actions that can be triggered from an alert on the messages list screen.
    public enum Alert: Equatable {}

    /// The state of the messages list screen, which contains the list of messages and the loading state.
    @ObservableState
    public struct State: Equatable {
        /// The list of messages related to orders and internal communications, which is shared across the app and can
        /// be updated by other domains.
        public init() {
            _communicationMessage = Shared<IdentifiedArrayOf<CommunicationMessage>>(value: [])
        }

        init(communicationMessage: Shared<IdentifiedArrayOf<CommunicationMessage>>) {
            _communicationMessage = communicationMessage
        }

        var isLoading = false
        var hideCompleted = false
        var profileName: String?
        /// The loaded profile, kept for the avatar shown in the empty state.
        var profile: Profile?
        /// Drives the badge on that avatar and the empty state's button.
        public var connectionStatus: ProfileConnectionStatus = .never
        var searchText = ""
        var isSelecting = false
        var selectedMessageIds: Set<String> = []
        @Shared var communicationMessage: IdentifiedArrayOf<CommunicationMessage>
        /// The destination of the messages list screen, which can be either the order detail screen or an alert.
        @Presents public var destination: Destination.State?
        @Shared(.selectedProfileId) var profileId

        var filteredMessages: IdentifiedArrayOf<CommunicationMessage> {
            var result = communicationMessage
            if hideCompleted {
                result = result.filter { !$0.isArchived }
            }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                result = result.filter { message in
                    message.title.localizedCaseInsensitiveContains(query) ||
                        String(message.latestMessage.characters[...]).localizedCaseInsensitiveContains(query)
                }
            }
            return result
        }

        var archivedMessageIds: Set<String> {
            Set(communicationMessage.filter(\.isArchived).map(\.id))
        }

        var allSelected: Bool {
            !filteredMessages.isEmpty && filteredMessages.allSatisfy { selectedMessageIds.contains($0.id) }
        }

        var hasPendingChanges: Bool {
            selectedMessageIds != archivedMessageIds
        }

        mutating func commitSelection() -> [CommunicationMessage] {
            let selected = selectedMessageIds
            var changed: [CommunicationMessage] = []
            $communicationMessage.withLock { messages in
                for id in messages.ids {
                    guard let message = messages[id: id],
                          message.isArchived != selected.contains(id) else { continue }
                    messages[id: id]?.setArchived(selected.contains(id))
                    if let updated = messages[id: id] {
                        changed.append(updated)
                    }
                }
            }
            return changed
        }

        var isSearching: Bool {
            !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        var showsList: Bool {
            !communicationMessage.isEmpty || isLoading
        }

        /// Whether the profile is logged in, which decides between refreshing and logging in.
        var isConnected: Bool {
            connectionStatus == .connected
        }
    }

    /// The actions of the messages list screen, which can be either a task to load the messages, or a response from the
    /// repositories, or a navigation action to the destination.
    public enum Action: Equatable {
        case task
        case loadOrders
        case loadMessages
        case loadEuOrders
        case loadProfile
        case didSelect(String)
        case toggleHideCompleted
        case setSearchText(String)
        case toggleSelectMode
        case toggleSelection(String)
        case toggleSelectAll
        case markSelectedCompleted
        case refresh

        case destination(PresentationAction<Destination.Action>)

        case response(Response)

        /// The response from the repositories, which can be either the orders, the internal communications, or the EU
        /// orders.
        public enum Response: Equatable {
            case ordersReceived(Result<IdentifiedArrayOf<Order>, OrdersRepositoryError>)
            case euOrdersReceived(Result<IdentifiedArrayOf<EuOrder>, OrdersRepositoryError>)
            case internalCommunicationReceived(Result<IdentifiedArrayOf<InternalCommunication>,
                InternalCommunicationError>)
            case profileReceived(Profile?)
        }

        case delegate(Delegate)

        public enum Delegate: Equatable {
            case threadSelected(CommunicationMessage)
            /// An internal message was selected; the hosting domain pushes its dedicated thread screen.
            case internalMessageSelected(InternalCommunication)
            /// The user asked for a sync. Handled by the hosting domain, which either loads from
            /// remote or sends the user through the card wall when they are not logged in.
            case refreshRequested
            /// Internal messages have no database row, so their archived state is kept in
            /// `userDataStore` — which only the hosting domain can reach.
            case internalMessagesArchived(ids: [String], isArchived: Bool)
        }
    }

    @Dependency(\.communicationsRepository) var communicationsRepository
    @Dependency(\.erxTaskRepository) var erxTaskRepository
    @Dependency(\.internalCommunicationClient) var internalCommunicationClient
    @Dependency(\.profilesStore) var profilesStore

    /// The reducer of the messages list screen
    public var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .task:
                state.isLoading = true
                return .merge(
                    .send(.loadOrders),
                    .send(.loadMessages),
                    .send(.loadEuOrders),
                    .send(.loadProfile)
                )
            case let .didSelect(messageId):
                guard let thread = state.communicationMessage[id: messageId] else {
                    return .none
                }
                switch thread {
                case let .internalCommunication(communication):
                    return .send(.delegate(.internalMessageSelected(communication)))
                case .euOrder, .order:
                    return .send(.delegate(.threadSelected(thread)))
                }
            case .refresh:
                return .send(.delegate(.refreshRequested))
            case .toggleHideCompleted:
                state.hideCompleted.toggle()
                return .none
            case let .setSearchText(text):
                state.searchText = text
                return .none
            case .toggleSelectMode:
                state.isSelecting.toggle()
                if state.isSelecting {
                    state.selectedMessageIds = state.archivedMessageIds
                } else {
                    state.selectedMessageIds = []
                }
                return .none
            case let .toggleSelection(messageId):
                guard state.communicationMessage[id: messageId] != nil else {
                    return .none
                }
                if state.selectedMessageIds.contains(messageId) {
                    state.selectedMessageIds.remove(messageId)
                } else {
                    state.selectedMessageIds.insert(messageId)
                }
                return .none
            case .toggleSelectAll:
                let visibleIds = Set(state.filteredMessages.map(\.id))
                if state.allSelected {
                    state.selectedMessageIds.subtract(visibleIds)
                } else {
                    state.selectedMessageIds.formUnion(visibleIds)
                }
                return .none
            case .markSelectedCompleted:
                let changed = state.commitSelection()
                state.isSelecting = false
                state.selectedMessageIds = []
                return .merge(changed.map { archive($0) })
            case .loadProfile:
                return .run { [profileId = state.profileId] send in
                    let profile = try await profilesStore.fetchProfile(identifier: profileId).async()
                    await send(.response(.profileReceived(profile)))
                } catch: { _, _ in }
            case .loadOrders:
                return .run { send in
                    for try await orders in communicationsRepository.loadAllOrders() {
                        await send(.response(.ordersReceived(.success(orders))))
                    }
                } catch: { error, send in
                    await send(.response(.ordersReceived(.failure(error.asOrdersError()))))
                }
            case .loadMessages:
                return .run { send in
                    do {
                        let messages = try await internalCommunicationClient.load()
                        await send(.response(.internalCommunicationReceived(.success(messages))))
                    } catch {
                        await send(.response(.internalCommunicationReceived(.failure(error
                                .asInternalCommunicationError()))))
                    }
                }
            case .loadEuOrders:
                return .run { [profileId = state.profileId] send in
                    for try await euOrders in communicationsRepository.loadEuOrders(profileId: profileId) {
                        await send(.response(.euOrdersReceived(.success(euOrders))))
                    }
                }
                catch: { error, send in
                    await send(.response(.euOrdersReceived(.failure(error.asOrdersError()))))
                }
            case let .response(.euOrdersReceived(result)):
                switch result {
                case let .success(orders):
                    for order in orders {
                        _ = state.$communicationMessage.withLock { messages in
                            messages.updateOrAppend(CommunicationMessage.euOrder(order))
                        }
                    }
                    let sortedMessages: [CommunicationMessage] = state.communicationMessage.elements.sorted {
                        $0.lastUpdated > $1.lastUpdated
                    }
                    state.$communicationMessage.withLock { $0 = IdentifiedArray(uniqueElements: sortedMessages) }
                case let .failure(error):
                    state.destination = .alert(.init(for: error))
                    return .none
                }
                state.isLoading = false
                return .none
            case let .response(.ordersReceived(result)):
                switch result {
                case let .success(orders):
                    for order in orders {
                        _ = state.$communicationMessage.withLock { messages in
                            messages.updateOrAppend(CommunicationMessage.order(order))
                        }
                    }
                    let sortedMessages: [CommunicationMessage] = state.communicationMessage.elements.sorted {
                        $0.lastUpdated > $1.lastUpdated
                    }
                    state.$communicationMessage.withLock { $0 = IdentifiedArray(uniqueElements: sortedMessages) }
                case let .failure(error):
                    state.destination = .alert(.init(for: error))
                    return .none
                }
                state.isLoading = false
                return .none
            case let .response(.internalCommunicationReceived(result)):
                switch result {
                case let .success(messages):
                    for message in messages {
                        _ = state.$communicationMessage.withLock { messages in
                            messages.updateOrAppend(CommunicationMessage.internalCommunication(message))
                        }
                    }
                    let sortedMessages: [CommunicationMessage] = state.communicationMessage.elements.sorted {
                        $0.lastUpdated > $1.lastUpdated
                    }
                    state.$communicationMessage.withLock { $0 = IdentifiedArray(uniqueElements: sortedMessages) }
                case let .failure(error):
                    state.destination = .alert(.init(for: error))
                }
                state.isLoading = false
                return .none
            case let .response(.profileReceived(profile)):
                state.profileName = profile?.name
                state.profile = profile
                return .none
            default: return .none
            }
        }
        .ifLet(\.$destination, action: \.destination)
    }

    /// Writes a message's archived flag back to the store it was loaded from.
    private func archive(_ message: CommunicationMessage?) -> Effect<Action> {
        switch message {
        case let .order(order):
            return .run { [communications = order.communications.elements] _ in
                try await erxTaskRepository.saveLocalCommunications(communications, nil)
            } catch: { _, _ in }
        case let .euOrder(euOrder):
            return .run { [communications = euOrder.communications.elements] _ in
                try await erxTaskRepository.saveEuCommunication(communications, nil)
            } catch: { _, _ in }
        case let .internalCommunication(message):
            // Internal messages come from a bundled file, so there is no row to flag — the host
            // keeps their state in `userDataStore` instead.
            return .send(.delegate(.internalMessagesArchived(
                ids: message.messages.map(\.id),
                isArchived: message.isArchived
            )))
        case .none:
            return .none
        }
    }
}

// swiftlint:enable type_body_length

extension MessageThreadListDomain {
    /// The dummies for the messages list domain, which can be used for previews and tests.
    public enum Dummies {
        /// The state of the messages list screen, which contains a list of messages related to orders and internal
        /// communications.
        public static let state: State = {
            var state = State(communicationMessage: Shared(value: IdentifiedArrayOf(uniqueElements: [])))
            state.profileName = "Ada Muster"
            return state
        }()

        /// The store of the messages list domain, which is initialized with the dummy state and the reducer.
        public static let store = StoreOf<MessageThreadListDomain>(
            initialState: state
        ) {
            MessageThreadListDomain()
        }

        /// A helper function to create a store of the messages list domain with a given state, which can be used for
        /// previews and tests.
        public static func storeFor(_ state: State) -> StoreOf<MessageThreadListDomain> {
            Store(
                initialState: state
            ) {
                MessageThreadListDomain()
            }
        }
    }
}

extension MessageThreadListDomain.Destination.State: Equatable {}
extension MessageThreadListDomain.Destination.Action: Equatable {}
