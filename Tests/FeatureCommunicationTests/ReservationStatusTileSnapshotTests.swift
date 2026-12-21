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
import eRpStyleKit
@testable import FeatureCommunication
import SnapshotTesting
import SwiftUI
import XCTest

@MainActor
final class ReservationStatusTileSnapshotTests: ERPSnapshotTestCase {
    private let timestamp = Date(timeIntervalSince1970: 1_704_207_000)

    private func payload(
        for status: ErxTask.Communication.Payload.ReadyForCollection,
        text: AttributedString? = nil,
        chips: [String] = []
    ) -> ReservationStatusTile.Payload {
        .init(timestamp: timestamp, reservationStatus: status, text: text, chips: chips)
    }

    private func tile(
        for status: ErxTask.Communication.Payload.ReadyForCollection,
        text: AttributedString? = nil,
        chips: [String] = []
    ) -> some View {
        ReservationStatusTile(payload: payload(for: status, text: text, chips: chips), action: { _ in })
            .padding(.horizontal)
    }

    func testImmediately() throws {
        let text = try AttributedString(
            markdown: "**Abholstatus:**\n\nIhre Bestellung ist derzeit nicht verfügbar. " +
                "Bitte kontaktieren Sie Ihre Apotheke für weitere Informationen."
        )

        let sut = VStack(spacing: 16) {
            tile(for: .immediately)
            tile(for: .sameDay)
            tile(for: .nextDay)
            tile(for: .nextDayAM)
            tile(for: .nextDayPM)
            tile(for: .unknown)
            tile(for: .notAvailable)
            tile(for: .notAvailable, text: text)
        }
        .padding()
        .frame(width: 375)
        .background(Colors.backgroundSecondary)

        assertSnapshots(of: sut, as: snapshotModi())
    }

    func testWithChips() {
        let sut = VStack(spacing: 16) {
            tile(for: .immediately, chips: ["Ibuprofen 600", "Acnatac 60mg Creme"])
        }
        .padding()
        .frame(width: 375)
        .background(Colors.backgroundSecondary)

        assertSnapshots(of: sut, as: snapshotModi())
    }
}
