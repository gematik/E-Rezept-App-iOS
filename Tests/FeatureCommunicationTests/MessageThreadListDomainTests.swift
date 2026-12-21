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
import eRpStyleKit
@testable import FeatureCommunication
import Nimble
import XCTest

@MainActor
final class MessageThreadListDomainTests: XCTestCase {
    private typealias TestStore = TestStoreOf<MessageThreadListDomain>

    // MARK: - Fixtures

    private let savedCommunications = LockIsolated<[ErxTask.Communication]>([])

    private func communication(
        identifier: String,
        taskId: String,
        isRead: Bool,
        infoText: String,
        isArchived: Bool = false
    ) -> ErxTask.Communication {
        ErxTask.Communication(
            identifier: identifier,
            profile: .reply,
            taskId: taskId,
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-0\(identifier)T10:00:00+00:00",
            payloadJSON: #"{"version": "1", "supplyOptionsType": "onPremise", "info_text": "\#(infoText)"}"#,
            isRead: isRead,
            isArchived: isArchived
        )
    }

    private func order(
        id: String,
        pharmacyName: String,
        isRead: Bool,
        infoText: String,
        isArchived: Bool = false
    ) -> Order {
        Order(
            orderId: id,
            communications: [communication(
                identifier: id,
                taskId: "task-\(id)",
                isRead: isRead,
                infoText: infoText,
                isArchived: isArchived
            )],
            chargeItems: [],
            pharmacy: PharmacyLocation(
                id: "pharmacy-\(id)",
                status: .active,
                telematikID: "telematikID",
                name: pharmacyName,
                types: []
            )
        )
    }

    /// Two orders: one unread from "Albrecht Apotheke", one read from "Zeta Apotheke".
    private var messages: IdentifiedArrayOf<CommunicationMessage> {
        [
            .order(order(id: "1", pharmacyName: "Albrecht Apotheke", isRead: false, infoText: "Abholbereit")),
            .order(order(id: "2", pharmacyName: "Zeta Apotheke", isRead: true, infoText: "Unterwegs")),
        ]
    }

    private func testStore(
        messages: IdentifiedArrayOf<CommunicationMessage>? = nil
    ) -> TestStore {
        TestStore(
            initialState: MessageThreadListDomain.State(
                communicationMessage: Shared(value: messages ?? self.messages)
            )
        ) {
            MessageThreadListDomain()
        } withDependencies: { dependencies in
            dependencies.erxTaskRepository.saveLocalCommunications = { [savedCommunications] communications, _ in
                savedCommunications.withValue { $0.append(contentsOf: communications) }
            }
        }
    }

    // MARK: - Search

    func testSetSearchTextStoresQuery() async {
        let store = testStore()

        await store.send(.setSearchText("Albrecht")) {
            $0.searchText = "Albrecht"
        }
    }

