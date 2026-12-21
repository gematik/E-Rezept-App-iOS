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

struct LinkTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let titleText: String
        let bodyText: AttributedString
        let noteTitle: String
        let note: String
        let url: URL?
        let chips: [String]

        var title: String? {
            titleText
        }

        var text: AttributedString? {
            nil
        }

        var icon: TileIcon {
            .systemName(SFSymbolName.link)
        }

        var iconColor: Color {
            Colors.primary900
        }

        var iconBackgroundColor: Color {
            Colors.primary100
        }
    }

    var body: some View {
        CommunicationTile(payload: payload, action: action) {
            UIKitTextView(attributedString: payload.bodyText) { url in
                action(.handleURL(url))
            }
            .contextMenu {
                Button(L10n.orderTxtCopyToClipboard) {
                    UIPasteboard.general.string = String(payload.bodyText.characters[...])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibility(identifier: A11y.orderDetail.message.msgTxtTitle)

            GreyDivider()

            VStack(alignment: .leading, spacing: 4) {
                Text(payload.noteTitle)
                    .font(Font.caption)
                    .foregroundColor(Colors.systemLabelSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(payload.note)
                    .font(Font.body)
                    .foregroundColor(Colors.systemLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    action(.openLink(payload.url))
                } label: {
                    HStack(spacing: 4) {
                        Text(L10n.ordDetailBtnLink)
                            .font(Font.subheadline)
                        Image(systemName: SFSymbolName.chevronForward)
                            .font(Font.subheadline.weight(.semibold))
                    }
                    .foregroundColor(Colors.primary700)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 4)
                .accessibilityIdentifier(A11y.orderDetail.list.ordDetailBtnLink)
            }
        }
    }
}

extension LinkTile.Payload {
    enum Dummies {
        static let dummy = LinkTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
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
    }
}

#Preview {
    ScrollView {
        Group {
            LinkTile(payload: .Dummies.dummy) { action in
                print(action)
            }
        }
        .padding(.horizontal)
    }
    .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
}
