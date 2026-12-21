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

@testable import FeatureCommunication
import Foundation

/// Snapshot test fixtures for `DispenseRequestTile`. Based on `DispenseRequestTile.Payload.Dummies`, but using a
/// fixed, past timestamp so the rendered relative/formatted time never depends on the current wall-clock time.
extension DispenseRequestTile.Payload {
    enum Fixtures {
        static let dummy1 = DispenseRequestTile.Payload(
            type: .delivery,
            timestamp: TileFixtureDate.timestamp,
            bodyText: {
                var attributedString =
                    try? AttributedString(
                        markdown: """
                        [Lorem](https://gematik.de) ipsum dolor sit amet, consectetur adipiscing elit.
                        Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.
                        """
                    )
                attributedString?.font = .body
                return attributedString ?? ""
            }(),
            prescriptionChips: [
                PrescriptionChip(name: "Medikament 1", id: "1"),
                PrescriptionChip(name: "Medikament 2", id: "2"),
                PrescriptionChip(name: "Medikament 3", id: "3"),
                PrescriptionChip(
                    name: "Paracetamol 50 mi teinem wirklichanzangen NamenderübermehrereZeilengeht",
                    id: "4"
                ),
            ]
        )
    }
}
