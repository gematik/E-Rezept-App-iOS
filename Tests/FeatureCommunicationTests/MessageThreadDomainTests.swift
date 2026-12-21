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
@testable import FeatureCommunication
import Nimble
import XCTest

/// Covers the actions ported from the old `OrderDetailDomain`. Screens that live outside this
/// module are requested through `Delegate`, so most of these assert the delegate rather than a
/// presented destination.
@MainActor
final class MessageThreadDomainTests: XCTestCase {
    private typealias TestStore = TestStoreOf<MessageThreadDomain>

    // MARK: - Fixtures

    /// Held as one instance: `EuAccessCode.identifier` defaults to a fresh `UUID`, so rebuilding it
    /// in the assertion would never compare equal.
    private let euAccessCode = EuAccessCode(accessCode: "code", countryCode: "ES")

    private var pharmacy: PharmacyLocation {
        PharmacyLocation(
            id: "pharmacy",
            status: .active,
            telematikID: "telematikID",
            name: "Albrecht Apotheke",
            types: []
        )
    }

    private func orderMessage(erxTasks: [ErxTask] = []) -> CommunicationMessage {
        .order(Order(
            orderId: "orderId",
            communications: [
                ErxTask.Communication(
                    identifier: "1",
                    profile: .reply,
                    taskId: "taskID",
                    userId: "userID",
                    telematikId: "telematikID",
                    timestamp: "2024-01-02T10:00:00+00:00",
                    payloadJSON: #"{"version": "1", "supplyOptionsType": "onPremise"}"#
                ),
            ],
            chargeItems: [],
            pharmacy: pharmacy,
            erxTasks: erxTasks
        ))
    }

    private func euMessage() -> CommunicationMessage {
        .euOrder(EuOrder(
            orderId: "euOrderId",
            communications: [
                EuCommunication(
                    eventType: .createdAccessCode,
                    orderId: "euOrderId",
                    timestamp: Date(timeIntervalSince1970: 1_704_067_200),
                    euAccessCode: euAccessCode
                ),
            ],
            countryCode: "ES",
            erxTasks: []
        ))
    }

    private func testStore(_ message: CommunicationMessage) -> TestStore {
        TestStore(initialState: MessageThreadDomain.State(message: message)) {
            MessageThreadDomain()
        }
    }

    private let savedCommunications = LockIsolated<[ErxTask.Communication]>([])
    private func sendableTask() -> ErxTask {
        ErxTask(
            identifier: "taskID",
            status: .ready,
            flowType: .pharmacyOnly,
            accessCode: "accessCode"
        )
    }

    private func readRecordingStore(_ message: CommunicationMessage) -> TestStore {
        TestStore(initialState: MessageThreadDomain.State(message: message)) {
            MessageThreadDomain()
        } withDependencies: { dependencies in
            dependencies.erxTaskRepository.saveLocalCommunications = { [savedCommunications] communications, _ in
                savedCommunications.withValue { $0.append(contentsOf: communications) }
            }
            dependencies.erxTaskRepository.saveChargeItems = { _, _ in }
        }
    }

    // MARK: - Task

    func testTaskMarksTheThreadAsRead() async {
        let store = readRecordingStore(orderMessage())

        await store.send(.task)
        await store.receive(.didDisplayTimelineEntries)

        await store.finish()
        expect(self.savedCommunications.value.map(\.identifier)) == ["1"]
        expect(self.savedCommunications.value.map(\.isRead)) == [true]
    }

    func testTaskWritesNothingWhenEverythingIsRead() async {
        let store = readRecordingStore(.order(Order(
            orderId: "orderId",
            communications: [
                ErxTask.Communication(
                    identifier: "1",
                    profile: .reply,
                    taskId: "taskID",
                    userId: "userID",
                    telematikId: "telematikID",
                    timestamp: "2024-01-02T10:00:00+00:00",
                    payloadJSON: #"{"version": "1", "supplyOptionsType": "onPremise"}"#,
                    isRead: true
                ),
            ],
            chargeItems: [],
            pharmacy: pharmacy
        )))

        await store.send(.task)
        await store.receive(.didDisplayTimelineEntries)

        await store.finish()
        expect(self.savedCommunications.value).to(beEmpty())
    }

