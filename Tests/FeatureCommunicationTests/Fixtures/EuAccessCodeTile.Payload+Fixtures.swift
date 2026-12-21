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

/// Snapshot test fixtures for `EuAccessCodeTile`. Based on `EuAccessCodeTile.Payload.Dummies`, but using a fixed,
/// past timestamp so the rendered timestamp never depends on the current wall-clock time.
extension EuAccessCodeTile.Payload {
    enum Fixtures {
        private static func makeText(_ string: String) -> AttributedString {
            var attributedString = AttributedString(string)
            attributedString.font = .body
            return attributedString
        }

        static let active = EuAccessCodeTile.Payload(
            timestamp: TileFixtureDate.timestamp,
            titleText: "Willkommen in Spanien 🇪🇸",
            bodyText: makeText(
                "Sie haben einen Code für die Einlösung Ihres Rezeptes in Spanien abgerufen. " +
                    "Spanien kann bis 19:48 Uhr auf Ihre ausgewählten Rezepte zugreifen."
            ),
            state: .active
        )

        static let revoked = EuAccessCodeTile.Payload(
            timestamp: TileFixtureDate.timestamp,
            titleText: "Willkommen in Spanien 🇪🇸",
            bodyText: makeText(
                "Sie haben einen Code für die Einlösung Ihres Rezeptes in Spanien abgerufen. " +
                    "Spanien kann nicht mehr auf Ihre ausgewählten Rezepte zugreifen."
            ),
            state: .revoked
        )

        static let generated = EuAccessCodeTile.Payload(
            timestamp: TileFixtureDate.timestamp,
            titleText: "Einlösecode generiert",
            bodyText: makeText("Sie haben einen Code für die Einlösung Ihres Rezeptes in Spanien abgerufen."),
            state: .none
        )
    }
}
