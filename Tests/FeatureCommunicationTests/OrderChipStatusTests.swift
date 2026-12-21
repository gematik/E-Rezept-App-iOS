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
import eRpStyleKit
@testable import FeatureCommunication
import IdentifiedCollections
import Nimble
import XCTest

/// Covers the status matrix of the message list design: every state a row's chip can show, per
/// redeem option, plus the text the chip is assembled from.
final class OrderChipStatusTests: XCTestCase {
    // MARK: - Helpers

    private func dispenseRequest(
        option: String,
        identifier: String = "dispReq",
        timestamp: String = "2024-01-01T10:00:00+00:00"
    ) -> ErxTask.Communication {
        ErxTask.Communication(
            identifier: identifier,
            profile: .dispReq,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: timestamp,
            payloadJSON: #"{"version": "1", "supplyOptionsType": "\#(option)"}"#
        )
    }

    /// A v3 reply carrying a reservation status. It deliberately takes no redeem option: the
    /// decoder nils `supplyOptionsType` for every v3 payload.
    private func reservationReply(
        readyForCollection: String,
        identifier: String = "reply",
        timestamp: String = "2024-01-02T10:00:00+00:00"
    ) -> ErxTask.Communication {
        ErxTask.Communication(
            identifier: identifier,
            profile: .reply,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: timestamp,
            payloadJSON: """
            {"version": 3, "communicationType": "reservationStatus", \
            "readyForCollection": "\(readyForCollection)"}
            """
        )
    }

    /// A v3 reply carrying a delivery status.
    private func deliveryReply(
        deliveryStatus: String,
        identifier: String = "reply",
        timestamp: String = "2024-01-02T10:00:00+00:00"
    ) -> ErxTask.Communication {
        ErxTask.Communication(
            identifier: identifier,
            profile: .reply,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: timestamp,
            payloadJSON: """
            {"version": 3, "communicationType": "deliveryStatus", \
            "deliveryStatus": "\(deliveryStatus)"}
            """
        )
    }

    private func order(
        _ communications: [ErxTask.Communication],
        chargeItems: [ErxChargeItem] = []
    ) -> Order {
        Order(
            orderId: "orderId",
            communications: IdentifiedArray(uniqueElements: communications),
            chargeItems: IdentifiedArray(uniqueElements: chargeItems)
        )
    }

    /// A realistic order: the dispense request the app sent — which is where the redeem option
    /// actually comes from — plus the pharmacy's reply.
    private func order(
        option: String,
        reply: ErxTask.Communication,
        chargeItems: [ErxChargeItem] = []
    ) -> Order {
        order([dispenseRequest(option: option), reply], chargeItems: chargeItems)
    }

    // MARK: - No reply yet

    func testOrderWithoutReplyIsOrdered() {
        let sut = order([dispenseRequest(option: "onPremise")])

        expect(sut.chipStatus) == .ordered
        expect(sut.redeemOption) == .onPremise
    }

    func testOrderWithReplyWithoutStatusStaysOrdered() {
        // A plain text reply carries neither readyForCollection nor deliveryStatus.
        let textReply = ErxTask.Communication(
            identifier: "reply",
            profile: .reply,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-02T10:00:00+00:00",
            payloadJSON: #"{"version": 3, "communicationType": "text", "text": "Hallo"}"#
        )
        let sut = order([dispenseRequest(option: "shipment"), textReply])

        expect(sut.chipStatus) == .ordered
    }

    // MARK: - Pickup (Abholung)

    func testReadyForCollectionImmediatelyIsReadyForPickup() {
        let sut = order(option: "onPremise", reply: reservationReply(readyForCollection: "immediately"))

        expect(sut.chipStatus) == .readyForPickup
        expect(sut.chipStatus.label) == "Abholbereit"
    }

    func testReadyForCollectionSameDayIsReadyForPickup() {
        let sut = order(option: "onPremise", reply: reservationReply(readyForCollection: "sameDay"))

        expect(sut.chipStatus) == .readyForPickup
    }

    func testReadyForCollectionNextDayIsReadyForPickupNextDay() {
        for value in ["nextDay", "nextDayAM", "nextDayPM"] {
            let sut = order(option: "onPremise", reply: reservationReply(readyForCollection: value))

            expect(sut.chipStatus).to(equal(.readyForPickupNextDay), description: value)
            expect(sut.chipStatus.label) == "Morgen abholbereit"
        }
    }

    func testReadyForCollectionNotAvailableIsNotAvailable() {
        let sut = order(option: "onPremise", reply: reservationReply(readyForCollection: "notAvailable"))

        expect(sut.chipStatus) == .notAvailable
        expect(sut.chipStatus.label) == "Nicht lieferbar"
    }

