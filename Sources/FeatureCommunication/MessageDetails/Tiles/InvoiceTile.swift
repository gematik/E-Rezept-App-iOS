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

struct InvoiceTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let bodyText: AttributedString
        let state: State
        let chips: [String]

        enum State: Equatable {
            case available(label: String)
            case deleted(label: String)
        }

        var title: String? {
            L10n.ordDetailTxtInvoiceReceivedTitle.text
        }

        var text: AttributedString? {
            nil
        }

        var icon: TileIcon {
            .systemName(SFSymbolName.docPlaintext)
        }

        var iconColor: Color {
            Colors.secondary900
        }

        var iconBackgroundColor: Color {
            Colors.secondary100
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

            Group {
                switch payload.state {
                case let .available(label):
                    Button {
                        action(.showInvoice)
                    } label: {
                        HStack(spacing: 4) {
                            Text(label)
                                .font(Font.subheadline)
                            Image(systemName: SFSymbolName.chevronForward)
                                .font(Font.subheadline.weight(.semibold))
                        }
                        .foregroundColor(Colors.primary700)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                case let .deleted(label):
                    Text(label)
                        .font(Font.subheadline)
                        .foregroundColor(Colors.red700)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

extension InvoiceTile.Payload {
    enum Dummies {
        static var text: AttributedString {
            var attributedString = AttributedString("Sie haben eine Apothekenrechnung zu Ihrem Medikament erhalten.")
            attributedString.font = .body
            return attributedString
        }

        static let available = InvoiceTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
            bodyText: text,
            state: .available(label: "Apothekenrechnung anzeigen"),
            chips: ["Ibuprofen 600", "Acnatac 60mg Creme"]
        )

        static let deleted = InvoiceTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
            bodyText: text,
            state: .deleted(label: "Apothekenrechnung gelöscht"),
            chips: []
        )
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 16) {
            InvoiceTile(payload: .Dummies.available) { action in
                print(action)
            }
            InvoiceTile(payload: .Dummies.deleted) { action in
                print(action)
            }
        }
        .padding(.horizontal)
    }
    .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
}
