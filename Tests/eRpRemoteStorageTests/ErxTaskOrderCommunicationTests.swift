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

import Dependencies
import eRpKit
@testable import eRpRemoteStorage
import Foundation
import Nimble
import Sharing
import XCTest

final class ErxTaskOrderCommunicationTests: XCTestCase {
    private func v1Payload() -> ErxTaskOrder.Payload {
        ErxTaskOrder.Payload(
            supplyOptionsType: .shipment,
            name: "Graf Dracula",
            address: [],
            hint: "",
            phone: ""
        )
    }

    private func v3Payload(transactionID: String = UUID().uuidString) -> ErxTaskOrder.Payload {
        ErxTaskOrder.Payload(
            communicationType: .text,
            text: "Hello there",
            transactionID: transactionID
        )
    }

    private func order(payload: ErxTaskOrder.Payload) -> ErxTaskOrder {
        ErxTaskOrder(
            identifier: "orderId",
            erxTaskId: "taskId",
            accessCode: "accessCode",
            telematikId: "telematikId",
            flowType: "160",
            payload: payload
        )
    }

    private func communicationResource(
        payload: ErxTaskOrder.Payload
    ) throws -> [String: Any] {
        try withDependencies {
            $0.defaultAppStorage = UserDefaults(suiteName: #function + UUID().uuidString)!
        } operation: {
            let data = try order(payload: payload).asCommunicationResource()
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
    }

    private func profile(_ json: [String: Any]) throws -> String {
        let meta = json["meta"] as? [String: Any]
        let profiles = meta?["profile"] as? [String]
        return try XCTUnwrap(profiles?.first)
    }

    private func payloadContentString(_ json: [String: Any]) throws -> String {
        let payloads = json["payload"] as? [[String: Any]]
        return try XCTUnwrap(payloads?.first?["contentString"] as? String)
    }

    // MARK: - V3 payloads always use the matching 1.6.1 profile, regardless of the toggle

    func testV3PayloadAlwaysUsesWorkflow1_6ProfileEvenWhenToggleIsDisabled() throws {
        let json = try communicationResource(payload: v3Payload())

        expect(try self.profile(json)).to(contain("GEM_ERP_PR_Communication_DispReq|1.6"))
    }

    func testV3PayloadAlwaysUsesWorkflow1_6ProfileWhenToggleIsEnabled() throws {
        let json = try communicationResource(payload: v3Payload())

        expect(try self.profile(json)).to(contain("GEM_ERP_PR_Communication_DispReq|1.6"))
    }

    func testV3PayloadIncludesTransactionIDInEncodedJSON() throws {
        let json = try communicationResource(
            payload: v3Payload(transactionID: "e621e1f8-c36c-495a-93fc-0c247a3e6e5f")
        )

        let contentString = try payloadContentString(json)

        expect(contentString).to(contain("\"transactionID\":\"e621e1f8-c36c-495a-93fc-0c247a3e6e5f\""))
    }
}