    func testReadyForCollectionUnknownFallsBackToOrdered() {
        let sut = order(option: "onPremise", reply: reservationReply(readyForCollection: "unknown"))

        expect(sut.chipStatus) == .ordered
    }

    // MARK: - Courier (Bote) and shipment (Versand)

    func testPreparedWaitingIsPacking() {
        for option in ["delivery", "shipment"] {
            let sut = order(option: option, reply: deliveryReply(deliveryStatus: "preparedWaiting"))

            expect(sut.chipStatus).to(equal(.packing), description: option)
            expect(sut.chipStatus.label) == "Wird verpackt"
        }
    }

    /// The design splits in-transport wording by redeem option: courier reads "Auf dem Weg",
    /// shipment reads "Versendet".
    func testInTransportIsOnTheWayForCourier() {
        let sut = order(option: "delivery", reply: deliveryReply(deliveryStatus: "inTransport"))

        expect(sut.chipStatus) == .inTransport
        expect(sut.chipStatus.label) == "Auf dem Weg"
    }

    func testInTransportIsShippedForShipment() {
        let sut = order(option: "shipment", reply: deliveryReply(deliveryStatus: "inTransport"))

        expect(sut.chipStatus) == .shipped
        expect(sut.chipStatus.label) == "Versendet"
    }

    func testIncidentIsNotAvailable() {
        withDependencies { dependencies in
            dependencies.dateProvider = { Date(timeIntervalSince1970: 1_704_067_200) }
        } operation: {
            let sut = order(option: "delivery", reply: deliveryReply(deliveryStatus: "incident"))

            expect(sut.chipStatus) == .notAvailable
        }
    }

    // MARK: - Terminal states

    func testDeliveredIsDeliveredForCourierAndShipment() {
        for option in ["delivery", "shipment"] {
            let sut = order(option: option, reply: deliveryReply(deliveryStatus: "delivered"))

            expect(sut.chipStatus).to(equal(.delivered), description: option)
            expect(sut.chipStatus.label) == "Geliefert"
            expect(sut.chipStatus.isCompleted) == true
        }
    }

    func testDeliveredIsCollectedForPickup() {
        let sut = order(option: "onPremise", reply: deliveryReply(deliveryStatus: "delivered"))

        expect(sut.chipStatus) == .collected
        expect(sut.chipStatus.label) == "Abgeholt"
        expect(sut.chipStatus.isCompleted) == true
    }

    /// `ReadyForCollection` has no collected case, so an invoice is what marks a pickup order done.
    func testChargeItemMarksPickupOrderAsCollected() {
        let sut = order(
            option: "onPremise",
            reply: reservationReply(readyForCollection: "immediately"),
            chargeItems: [ErxChargeItem(identifier: "chargeItem", fhirData: Data())]
        )

        expect(sut.chipStatus) == .collected
    }

    func testChargeItemMarksShipmentOrderAsDelivered() {
        let sut = order(
            option: "shipment",
            reply: deliveryReply(deliveryStatus: "inTransport"),
            chargeItems: [ErxChargeItem(identifier: "chargeItem", fhirData: Data())]
        )

        expect(sut.chipStatus) == .delivered
    }

    // MARK: - Newest reply wins

    func testNewestReplyDeterminesStatus() {
        let sut = order([
            dispenseRequest(option: "delivery"),
            deliveryReply(
                deliveryStatus: "preparedWaiting",
                identifier: "older",
                timestamp: "2024-01-02T10:00:00+00:00"
            ),
            deliveryReply(
                deliveryStatus: "inTransport",
                identifier: "newer",
                timestamp: "2024-01-03T10:00:00+00:00"
            ),
        ])

        expect(sut.chipStatus) == .inTransport
    }

    // MARK: - Redeem option

    func testRedeemOptionFallsBackToDispenseRequestWhenReplyOmitsIt() {
        let replyWithoutOption = ErxTask.Communication(
            identifier: "reply",
            profile: .reply,
            taskId: "taskID",
            userId: "userID",
            telematikId: "telematikID",
            timestamp: "2024-01-02T10:00:00+00:00",
            payloadJSON: #"{"version": 3, "communicationType": "deliveryStatus", "deliveryStatus": "inTransport"}"#
        )
        let sut = order([dispenseRequest(option: "shipment"), replyWithoutOption])

        expect(sut.redeemOption) == .shipment
        expect(sut.chipStatus) == .shipped
    }

    // MARK: - EU orders

    private func euCommunication(
        _ eventType: EuCommunication.EuCommunicationEvent,
        timestamp: Date = Date(timeIntervalSince1970: 1_704_067_200)
    ) -> EuCommunication {
        EuCommunication(
            eventType: eventType,
            taskId: "taskID",
            orderId: "euOrderId",
            timestamp: timestamp,
            euAccessCode: EuAccessCode(accessCode: "code", countryCode: "ES")
        )
    }

