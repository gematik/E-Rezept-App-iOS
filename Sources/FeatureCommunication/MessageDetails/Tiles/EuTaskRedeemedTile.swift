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

/// Notification that a prescription was redeemed by the pharmacy during EU cross-border redemption.
struct EuTaskRedeemedTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let titleText: String
        let bodyText: AttributedString

        var title: String? {
            titleText
        }

        var text: AttributedString? {
            nil
        }

        var chips: [String] {
            []
        }

        var icon: TileIcon {
            .systemName(SFSymbolName.checkmark)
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
        }
    }
}

extension EuTaskRedeemedTile.Payload {
    enum Dummies {
        static let dummy = EuTaskRedeemedTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
            titleText: "Rezept eingelöst",
            bodyText: {
                var attributedString = AttributedString("Die Apotheke in Spanien hat Ihr Rezept eingelöst.")
                attributedString.font = .body
                return attributedString
            }()
        )
    }
}

#Preview {
    ScrollView {
        Group {
            EuTaskRedeemedTile(payload: .Dummies.dummy) { print($0) }
        }
        .padding(.horizontal)
    }
    .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
}
