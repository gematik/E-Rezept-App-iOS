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
import SwiftUI
import UIKit

/// An internal, app-generated message such as the welcome note or a version change-log.
struct InternalMessageTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: Equatable {
        let timestamp: Date
        let header: Header
        let title: String?
        let text: AttributedString

        enum Header: Equatable {
            /// A leading sparkles icon (e.g. the welcome message).
            case icon
            /// A centered version chip (e.g. "Neuerungen in der App Version 1.33.0").
            case chip(String)
        }
    }

    @Dependency(\.uiDateFormatter.relativeDateAndTimeFormatter) var dateFormatter

    var body: some View {
        VStack(spacing: 16) {
            switch payload.header {
            case .icon:
                Image(systemName: SFSymbolName.sparkles)
                    .font(Font.subheadline)
                    .foregroundColor(Colors.primary900)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Colors.primary100))
            case let .chip(text):
                Text(text)
                    .font(Font.caption.weight(.semibold))
                    .foregroundColor(Colors.primary700)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Colors.primary100)
                    .clipShape(Capsule())
            }

            VStack(alignment: .leading, spacing: 8) {
                if let title = payload.title, !title.isEmpty {
                    Text(title)
                        .font(Font.subheadline.weight(.bold))
                        .foregroundColor(Colors.systemLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                UIKitTextView(attributedString: payload.text) { url in
                    action(.handleURL(url))
                }
                .contextMenu {
                    Button(L10n.orderTxtCopyToClipboard) {
                        UIPasteboard.general.string = String(payload.text.characters[...])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibility(identifier: A11y.orderDetail.message.msgTxtTitle)

                Text(payload.timestamp, formatter: dateFormatter)
                    .font(Font.caption.italic())
                    .foregroundColor(Colors.systemLabelSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Colors.backgroundNeutral)
                .shadow(color: Color.black.opacity(0.08), radius: 3, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Colors.systemGray6, lineWidth: 0.5)
        )
    }
}

extension InternalMessageTile.Payload {
    enum Dummies {
        static func makeText(_ string: String) -> AttributedString {
            var attributedString = (try? AttributedString(
                markdown: string,
                options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            )) ?? AttributedString(string)
            attributedString.font = .subheadline
            return attributedString
        }

        static let welcome = InternalMessageTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
            header: .icon,
            title: "🎉 Herzlich Willkommen!",
            text: makeText(L10n.internMsgWelcome.text)
        )

        static let changelog = InternalMessageTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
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

#Preview {
    ScrollView {
        VStack(spacing: 16) {
            InternalMessageTile(payload: .Dummies.welcome) { print($0) }
            InternalMessageTile(payload: .Dummies.changelog) { print($0) }
        }
        .padding(.horizontal)
    }
    .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
}
