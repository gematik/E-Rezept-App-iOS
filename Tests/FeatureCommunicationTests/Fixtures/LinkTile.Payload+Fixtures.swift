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

/// Snapshot test fixtures for `LinkTile`. Based on `LinkTile.Payload.Dummies`, but using a fixed, past timestamp so
/// the rendered timestamp never depends on the current wall-clock time.
extension LinkTile.Payload {
    enum Fixtures {
        static let dummy = LinkTile.Payload(
            timestamp: TileFixtureDate.timestamp,
            titleText: "Link erhalten",
            bodyText: {
                var attributedString = AttributedString("Die Apotheke hat Ihnen einen Link zur Verfügung gestellt.")
                attributedString.font = .body
                return attributedString
            }(),
            noteTitle: "Hinweis der Apotheke:",
            note: "Ihr Warenkorb steht in unserem Online-Shop bereit.",
            url: URL(string: "https://gematik.de"),
            chips: ["Ibuprofen 600", "Acnatac 60mg Creme"]
        )

        /// Same as ``dummy``, but without any affected prescriptions to show the chips-less layout.
        static let noChips = LinkTile.Payload(
            timestamp: dummy.timestamp,
            titleText: dummy.titleText,
            bodyText: dummy.bodyText,
            noteTitle: dummy.noteTitle,
            note: dummy.note,
            url: dummy.url,
            chips: []
        )
    }
}
