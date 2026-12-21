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
import Dependencies
import eRpKit
import eRpResources
import eRpStyleKit
import FeatureHelpers
import Foundation
import MapKit
import SwiftUI

/// Sample payloads covering each variant of the delivery status design.
extension DeliveryStatusTile.Payload {
    enum Dummies {
        private static let timestamp = Date(timeIntervalSince1970: 1_704_207_000)
        private static let eta = ETA(
            start: Date(timeIntervalSince1970: 1_704_193_200),
            end: Date(timeIntervalSince1970: 1_704_202_200)
        )
        private static let berlin = Position(latitude: 52.520_008, longitude: 13.404_954)

        /// Courier, order being prepared, with an arrival window — node 53329:2230.
        static let courierPreparing = DeliveryStatusTile.Payload(
            deliveryIcon: .courier,
            timestamp: timestamp,
            titleText: "Bestellung wird vorbereitet",
            caption: nil,
            note: nil,
            eta: eta,
            position: nil,
            trackingURL: nil,
            contact: nil,
            chips: []
        )

        /// Shipment variant of the same state — node 53329:2217.
        static let shipmentPreparing = DeliveryStatusTile.Payload(
            deliveryIcon: .shipment,
            timestamp: timestamp,
            titleText: "Bestellung wird vorbereitet",
            caption: nil,
            note: nil,
            eta: eta,
            position: nil,
            trackingURL: nil,
            contact: nil,
            chips: []
        )

        /// In transit with the courier's position and a note — node 53383:1873.
        static let inTransportWithMap = DeliveryStatusTile.Payload(
            deliveryIcon: .courier,
            timestamp: timestamp,
            titleText: "Bestellung ist auf dem Weg",
            caption: nil,
            note: "Der Bote ist jetzt unterwegs!",
            eta: eta,
            position: berlin,
            trackingURL: nil,
            contact: nil,
            chips: []
        )

        /// In transit with a tracking link and a note — node 53383:1959.
        static let inTransportWithTracking = DeliveryStatusTile.Payload(
            deliveryIcon: .shipment,
            timestamp: timestamp,
            titleText: "Bestellung ist auf dem Weg",
            caption: nil,
            note: "Ist losgeschickt!",
            eta: eta,
            position: nil,
            trackingURL: URL(string: "https://www.dhl.de"),
            contact: nil,
            chips: []
        )

        /// Disrupted, still showing the courier's position — node 53383:1912.
        static let incidentWithMap = DeliveryStatusTile.Payload(
            deliveryIcon: .courier,
            timestamp: timestamp,
            titleText: "Die Lieferung verzögert sich",
            caption: nil,
            note: nil,
            eta: eta,
            position: berlin,
            trackingURL: nil,
            contact: nil,
            chips: []
        )

        /// Disrupted with the pharmacy's note — node 53412:68407.
        static let incidentWithNote = DeliveryStatusTile.Payload(
            deliveryIcon: .courier,
            timestamp: timestamp,
            titleText: "Die Lieferung verzögert sich",
            caption: nil,
            note: "Sorry, Grippewelle :/ Wir kommen morgen.",
            eta: nil,
            position: nil,
            trackingURL: nil,
            contact: nil,
            chips: []
        )

        /// Disrupted with a tracking link — node 53412:68415.
        static let incidentWithTracking = DeliveryStatusTile.Payload(
            deliveryIcon: .courier,
            timestamp: timestamp,
            titleText: "Die Lieferung verzögert sich",
            caption: nil,
            note: nil,
            eta: nil,
            position: nil,
            trackingURL: URL(string: "https://www.dhl.de"),
            contact: nil,
            chips: []
        )

        /// Disrupted with neither note nor link, so the pharmacy's contact details show
        /// instead — node 53383:1927.
        static let incidentWithContact = DeliveryStatusTile.Payload(
            deliveryIcon: .courier,
            timestamp: timestamp,
            titleText: "Die Lieferung verzögert sich",
            caption: nil,
            note: nil,
            eta: nil,
            position: nil,
            trackingURL: nil,
            contact: .init(openingState: .open(closingDateTime: "18:00"), canCall: true, canMail: true),
            chips: []
        )

        /// Delivered — checkmark icon and a closing note — node 53383:1901.
        static let delivered = DeliveryStatusTile.Payload(
            deliveryIcon: .completed,
            timestamp: Date(timeIntervalSince1970: 1_704_210_480),
            titleText: "Bestellung geliefert",
            caption: "Ihre Medikamente sind angekommen. Gute Genesung!",
            note: nil,
            eta: nil,
            position: nil,
            trackingURL: nil,
            contact: nil,
            chips: []
        )
    }
}
