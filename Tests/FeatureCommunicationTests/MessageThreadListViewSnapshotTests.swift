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

import Combine
import ComposableArchitecture
import eRpKit
@testable import FeatureCommunication
import FeatureHelpers
import IDP
import Nimble
import SnapshotTesting
import SwiftUI
import Synchronization
import TestUtils
import XCTest

@MainActor
final class MessageThreadListViewSnapshotTests: ERPSnapshotTestCase {
    // MARK: - Fixtures

    /// The dispense request the app sends. This is the only place the redeem option lives — the
    /// decoder nils `supplyOptionsType` on every v3 payload.
    private func dispenseRequest(_ option: String, taskId: String, isRead: Bool = true) -> ErxTask.Communication {
        ErxTask.Communication(
            identifier: "\(taskId)-dispReq",
            profile: .dispReq,
            taskId: taskId,
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-01T10:00:00+00:00",
            payloadJSON: #"{"version": "1", "supplyOptionsType": "\#(option)"}"#,
            isRead: isRead
        )
    }

    private func reply(_ statusJSON: String, taskId: String, isRead: Bool) -> ErxTask.Communication {
        ErxTask.Communication(
            identifier: "\(taskId)-reply",
            profile: .reply,
            taskId: taskId,
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-02T10:00:00+00:00",
            payloadJSON: statusJSON,
            isRead: isRead
        )
    }

    private func order(
        id: String,
        pharmacy: String,
        option: String,
        statusJSON: String? = nil,
        isRead: Bool = true
    ) -> CommunicationMessage {
        // `isRead` has to land on whichever communication is the newest, since an order counts as
        // unread when any of its communications is unread.
        var communications: [ErxTask.Communication] = [
            dispenseRequest(option, taskId: id, isRead: statusJSON == nil ? isRead : true),
        ]
        if let statusJSON {
            communications.append(reply(statusJSON, taskId: id, isRead: isRead))
        }
        return .order(Order(
            orderId: id,
            communications: IdentifiedArray(uniqueElements: communications),
            chargeItems: [],
            pharmacy: PharmacyLocation(
                id: "pharmacy-\(id)",
                status: .active,
                telematikID: "telematikID",
                name: pharmacy,
                types: []
            )
        ))
    }

    private let reservationReady =
        #"{"version": 3, "communicationType": "reservationStatus", "readyForCollection": "immediately"}"#
    private let reservationNotAvailable =
        #"{"version": 3, "communicationType": "reservationStatus", "readyForCollection": "notAvailable"}"#
    private let deliveryInTransport =
        #"{"version": 3, "communicationType": "deliveryStatus", "deliveryStatus": "inTransport"}"#
    private let deliveryDelivered =
        #"{"version": 3, "communicationType": "deliveryStatus", "deliveryStatus": "delivered"}"#

    /// One row per status the chip can show, so the design's colour matrix is covered visually.
    private var messages: IdentifiedArrayOf<CommunicationMessage> {
        [
            order(id: "1", pharmacy: "Albrecht Apotheke", option: "shipment", isRead: false),
            order(id: "2", pharmacy: "Adler Apotheke", option: "onPremise", statusJSON: reservationReady),
            order(id: "3", pharmacy: "Bären Apotheke", option: "delivery", statusJSON: deliveryInTransport),
            order(id: "4", pharmacy: "Central Apotheke", option: "onPremise", statusJSON: reservationNotAvailable),
            order(id: "5", pharmacy: "Damm Apotheke", option: "shipment", statusJSON: deliveryDelivered),
            .internalCommunication(InternalCommunication(
                messages: [
                    InternalCommunication.Message(
                        id: "welcome-1",
                        timestamp: Date(timeIntervalSince1970: 1_704_067_200),
                        text: "Willkommen bei der E-Rezept App!",
                        version: "0.0.0",
                        isRead: false
                    ),
                ]
            )),
        ]
    }

    /// `Dummies.state` carries no messages, so the populated snapshots build their own state.
    ///
    /// All of these use `EmptyReducer`: with the real reducer the view's `.task` fires while the
    /// image is captured, setting `isLoading` and redacting the list, so every snapshot came out as
    /// identical placeholder chrome regardless of the state under test.
    private func makeState(
        messages: IdentifiedArrayOf<CommunicationMessage>
    ) -> MessageThreadListDomain.State {
        var state = MessageThreadListDomain.State(communicationMessage: Shared(value: messages))
        state.profile = Profile(name: "Ada Muster", color: .green, image: .pharmacist)
        state.profileName = "Ada Muster"
        state.connectionStatus = .connected
        return state
    }

    private func makeSut(_ state: MessageThreadListDomain.State) -> MessageThreadListView {
        MessageThreadListView(
            store: StoreOf<MessageThreadListDomain>(initialState: state) {
                EmptyReducer()
            }
        )
    }

    // MARK: - Tests

    func testMessagesListViewSnapshot() {
        let sut = makeSut(makeState(messages: messages))

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testMessagesListViewSelectModeSnapshot() {
        var state = makeState(messages: messages)
        state.isSelecting = true
        state.selectedMessageIds = ["1"]

        let sut = makeSut(state)

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testMessagesListViewSearchWithoutResultsSnapshot() {
        var state = makeState(messages: messages)
        state.searchText = "Nichts"

        let sut = makeSut(state)

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
    }

    func testMessagesListViewHideCompletedEmptySnapshot() {
        var state = makeState(messages: [
            order(id: "2", pharmacy: "Adler Apotheke", option: "onPremise", statusJSON: reservationReady),
        ])
        state.selectedMessageIds = ["2"]
        _ = state.commitSelection()
        state.selectedMessageIds = []
        state.hideCompleted = true

        let sut = makeSut(state)

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
    }

    func testMessagesListViewEmptySnapshot() {
        let sut = makeSut(makeState(messages: []))

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testMessagesListViewEmptyLoggedOutSnapshot() {
        var state = makeState(messages: [])
        state.connectionStatus = .never

        let sut = makeSut(state)

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
    }

    func testMessagesListViewEmptyDisconnectedSnapshot() {
        var state = makeState(messages: [])
        state.connectionStatus = .disconnected

        let sut = makeSut(state)

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
    }
}
