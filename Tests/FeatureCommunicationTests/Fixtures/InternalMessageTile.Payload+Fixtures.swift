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

import eRpResources
@testable import FeatureCommunication
import Foundation

/// Snapshot test fixtures for `InternalMessageTile`. Based on `InternalMessageTile.Payload.Dummies`, but using a
/// fixed, past timestamp so the rendered timestamp never depends on the current wall-clock time.
extension InternalMessageTile.Payload {
    enum Fixtures {
        private static func makeText(_ string: String) -> AttributedString {
            var attributedString = (try? AttributedString(
                markdown: string,
                options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            )) ?? AttributedString(string)
            attributedString.font = .subheadline
            return attributedString
        }

        static let welcome = InternalMessageTile.Payload(
            timestamp: TileFixtureDate.timestamp,
            header: .icon,
            title: "🎉 Herzlich Willkommen!",
            text: makeText(L10n.internMsgWelcome.text)
        )

        static let changelog = InternalMessageTile.Payload(
            timestamp: TileFixtureDate.timestamp,
            header: .chip(L10n.internMsgChangeLogChip("1.33.0").text),
            title: nil,
            text: makeText(
                "**🔐 Anmelden für Privatversicherte**\nDas Anmelden für Privatversicherte ist jetzt optimiert. " +
                    "Mit wenigen Klicks können Sie sich bequem mit Ihrer GesundheitsID anmelden.\n\n" +
                    "**♿️ Barrierefreiheit**\nDie Profileinstellungen wurden überarbeitet, " +
                    "um die Barrierefreiheit weiter zu erhöhen."
            )
        )
    }
}
