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

final class DeliveryStatusTileSnapshotTests: ERPSnapshotTestCase {
    func testAllVariantsPart1() {
        let sut = VStack(spacing: 16) {
            DeliveryStatusTile(payload: .Fixtures.courierPreparing) { _ in }
            DeliveryStatusTile(payload: .Fixtures.shipmentPreparing) { _ in }
            DeliveryStatusTile(payload: .Fixtures.inTransportWithMap) { _ in }
            DeliveryStatusTile(payload: .Fixtures.inTransportWithTracking) { _ in }

            Spacer()
        }
        .padding()
        .frame(width: 375, height: 1400)
        .background(Colors.backgroundSecondary)

        assertSnapshots(of: sut, as: snapshotModi())
    }

    func testAllVariantsPart2() {
        let sut = VStack(spacing: 16) {
            DeliveryStatusTile(payload: .Fixtures.incidentWithMap) { _ in }
            DeliveryStatusTile(payload: .Fixtures.incidentWithNote) { _ in }
            DeliveryStatusTile(payload: .Fixtures.incidentWithTracking) { _ in }
            DeliveryStatusTile(payload: .Fixtures.incidentWithContact) { _ in }
            DeliveryStatusTile(payload: .Fixtures.delivered) { _ in }

            Spacer()
        }
        .padding()
        .frame(width: 375, height: 1400)
        .background(Colors.backgroundSecondary)

        assertSnapshots(of: sut, as: snapshotModi())
    }

    func testWithChips() {
        let sut = VStack(spacing: 16) {
            DeliveryStatusTile(payload: .Fixtures.deliveredWithChips) { _ in }
        }
        .padding()
        .frame(width: 375)
        .background(Colors.backgroundSecondary)

        assertSnapshots(of: sut, as: snapshotModi())
    }
}