    func testSearchFiltersByPharmacyName() {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: messages))
        state.searchText = "Albrecht"

        expect(state.filteredMessages.count) == 1
        expect(state.filteredMessages.first?.title) == "Albrecht Apotheke"
    }

    func testSearchIsCaseInsensitive() {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: messages))
        state.searchText = "aLbReChT"

        expect(state.filteredMessages.count) == 1
    }

    func testSearchMatchesLatestMessage() {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: messages))
        state.searchText = "Unterwegs"

        expect(state.filteredMessages.count) == 1
        expect(state.filteredMessages.first?.title) == "Zeta Apotheke"
    }

    func testWhitespaceOnlyQueryDoesNotFilter() {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: messages))
        state.searchText = "   "

        expect(state.filteredMessages.count) == 2
    }

    func testSearchWithoutMatchesYieldsEmptyList() {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: messages))
        state.searchText = "Nichts"

        expect(state.filteredMessages).to(beEmpty())
    }

    // MARK: - Hide completed

    func testToggleHideCompletedHidesArchivedMessages() async {
        let store = testStore(messages: [
            .order(order(id: "1", pharmacyName: "Albrecht Apotheke", isRead: false, infoText: "Abholbereit")),
            .order(order(
                id: "2",
                pharmacyName: "Zeta Apotheke",
                isRead: true,
                infoText: "Unterwegs",
                isArchived: true
            )),
        ])

        await store.send(.toggleHideCompleted) {
            $0.hideCompleted = true
        }
        expect(store.state.filteredMessages.count) == 1
        expect(store.state.filteredMessages.first?.title) == "Albrecht Apotheke"

        await store.send(.toggleHideCompleted) {
            $0.hideCompleted = false
        }
        expect(store.state.filteredMessages.count) == 2
    }

    // MARK: - Select mode

    func testEnteringSelectModeSeedsSelectionFromArchivedMessages() async {
        let store = testStore(messages: [
            .order(order(id: "1", pharmacyName: "Albrecht Apotheke", isRead: false, infoText: "Abholbereit")),
            .order(order(
                id: "2",
                pharmacyName: "Zeta Apotheke",
                isRead: true,
                infoText: "Unterwegs",
                isArchived: true
            )),
        ])

        await store.send(.toggleSelectMode) {
            $0.isSelecting = true
            $0.selectedMessageIds = ["2"]
        }
        expect(store.state.hasPendingChanges) == false
    }

    func testToggleSelectionOnlyStagesTheChange() async {
        let store = testStore()

        await store.send(.toggleSelection("1")) {
            $0.selectedMessageIds = ["1"]
        }
        expect(store.state.hasPendingChanges) == true
        expect(store.state.communicationMessage[id: "1"]?.isArchived) == false

        await store.send(.toggleSelection("1")) {
            $0.selectedMessageIds = []
        }
        expect(store.state.hasPendingChanges) == false
        expect(self.savedCommunications.value).to(beEmpty())
    }

    func testCancellingSelectModeDiscardsTheStagedSelection() async {
        let store = testStore()

        await store.send(.toggleSelectMode) {
            $0.isSelecting = true
        }
        await store.send(.toggleSelection("1")) {
            $0.selectedMessageIds = ["1"]
        }
        await store.send(.toggleSelectMode) {
            $0.isSelecting = false
            $0.selectedMessageIds = []
        }
        expect(store.state.communicationMessage[id: "1"]?.isArchived) == false
        expect(self.savedCommunications.value).to(beEmpty())
    }

    func testMarkSelectedCompletedArchivesTheSelection() async {
        let store = testStore()

        await store.send(.toggleSelectMode) {
            $0.isSelecting = true
        }
        await store.send(.toggleSelection("1")) {
            $0.selectedMessageIds = ["1"]
        }
        await store.send(.markSelectedCompleted) {
            $0.isSelecting = false
            $0.selectedMessageIds = []
            $0.$communicationMessage.withLock { $0[id: "1"]?.setArchived(true) }
        }

        await store.finish()
        expect(self.savedCommunications.value.map(\.isArchived)) == [true]
    }

    func testMarkSelectedCompletedReopensADeselectedMessage() async {
        let store = testStore(messages: [
            .order(order(
                id: "1",
                pharmacyName: "Albrecht Apotheke",
                isRead: false,
                infoText: "Abholbereit",
                isArchived: true
            )),
        ])

        await store.send(.toggleSelectMode) {
            $0.isSelecting = true
            $0.selectedMessageIds = ["1"]
        }
        await store.send(.toggleSelection("1")) {
            $0.selectedMessageIds = []
        }
        await store.send(.markSelectedCompleted) {
            $0.isSelecting = false
            $0.$communicationMessage.withLock { $0[id: "1"]?.setArchived(false) }
        }

        await store.finish()
        expect(self.savedCommunications.value.map(\.isArchived)) == [false]
    }

    func testMarkSelectedCompletedWithoutChangesWritesNothing() async {
        let store = testStore()

        await store.send(.toggleSelectMode) {
            $0.isSelecting = true
        }
        expect(store.state.hasPendingChanges) == false

        await store.send(.markSelectedCompleted) {
            $0.isSelecting = false
        }
        expect(self.savedCommunications.value).to(beEmpty())
    }

    func testArchivingAnInternalMessageDelegates() async {
        let message = CommunicationMessage.internalCommunication(InternalCommunication(
            messages: [
                InternalCommunication.Message(
                    id: "welcome-1",
                    timestamp: Date(timeIntervalSince1970: 1_704_067_200),
                    text: "Willkommen",
                    version: "0.0.0",
                    isRead: false
                ),
            ]
        ))
        let store = testStore(messages: [message])

        await store.send(.toggleSelection("welcomeMessage")) {
            $0.selectedMessageIds = ["welcomeMessage"]
        }
        await store.send(.markSelectedCompleted) {
            $0.selectedMessageIds = []
            $0.$communicationMessage.withLock { $0[id: "welcomeMessage"]?.setArchived(true) }
        }
        await store.receive(.delegate(.internalMessagesArchived(ids: ["welcome-1"], isArchived: true)))
        expect(self.savedCommunications.value).to(beEmpty())
    }

    func testToggleSelectAllSelectsThenDeselectsEverything() async {
        let store = testStore()

        await store.send(.toggleSelectAll) {
            $0.selectedMessageIds = ["1", "2"]
        }
        expect(store.state.allSelected) == true

        await store.send(.toggleSelectAll) {
            $0.selectedMessageIds = []
        }
        expect(store.state.allSelected) == false
    }

    func testToggleSelectAllRespectsActiveSearch() async {
        let store = testStore()

        await store.send(.setSearchText("Albrecht")) {
            $0.searchText = "Albrecht"
        }
        await store.send(.toggleSelectAll) {
            $0.selectedMessageIds = ["1"]
        }
    }

    func testHiddenArchivedMessagesSurviveConfirming() async {
        let store = testStore(messages: [
            .order(order(id: "1", pharmacyName: "Albrecht Apotheke", isRead: false, infoText: "Abholbereit")),
            .order(order(
                id: "2",
                pharmacyName: "Zeta Apotheke",
                isRead: true,
                infoText: "Unterwegs",
                isArchived: true
            )),
        ])

        await store.send(.toggleHideCompleted) {
            $0.hideCompleted = true
        }
        await store.send(.toggleSelectMode) {
            $0.isSelecting = true
            $0.selectedMessageIds = ["2"]
        }
        await store.send(.markSelectedCompleted) {
            $0.isSelecting = false
            $0.selectedMessageIds = []
        }
        expect(store.state.communicationMessage[id: "2"]?.isArchived) == true
        expect(self.savedCommunications.value).to(beEmpty())
    }

    func testAllSelectedIsFalseForEmptyList() {
        let state = MessageThreadListDomain.State(communicationMessage: Shared(value: []))

        expect(state.allSelected) == false
    }

    // MARK: - List chrome

    func testShowsListIsFalseOnlyWhenEmptyAndIdle() {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: []))
        expect(state.showsList) == false

        // Still loading: the redacted placeholder list is shown rather than the empty state.
        state.isLoading = true
        expect(state.showsList) == true

        let populated = MessageThreadListDomain.State(communicationMessage: Shared(value: messages))
        expect(populated.showsList) == true
    }

    /// An active search that matches nothing must not collapse into the empty state, otherwise the
    /// search field the query was typed into disappears.
    func testShowsListStaysTrueWhenSearchHasNoMatches() {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: messages))
        state.searchText = "Nichts"

        expect(state.filteredMessages).to(beEmpty())
        expect(state.showsList) == true
    }

    // MARK: - Connection status

    func testConnectionStatusDefaultsToNever() {
        let state = MessageThreadListDomain.State(communicationMessage: Shared(value: []))

        expect(state.connectionStatus) == .never
        expect(state.isConnected) == false
    }

    func testIsConnectedOnlyForConnectedStatus() {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: []))

        state.connectionStatus = .connected
        expect(state.isConnected) == true

        state.connectionStatus = .disconnected
        expect(state.isConnected) == false

        state.connectionStatus = .never
        expect(state.isConnected) == false
    }

    // MARK: - Refresh

    func testRefreshDelegates() async {
        let store = testStore()

        await store.send(.refresh)
        await store.receive(.delegate(.refreshRequested))
    }

    // MARK: - Selection

    func testDidSelectEmitsDelegate() async throws {
        let store = testStore()
        let expected = store.state.communicationMessage[id: "1"]

        await store.send(.didSelect("1"))
        try await store.receive(.delegate(.threadSelected(XCTUnwrap(expected))))
    }

    func testDidSelectWithUnknownIdDoesNothing() async {
        let store = testStore()

        await store.send(.didSelect("does-not-exist"))
    }

    // MARK: - Profile

    func testProfileReceivedStoresNameAndProfile() async {
        let store = testStore()
        let profile = Profile(name: "Ada Muster")

        await store.send(.response(.profileReceived(profile))) {
            $0.profileName = "Ada Muster"
            $0.profile = profile
        }
    }
}
