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

import eRpKit
@testable import FeatureCommunication
import Foundation
import XCTest

/// Outgoing free-text messages sent via `sendCommunication` share the `.dispReq` FHIR profile
/// with real dispense/redeem requests (gemSpec_FD_eRp 6.5.2.1), but carry a v3 payload with
/// `communicationType == "text"`. `TimelineEntry.entries(from:)` must tell the two apart instead
/// of always rendering a `DispenseRequestTile`.
final class TimelineEntrySentMessageTests: XCTestCase {
    private func dispReqCommunication(
        identifier: String = "1",
        payloadJSON: String
    ) -> ErxTask.Communication.Unique {
        .init(from: ErxTask.Communication(
            identifier: identifier,
            profile: .dispReq,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-02T10:00:00+00:00",
            payloadJSON: payloadJSON
        ))
    }

    func testV3TextPayloadProducesASentMessageEntry() throws {
        let communication = dispReqCommunication(
            payloadJSON: #"""
            {"version": 3, "communicationType": "text", "transactionID": "tx-1", "text": "Hello pharmacy"}
            """#
        )

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 1)
        guard case let .sentMessage(_, payload) = try XCTUnwrap(entries.first) else {
            return XCTFail("Expected a .sentMessage entry")
        }
        XCTAssertEqual(payload.text.map { String($0.characters[...]) }, "Hello pharmacy")
    }

    func testV1DispReqPayloadStillProducesADispReqEntry() throws {
        let communication = dispReqCommunication(
            payloadJSON: #"{"version": "1", "supplyOptionsType": "onPremise"}"#
        )

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 1)
        guard case .dispReq = try XCTUnwrap(entries.first) else {
            return XCTFail("Expected a .dispReq entry")
        }
    }

    func testV3NonTextDispReqPayloadStillProducesADispReqEntry() throws {
        let communication = dispReqCommunication(
            payloadJSON: #"{"version": 3, "transactionID": "tx-1"}"#
        )

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 1)
        guard case .dispReq = try XCTUnwrap(entries.first) else {
            return XCTFail("Expected a .dispReq entry")
        }
    }

    func testSentMessageEntryIsRenderedAsAChatBubbleNotANotificationCard() throws {
        let communication = dispReqCommunication(
            payloadJSON: #"""
            {"version": 3, "communicationType": "text", "transactionID": "tx-1", "text": "Hi"}
            """#
        )

        let entry = try XCTUnwrap(TimelineEntry.entries(from: communication, pharmacy: nil, tasks: []).first)

        XCTAssertTrue(entry.isReplyMessage)
        XCTAssertNil(entry.title)
    }

    func testDispReqEntryIsStillRenderedAsANotificationCard() throws {
        let communication = dispReqCommunication(
            payloadJSON: #"{"version": "1", "supplyOptionsType": "onPremise"}"#
        )

        let entry = try XCTUnwrap(TimelineEntry.entries(from: communication, pharmacy: nil, tasks: []).first)

        XCTAssertFalse(entry.isReplyMessage)
        XCTAssertNotNil(entry.title)
    }
}