    // MARK: - Delegated screens

    func testShowPickupCodeDelegatesWithPharmacyName() async {
        let store = testStore(orderMessage())

        await store.send(.timelineAction(.showPickupCode(dmcCode: "dmc", hrCode: "hr")))
        await store.receive(.delegate(.pickupCodeSelected(
            pharmacyName: "Albrecht Apotheke",
            hrCode: "hr",
            dmcCode: "dmc"
        )))
    }

    func testShowEuAccessCodeDelegatesWithCountryCode() async {
        let store = testStore(euMessage())

        await store.send(.timelineAction(.showEuAccessCode))
        await store.receive(.delegate(.euAccessCodeSelected(
            euAccessCode: euAccessCode,
            countryCode: "ES"
        )))
    }

    /// A domestic order has no EU access code, so nothing is requested.
    func testShowEuAccessCodeDoesNothingWithoutAccessCode() async {
        let store = testStore(orderMessage())

        await store.send(.timelineAction(.showEuAccessCode))
    }

    func testShowRevokeSheetDelegates() async {
        let store = testStore(euMessage())

        await store.send(.timelineAction(.showRevokeSheet))
        await store.receive(.delegate(.euRevokeRequested))
    }

    func testShowChargeItemDelegates() async {
        let chargeItem = ErxChargeItem(identifier: "chargeItem", fhirData: Data())
        let store = testStore(orderMessage())

        await store.send(.timelineAction(.showChargeItem(chargeItem: chargeItem)))
        await store.receive(.delegate(.chargeItemSelected(chargeItem)))
    }

    func testOpenPrescriptionWithUnknownTaskDoesNothing() async {
        let store = testStore(orderMessage())

        await store.send(.timelineAction(.openPrescription(taskId: "does-not-exist")))
    }

    // MARK: - Navigation

    func testShowAlertPresentsDestination() async {
        let store = testStore(orderMessage())
        let alert = MessageThreadDomain.openMailAlertState

        await store.send(.response(.showAlert(alert))) {
            $0.destination = .alert(alert)
        }
        await store.send(.resetNavigation) {
            $0.destination = nil
        }
    }

    func testShowOpenUrlSheetStoresUrl() async throws {
        let store = testStore(orderMessage())
        let url = try XCTUnwrap(URL(string: "https://gematik.de"))

        await store.send(.showOpenUrlSheet(url: url)) {
            $0.openUrlSheetUrl = url
        }
        await store.send(.showOpenUrlSheet(url: nil)) {
            $0.openUrlSheetUrl = nil
        }
    }

    // MARK: - Sending a message

    func testShowsMessageInputOnlyForOrders() {
        let orderState = MessageThreadDomain.State(message: orderMessage())
        let euState = MessageThreadDomain.State(message: euMessage())

        expect(orderState.showsMessageInput) == true
        expect(euState.showsMessageInput) == false
    }

    func testCanSendMessageRequiresPharmacyAndTask() {
        let stateWithoutTask = MessageThreadDomain.State(message: orderMessage(erxTasks: []))
        expect(stateWithoutTask.canSendMessage) == false

        let stateWithTask = MessageThreadDomain.State(message: orderMessage(erxTasks: [sendableTask()]))
        expect(stateWithTask.canSendMessage) == true

        let euState = MessageThreadDomain.State(message: euMessage())
        expect(euState.canSendMessage) == false
    }

