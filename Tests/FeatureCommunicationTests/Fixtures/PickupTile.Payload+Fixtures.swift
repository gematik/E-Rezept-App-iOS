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

/// Snapshot test fixtures for `PickupTile`. Based on `PickupTile.Payload.Dummies`, but using a fixed, past
/// timestamp so the rendered timestamp never depends on the current wall-clock time.
extension PickupTile.Payload {
    enum Fixtures {
        static let dummy = PickupTile.Payload(
            timestamp: TileFixtureDate.timestamp,
            titleText: "Medikamente abholbereit",
            bodyText: {
                var attributedString = AttributedString(
                    "Bitte kommen Sie morgen zwischen 12 und 13 Uhr in unsere Apotheke."
                )
                attributedString.font = .body
                return attributedString
            }(),
            dmcCode: "Test_01___Rezept_01___abcdefg12345",
            hrCode: "T01__R01",
            chips: ["Ibuprofen 600", "Acnatac 60mg Creme"]
        )

        /// Same as ``dummy``, but without any affected prescriptions to show the chips-less layout.
        static let noChips = PickupTile.Payload(
            timestamp: dummy.timestamp,
            titleText: dummy.titleText,
            bodyText: dummy.bodyText,
            dmcCode: dummy.dmcCode,
            hrCode: dummy.hrCode,
            chips: []
        )
    }
}
