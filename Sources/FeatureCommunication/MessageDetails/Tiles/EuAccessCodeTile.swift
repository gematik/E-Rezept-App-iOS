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

struct EuAccessCodeTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let titleText: String
        let bodyText: AttributedString
        let state: State

        enum State: Equatable {
            /// The access code is valid and can be shown or revoked.
            case active
            /// The access code has been revoked.
            case revoked
            /// No follow-up action available.
            case none
        }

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
            .systemName(SFSymbolName.globeEU)
        }

        var iconColor: Color {
            Colors.primary900
        }

        var iconBackgroundColor: Color {
            Colors.primary100
        }
    }

    private var hasFooter: Bool {
        payload.state != .none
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

            if hasFooter {
                GreyDivider()

                VStack(alignment: .leading, spacing: 12) {
                    switch payload.state {
                    case .active:
                        Button {
                            action(.showEuAccessCode)
                        } label: {
                            HStack(spacing: 4) {
                                Text(L10n.ordDetailBtnRefreshCode)
                                    .font(Font.subheadline)
                                Image(systemName: SFSymbolName.chevronForward)
                                    .font(Font.subheadline.weight(.semibold))
                            }
                            .foregroundColor(Colors.primary700)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityIdentifier(A11y.orderDetail.list.ordDetailBtnRefreshCode)

                        Button {
                            action(.revokeEuAccessCode)
                        } label: {
                            HStack(spacing: 4) {
                                Text(L10n.ordDetailBtnRevokeCode)
                                    .font(Font.subheadline)
                                Image(systemName: SFSymbolName.chevronForward)
                                    .font(Font.subheadline.weight(.semibold))
                            }
                            .foregroundColor(Colors.primary700)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityIdentifier(A11y.orderDetail.list.ordDetailBtnRevokeAccessCode)
                    case .revoked:
                        Text(L10n.ordDetailBtnRevokedCode)
                            .font(Font.subheadline)
                            .foregroundColor(Colors.red700)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier(A11y.orderDetail.list.ordDetailBtnAccessCodeRevoked)
                    case .none:
                        EmptyView()
                    }
                }
            }
        }
    }
}

extension EuAccessCodeTile.Payload {
    enum Dummies {
        static func makeText(_ string: String) -> AttributedString {
            var attributedString = AttributedString(string)
            attributedString.font = .body
            return attributedString
        }

        static let active = EuAccessCodeTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
            titleText: "Willkommen in Spanien 🇪🇸",
            bodyText: makeText(
                "Sie haben einen Code für die Einlösung Ihres Rezeptes in Spanien abgerufen. " +
                    "Spanien kann bis 19:48 Uhr auf Ihre ausgewählten Rezepte zugreifen."
            ),
            state: .active
        )

        static let revoked = EuAccessCodeTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
            titleText: "Willkommen in Spanien 🇪🇸",
            bodyText: makeText(
                "Sie haben einen Code für die Einlösung Ihres Rezeptes in Spanien abgerufen. " +
                    "Spanien kann nicht mehr auf Ihre ausgewählten Rezepte zugreifen."
            ),
            state: .revoked
        )

        static let generated = EuAccessCodeTile.Payload(
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
            titleText: "Einlösecode generiert",
            bodyText: makeText("Sie haben einen Code für die Einlösung Ihres Rezeptes in Spanien abgerufen."),
            state: .none
        )
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 16) {
            EuAccessCodeTile(payload: .Dummies.active) { print($0) }
            EuAccessCodeTile(payload: .Dummies.revoked) { print($0) }
            EuAccessCodeTile(payload: .Dummies.generated) { print($0) }
        }
        .padding(.horizontal)
    }
    .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
}
