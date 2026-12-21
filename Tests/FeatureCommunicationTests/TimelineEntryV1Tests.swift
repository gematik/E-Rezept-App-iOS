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

/// v1 reply payloads carry no `communicationType` discriminator, so a single payload can combine
/// free text, HR/DMC pickup codes, and a shipment URL all at once. `TimelineEntry.entries` expands
/// each populated concern into its own entry instead of picking a single winner.
final class TimelineEntryV1Tests: XCTestCase {
    private func v1Communication(
        identifier: String = "1",
        payloadJSON: String
    ) -> ErxTask.Communication.Unique {
        .init(from: ErxTask.Communication(
            identifier: identifier,
            profile: .reply,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-02T10:00:00+00:00",
            payloadJSON: payloadJSON
        ))
    }

    func testTextOnlyProducesASingleTextEntry() throws {
        let communication = v1Communication(payloadJSON: #"{"version": "1", "info_text": "Hello"}"#)

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 1)
        guard case let .reply2(.text(_, payload)) = try XCTUnwrap(entries.first) else {
            return XCTFail("Expected a .text entry")
        }
        XCTAssertEqual(payload.text.map { String($0.characters[...]) }, "Hello")
    }

    func testPickupCodeHROnlyProducesASinglePickupEntry() throws {
        let communication = v1Communication(payloadJSON: #"{"version": "1", "pickUpCodeHR": "4711"}"#)

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 1)
        guard case let .reply2(.pickupCodeHR(_, payload)) = try XCTUnwrap(entries.first) else {
            return XCTFail("Expected a .pickupCodeHR entry")
        }
        XCTAssertEqual(payload.hrCode, "4711")
        XCTAssertNil(payload.dmcCode)
    }

    func testPickupCodeDMCOnlyProducesASinglePickupEntry() throws {
        let communication = v1Communication(payloadJSON: #"{"version": "1", "pickUpCodeDMC": "dmc-code"}"#)

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 1)
        guard case let .reply2(.pickupCodeDMC(_, payload)) = try XCTUnwrap(entries.first) else {
            return XCTFail("Expected a .pickupCodeDMC entry")
        }
        XCTAssertEqual(payload.dmcCode, "dmc-code")
    }

    /// Both codes populated must yield two distinct tiles (HR and DMC), not one tile picked
    /// arbitrarily, each with its own unique `id` despite sharing one underlying communication.
    func testBothPickupCodesProduceTwoDistinctEntries() {
        let communication = v1Communication(
            payloadJSON: #"{"version": "1", "pickUpCodeHR": "4711", "pickUpCodeDMC": "dmc-code"}"#
        )

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 2)
        XCTAssertTrue(entries.contains {
            if case .reply2(.pickupCodeHR) = $0 {
                return true
            }; return false
        })
        XCTAssertTrue(entries.contains {
            if case .reply2(.pickupCodeDMC) = $0 {
                return true
            }; return false
        })
        XCTAssertEqual(Set(entries.map(\.id)).count, 2)
    }

    func testLinkOnlyProducesASingleLinkEntry() throws {
        let communication = v1Communication(payloadJSON: #"{"version": "1", "url": "https://example.com"}"#)

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 1)
        guard case let .reply2(.link(_, payload)) = try XCTUnwrap(entries.first) else {
            return XCTFail("Expected a .link entry")
        }
        XCTAssertEqual(payload.url, URL(string: "https://example.com"))
    }

    /// Text, a pickup code, and a link all populated at once must expand into one entry per
    /// concern, each carrying the shared `info_text` in its own body/note field.
    func testAllConcernsCombinedProduceOneEntryEachSharingInfoText() {
        let communication = v1Communication(
            payloadJSON: """
            {"version": "1", "info_text": "Please pick up", "pickUpCodeHR": "4711", \
            "url": "https://example.com"}
            """
        )

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 3)

        guard case let .reply2(.text(_, textPayload)) = entries[0] else {
            return XCTFail("Expected first entry to be .text")
        }
        XCTAssertEqual(textPayload.text.map { String($0.characters[...]) }, "Please pick up")

        guard case let .reply2(.pickupCodeHR(_, pickupPayload)) = entries[1] else {
            return XCTFail("Expected second entry to be .pickupCodeHR")
        }
        XCTAssertEqual(pickupPayload.hrCode, "4711")
        XCTAssertEqual(pickupPayload.bodyText.map { String($0.characters[...]) }, "Please pick up")

        guard case let .reply2(.link(_, linkPayload)) = entries[2] else {
            return XCTFail("Expected third entry to be .link")
        }
        XCTAssertEqual(linkPayload.note, "Please pick up")

        XCTAssertEqual(Set(entries.map(\.id)).count, 3)
    }

    func testEmptyInfoTextDoesNotProduceATextEntry() throws {
        let communication = v1Communication(
            payloadJSON: #"{"version": "1", "info_text": "", "pickUpCodeHR": "4711"}"#
        )

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertEqual(entries.count, 1)
        guard case .reply2(.pickupCodeHR) = try XCTUnwrap(entries.first) else {
            return XCTFail("Expected a .pickupCodeHR entry")
        }
    }

    func testEmptyV1PayloadProducesNoEntries() {
        let communication = v1Communication(payloadJSON: #"{"version": "1"}"#)

        let entries = TimelineEntry.entries(from: communication, pharmacy: nil, tasks: [])

        XCTAssertTrue(entries.isEmpty)
    }
}