    /// `CommunicationMessage.timelineEntries` is sorted newest-first (used for order list
    /// previews), but the thread renders chat-style with the newest message at the bottom, so
    /// `State.init` must reverse it into oldest-first display order.
    func testStateInitOrdersMessagesOldestFirstForChatStyleDisplay() {
        let older = ErxTask.Communication(
            identifier: "older",
            profile: .reply,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-01T10:00:00+00:00",
            payloadJSON: #"{"version": "1", "info_text": "First"}"#
        )
        let newer = ErxTask.Communication(
            identifier: "newer",
            profile: .reply,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-02T10:00:00+00:00",
            payloadJSON: #"{"version": "1", "info_text": "Second"}"#
        )
        let message = CommunicationMessage.order(Order(
            orderId: "orderId",
            communications: [newer, older],
            chargeItems: [],
            pharmacy: pharmacy,
            erxTasks: []
        ))

        let state = MessageThreadDomain.State(message: message)

        expect(state.messages.map(\.content)) == ["First", "Second"]
    }

    /// Regression test for a real user report: a real dispense request (`.dispReq`, v1 payload),
    /// an outgoing chat message (`.dispReq`, v3 `communicationType: .text`), and a pharmacy reply
    /// (`.reply`, v1 payload) sent a minute apart each must render in chronological order. This
    /// used to break because `TimelineEntry.lastUpdated` mixed a local-timezone-formatted string
    /// (used by `.dispReq`/`.sentMessage`) with the untouched raw UTC FHIR string (used by
    /// `.reply2`), which sort inconsistently whenever the device isn't itself in UTC.
    func testStateInitOrdersMixedEntryKindsChronologicallyAcrossTimezones() {
        let dispReq = ErxTask.Communication(
            identifier: "dispReq",
            profile: .dispReq,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-01T12:13:00+00:00",
            payloadJSON: #"{"version": "1", "supplyOptionsType": "onPremise"}"#
        )
        let sentMessage = ErxTask.Communication(
            identifier: "sentMessage",
            profile: .dispReq,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-01T12:14:00+00:00",
            payloadJSON: #"""
            {"version": 3, "communicationType": "text", "transactionID": "tx-1", "text": "My message"}
            """#
        )
        let pharmacyReply = ErxTask.Communication(
            identifier: "pharmacyReply",
            profile: .reply,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-01T12:15:00+00:00",
            payloadJSON: #"{"version": "1", "info_text": "Message from pharmacy"}"#
        )
        let message = CommunicationMessage.order(Order(
            orderId: "orderId",
            // Shuffled on purpose: only `lastUpdated`-based sorting should determine display order.
            communications: [pharmacyReply, dispReq, sentMessage],
            chargeItems: [],
            pharmacy: pharmacy,
            erxTasks: []
        ))

        let state = MessageThreadDomain.State(message: message)

        expect(state.messages.map(\.id)) == ["dispReq", "sentMessage", "pharmacyReply-text"]
    }

    func testSendButtonTappedAppendsOptimisticMessageAndSendsCommunication() async {
        var state = MessageThreadDomain.State(message: orderMessage(erxTasks: [sendableTask()]))
        state.inputText = "Hello there"

        let sentText = LockIsolated<String?>(nil)
        let store = TestStore(initialState: state) {
            MessageThreadDomain()
        } withDependencies: {
            $0.uuid = .incrementing
            $0.dateProvider = { Date(timeIntervalSince1970: 0) }
            $0.communicationsRepository.sendCommunication = { _, text in
                sentText.setValue(text)
            }
        }

        await store.send(.sendButtonTapped) {
            $0.inputText = ""
            $0.isSending = true
            $0.messages.append(.init(
                id: "00000000-0000-0000-0000-000000000000",
                outgoingText: "Hello there",
                timestamp: Date(timeIntervalSince1970: 0)
            ))
        }
        await store.receive(.response(.communicationSent)) {
            $0.isSending = false
        }

        expect(sentText.value) == "Hello there"
    }

    /// When sending fails, the optimistically appended message is rolled back and an error alert is shown.
    func testSendButtonTappedRollsBackOptimisticMessageAndShowsAlertOnFailure() async {
        var state = MessageThreadDomain.State(message: orderMessage(erxTasks: [sendableTask()]))
        state.inputText = "Hello there"

        struct SendError: Error {}

        let store = TestStore(initialState: state) {
            MessageThreadDomain()
        } withDependencies: {
            $0.uuid = .incrementing
            $0.dateProvider = { Date(timeIntervalSince1970: 0) }
            $0.communicationsRepository.sendCommunication = { _, _ in
                throw SendError()
            }
        }

        await store.send(.sendButtonTapped) {
            $0.inputText = ""
            $0.isSending = true
            $0.messages.append(.init(
                id: "00000000-0000-0000-0000-000000000000",
                outgoingText: "Hello there",
                timestamp: Date(timeIntervalSince1970: 0)
            ))
        }
        await store.receive(.response(.communicationSendFailed(
            messageId: "00000000-0000-0000-0000-000000000000"
        ))) {
            $0.isSending = false
            $0.messages.removeAll { $0.id == "00000000-0000-0000-0000-000000000000" }
            $0.destination = .alert(MessageThreadDomain.sendMessageFailedAlertState)
        }
    }

    /// EU orders have no pharmacy/task context to send a free-text message to, so the send button is a no-op.
    func testSendButtonTappedDoesNothingForEuOrders() async {
        let store = testStore(euMessage())

        await store.send(.sendButtonTapped)
    }

    /// The input is disabled until a pharmacy and task are loaded, so tapping send is a no-op until then.
    func testSendButtonTappedDoesNothingWithoutLoadedTask() async {
        var state = MessageThreadDomain.State(message: orderMessage(erxTasks: []))
        state.inputText = "Hello there"

        let store = TestStore(initialState: state) {
            MessageThreadDomain()
        }

        await store.send(.sendButtonTapped)
    }

    func testSendButtonTappedDoesNothingWithEmptyInput() async {
        var state = MessageThreadDomain.State(message: orderMessage(erxTasks: [sendableTask()]))
        state.inputText = "   "

        let store = TestStore(initialState: state) {
            MessageThreadDomain()
        }

        await store.send(.sendButtonTapped)
    }

    // MARK: - Refresh

    /// A single thread has no remote endpoint of its own, so pull-to-refresh is delegated to the
    /// hosting domain, which performs the actual sync.
    func testRefreshDelegatesToHostingDomain() async {
        let store = testStore(orderMessage())

        await store.send(.refresh)
        await store.receive(.delegate(.refreshRequested))
    }

    func testShowLoginRequiredAlertPresentsDestination() async {
        let store = testStore(orderMessage())

        await store.send(.showLoginRequiredAlert) {
            $0.destination = .alert(MessageThreadDomain.loginRequiredAlertState)
        }
    }

    /// Refreshing replaces `communication`/`erxTasks` with the re-synced snapshot, but a message the
    /// user just sent (optimistically appended, not yet echoed back by the server) must not
    /// disappear while its confirmation is still in flight.
    func testRefreshedReplacesDataButKeepsPendingOptimisticMessage() async {
        var state = MessageThreadDomain.State(message: orderMessage(erxTasks: []))
        let optimisticMessage = MessageThreadDomain.State.Message(
            id: "optimistic-1",
            outgoingText: "Hello there",
            timestamp: Date(timeIntervalSince1970: 0)
        )
        state.messages.append(optimisticMessage)
        let confirmedMessages = state.messages.filter { $0.id != "optimistic-1" }

        let store = TestStore(initialState: state) {
            MessageThreadDomain()
        }

        let refreshedMessage = orderMessage(erxTasks: [sendableTask()])
        await store.send(.refreshed(refreshedMessage)) {
            $0.communication = refreshedMessage
            $0.erxTasks = IdentifiedArray(uniqueElements: [self.sendableTask()])
            $0.messages = confirmedMessages + [optimisticMessage]
        }
    }
}