    private func euOrder(
        _ events: [EuCommunication.EuCommunicationEvent],
        taskCount: Int = 1
    ) -> EuOrder {
        EuOrder(
            orderId: "euOrderId",
            communications: IdentifiedArray(
                uniqueElements: events.enumerated().map { index, event in
                    euCommunication(event, timestamp: Date(timeIntervalSince1970: 1_704_067_200 + Double(index) * 60))
                }
            ),
            countryCode: "ES",
            erxTasks: (0 ..< taskCount).map { index in
                ErxTask(identifier: "task-\(index)", status: .ready, flowType: .pharmacyOnly, source: .server)
            }
        )
    }

    func testCreatedAccessCodeIsAccessCodeIssued() {
        let sut = euOrder([.createdAccessCode])

        expect(sut.chipStatus) == .accessCodeIssued
        expect(sut.chipStatus.label) == "Code ausgestellt"
    }

    func testRefreshedAccessCodeIsAccessCodeIssued() {
        let sut = euOrder([.refreshedAccessCode])

        expect(sut.chipStatus) == .accessCodeIssued
    }

    func testRedeemedTaskIsRedeemed() {
        let sut = euOrder([.redeemedTask])

        expect(sut.chipStatus) == .redeemed
        expect(sut.chipStatus.label) == "Eingelöst"
        expect(sut.chipStatus.isCompleted) == true
    }

    /// Everything without a dedicated state in the design falls back to "Wird bearbeitet".
    func testRemainingEventsAreProcessing() {
        for event in [
            EuCommunication.EuCommunicationEvent.addedTask,
            .removedTask,
            .deletedAccessCode(origin: .created),
        ] {
            let sut = euOrder([event])

            expect(sut.chipStatus).to(equal(.processing), description: "\(event)")
            expect(sut.chipStatus.label) == "Wird bearbeitet"
        }
    }

    func testNewestEuEventDeterminesStatus() {
        let sut = euOrder([.createdAccessCode, .redeemedTask])

        expect(sut.chipStatus) == .redeemed
    }

    /// `EuCommunication` carries no redeem option, so the chip has two segments, not three.
    func testEuChipTextOmitsRedeemOption() {
        let sut = euOrder([.createdAccessCode])

        expect(sut.chipText) == "Code ausgestellt • 1 Rezept"
    }

    func testEuChipTextPluralisesPrescriptionCount() {
        let sut = euOrder([.createdAccessCode], taskCount: 3)

        expect(sut.chipText) == "Code ausgestellt • 3 Rezepte"
    }

    func testEuStatusColours() {
        expect(OrderChipStatus.accessCodeIssued.backgroundColor) == Colors.secondary100
        expect(OrderChipStatus.processing.backgroundColor) == Colors.secondary100
        expect(OrderChipStatus.redeemed.backgroundColor) == Colors.systemBackgroundSecondary
    }

    // MARK: - Chip text

    func testChipTextJoinsStatusOptionAndCount() {
        let sut = order(option: "onPremise", reply: reservationReply(readyForCollection: "immediately"))

        expect(sut.chipText) == "Abholbereit • Abholung • 1 Rezept"
    }

    func testChipTextPluralisesPrescriptionCount() {
        let sut = order([
            reservationReply(readyForCollection: "immediately", identifier: "a"),
            ErxTask.Communication(
                identifier: "b",
                profile: .reply,
                taskId: "secondTaskID",
                userId: "userID",
                telematikId: "telematikID",
                timestamp: "2024-01-02T10:00:00+00:00",
                payloadJSON: """
                {"version": 3, "communicationType": "reservationStatus", \
                "supplyOptionsType": "onPremise", "readyForCollection": "immediately"}
                """
            ),
        ])

        expect(sut.tasksCount) == 2
        expect(sut.chipText) == "Abholbereit • Abholung • 2 Rezepte"
    }

    func testChipTextForOrderedShipment() {
        let sut = order([dispenseRequest(option: "shipment")])

        expect(sut.chipText) == "Bestellt • Versand • 1 Rezept"
    }

    func testChipTextForCourier() {
        let sut = order(option: "delivery", reply: deliveryReply(deliveryStatus: "inTransport"))

        expect(sut.chipText) == "Auf dem Weg • Bote • 1 Rezept"
    }

    func testRedeemOptionChipLabels() {
        expect(RedeemOption.onPremise.chipLabel) == "Abholung"
        expect(RedeemOption.delivery.chipLabel) == "Bote"
        expect(RedeemOption.shipment.chipLabel) == "Versand"
    }
}
