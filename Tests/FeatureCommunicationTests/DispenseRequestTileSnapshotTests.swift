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

import eRpStyleKit
@testable import FeatureCommunication
import SnapshotTesting
import SwiftUI
import XCTest

@MainActor
final class DispenseRequestTileSnapshotTests: ERPSnapshotTestCase {
    private func payload(type: DispenseRequestTile.Payload.DeliveryType) -> DispenseRequestTile.Payload {
        var attributedString = AttributedString(
            "Lorem ipsum dolor sit amet, consectetur adipiscing elit."
        )
        attributedString.font = .body

        return DispenseRequestTile.Payload(
            type: type,
            timestamp: Date(timeIntervalSince1970: 1_704_207_000),
            bodyText: attributedString,
            prescriptionChips: [
                PrescriptionChip(name: "Medikament 1", id: "1"),
                PrescriptionChip(name: "Medikament 2", id: "2"),
            ]
        )
    }

    func testAllVariants() {
        let sut = VStack(spacing: 16) {
            DispenseRequestTile(payload: payload(type: .pickup)) { _ in }
            DispenseRequestTile(payload: payload(type: .delivery)) { _ in }
            DispenseRequestTile(payload: payload(type: .shipment)) { _ in }
            DispenseRequestTile(payload: .Fixtures.dummy1) { _ in }
        }
        .padding()
        .frame(width: 375)
        .background(Colors.backgroundSecondary)

        assertSnapshots(of: sut, as: snapshotModi())
    }
}
