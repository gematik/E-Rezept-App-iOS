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

struct PickupTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let titleText: String
        let bodyText: AttributedString?
        let dmcCode: String?
        let hrCode: String?
        let chips: [String]

        var title: String? {
            titleText
        }

        var text: AttributedString? {
            nil
        }

        var icon: TileIcon {
            .systemName(SFSymbolName.figureWalk)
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
            if let bodyText = payload.bodyText {
                UIKitTextView(attributedString: bodyText) { url in
                    action(.handleURL(url))
                }
                .contextMenu {
                    Button(L10n.orderTxtCopyToClipboard) {
                        UIPasteboard.general.string = String(bodyText.characters[...])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibility(identifier: A11y.orderDetail.message.msgTxtTitle)
            }

            Button {
                action(.showPickupCode(dmcCode: payload.dmcCode, hrCode: payload.hrCode))
            } label: {
                HStack(spacing: 4) {
                    Text(L10n.ordDetailBtnOnPremise)
                        .font(Font.subheadline)
                    Image(systemName: SFSymbolName.chevronForward)
                        .font(Font.subheadline.weight(.semibold))
                }
                .foregroundColor(Colors.primary700)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier(A11y.orderDetail.list.ordDetailBtnDmc)
        }
    }
}

extension PickupTile.Payload {
    enum Dummies {
        static let dummy = PickupTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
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
    }
}

#Preview {
    ScrollView {
        Group {
            PickupTile(payload: .Dummies.dummy) { action in
                print(action)
            }
        }
        .padding(.horizontal)
    }
    .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
}
