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

struct DispenseRequestTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let type: DeliveryType
        let timestamp: Date
        let bodyText: AttributedString
        let prescriptionChips: [PrescriptionChip]

        enum DeliveryType: Equatable {
            case pickup
            case delivery
            case shipment

            var resourceName: ImageAsset {
                switch self {
                case .pickup:
                    return Asset.Pharmacy.btnApoLarge
                case .delivery:
                    return Asset.Pharmacy.btnCarLarge
                case .shipment:
                    return Asset.Pharmacy.btnLkwLarge
                }
            }
        }

        var title: String? {
            L10n.ordDetailTxtOrderPlacedTitle.text
        }

        var text: AttributedString? {
            nil
        }

        var chips: [String] {
            []
        }

        var icon: TileIcon {
            .asset(type.resourceName)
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
                if !payload.prescriptionChips.isEmpty {
                    Text(L10n.ordDetailTxtOrderedPrescriptions)
                        .font(Font.caption.weight(.semibold))
                        .foregroundColor(Colors.systemLabelSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(payload.prescriptionChips) { task in
                    Button {
                        action(.task(id: task.id))
                    } label: {
                        Label {
                            Text(task.name)
                                .multilineTextAlignment(.leading)
                        } icon: {
                            Image(systemName: SFSymbolName.chevronForward)
                        }
                    }
                    .labelStyle(.trailingIcon)
                    .buttonStyle(.secondarySmall)
                }
            }
        }
    }
}

extension DispenseRequestTile.Payload {
    enum Dummies {
        static let dummy1 = DispenseRequestTile.Payload(
            type: .delivery,
            timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
            bodyText: {
                var attributedString =
                    try? AttributedString(
                        markdown: """
                        [Lorem](https://gematik.de) ipsum dolor sit amet, consectetur adipiscing elit.
                        Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.
                        """
                    )
                attributedString?.font = .body
                return attributedString ?? ""
            }(),
            prescriptionChips: [
                PrescriptionChip(name: "Medikament 1", id: "1"),
                PrescriptionChip(name: "Medikament 2", id: "2"),
                PrescriptionChip(name: "Medikament 3", id: "3"),
                PrescriptionChip(
                    name: "Paracetamol 50 mi teinem wirklichanzangen NamenderübermehrereZeilengeht",
                    id: "4"
                ),
            ]
        )
    }
}

#Preview {
    ScrollView {
        Group {
            DispenseRequestTile(payload: .Dummies.dummy1) { action in
                print(action)
            }
        }.padding(.horizontal)
    }
    .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
}
