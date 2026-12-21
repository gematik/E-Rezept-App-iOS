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

struct PaymentTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let text: AttributedString?

        let totalAmount: Int
        let paymentMethods: [ErxTask.Communication.Payload.PaymentMethod]

        let chips: [String]

        var title: String? {
            if totalAmount > 0 {
                return L10n.ordDetailsPaymentRequiredTitle.text
            } else {
                return L10n.ordDetailsPaymentNotRequiredTitle.text
            }
        }

        var subTitle: StringAsset? {
            if totalAmount > 0 {
                return L10n.ordDetailsPaymentRequiredText
            }
            return nil
        }

        var totalAmountHeader: StringAsset? {
            if totalAmount == 0 {
                return L10n.ordDetailsPaymentNotRequiredText
            }
            return nil
        }

        var icon: TileIcon {
            .systemName(SFSymbolName.euroSign)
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
            if let subTitle = payload.subTitle {
                Text(subTitle)
                    .font(Font.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundColor(Colors.systemLabelSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 4) {
                if let totalAmountHeader = payload.totalAmountHeader {
                    Text(totalAmountHeader)
                        .font(Font.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundColor(Colors.systemLabelSecondary)

                    Text(L10n.ordDetailsPaymentFreeText)
                } else {
                    // display total amount in euros with 2 decimal places
                    Text(payload.totalAmount, format: .currency(code: "EUR").scale(0.01))
                }
            }
            .font(Font.largeTitle.weight(.semibold))
            .foregroundColor(Colors.systemLabel)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 40)
            .padding(.vertical)
            .background(RoundedRectangle(cornerRadius: 16).fill(Colors.backgroundSecondary))

            if !payload.paymentMethods.isEmpty {
                Text(L10n.ordDetailsPaymentMethodsInfoText)
                    .font(.footnote)
                    .multilineTextAlignment(.leading)
                    .foregroundColor(Colors.systemLabelSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // split payment methods into sets of 3 with minimum count of 2 per row
            let paymentMethods = payload.paymentMethods.chunked(into: 3, minItems: 2)
            ForEach(Array(paymentMethods.enumerated()), id: \.offset) { _, paymentRow in
                HStack(spacing: 16) {
                    ForEach(Array(paymentRow.enumerated()), id: \.offset) { _, payment in
                        PaymentButton(paymentMethod: payment, action: action)
                    }
                }
            }
        }
    }
}

struct PaymentButton: View {
    let paymentMethod: ErxTask.Communication.Payload.PaymentMethod
    let action: (TileAction) -> Void

    var body: some View {
        let url = paymentMethod.url.flatMap { URL(string: $0) }
        Button {
            if let url {
                action(.handleURL(url))
            }
        } label: {
            Label {
                Text(paymentMethod.method.rawValue)
            } icon: {
                Image(asset: paymentMethod.imageAsset)
            }
        }
        .buttonStyle(
            .picture(
                style: .supply,
                isActive: false,
                width: .infinite,
                height: .infinite
            )
        )
        .disabled(url == nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension ErxTask.Communication.Payload.PaymentMethod {
    var imageAsset: ImageAsset {
        switch method {
        case .cash:
            return Asset.Communication.Payment.cash
        case .bankaccount:
            return Asset.Communication.Payment.maestro
        case .paypal:
            return Asset.Communication.Payment.paypal
        case .creditcard:
            return Asset.Communication.Payment.visa
        }
    }
}

extension Array {
    func chunked(into size: Int, minItems _: Int) -> [[Element]] {
        if count % 3 == 1, count > 3 {
            return stride(from: 0, to: count - 4, by: size).map {
                Array(self[$0 ..< Swift.min($0 + size, count)])
            } + [Array(self[count - 4 ..< count - 2]), Array(self[count - 2 ..< count])]
        } else {
            return stride(from: 0, to: count, by: size).map {
                Array(self[$0 ..< Swift.min($0 + size, count)])
            }
        }
    }
}

extension PaymentTile.Payload {
    init(unique: ErxTask.Communication.Unique, formattedText: AttributedString?, chips: [String] = []) {
        @Dependency(\.fhirDateFormatter) var fhirDateFormatter

        self.init(
            timestamp: fhirDateFormatter.date(from: unique.timestamp) ?? Date(),
            text: formattedText,
            totalAmount: unique.payload?.totalAmount ?? 0,
            paymentMethods: unique.payload?.paymentMethods ?? [],
            chips: chips
        )
    }
}

#Preview {
    NavigationStack {
        ScrollView {
            Group {
                PaymentTile(
                    payload: .init(
                        timestamp: Date().addingTimeInterval(-60 * 60 * 24 * 0.2),
                        text: {
                            var attributedString = AttributedString("Bitte den Betrag nicht eigenständig kürzen!")
                            attributedString.font = .body
                            return attributedString
                        }(),
                        totalAmount: 0,
                        paymentMethods: [
                            .init(method: .cash, url: nil),
                            .init(
                                method: .bankaccount,
                                url: "https://my.payment.provider.de/pay/<payment_transaction_id>"
                            ),
                            .init(method: .paypal, url: "https://paypal.me/<some_account>"),
                            .init(
                                method: .creditcard,
                                url: "https://my.payment.provider.de/pay/<payment_transaction_id>"
                            ),
                            .init(method: .paypal, url: "https://paypal.me/<some_account>"),
                        ],
                        chips: []
                    )
                ) { _ in }
//                    unique: .init(
//                        identifier: "1",
//                        profile: .reply,
//                        taskIds: [],
//                        insuranceId: "insurance id",
//                        telematikId: "123",
//                        orderId: nil,
//                        timestamp: "2021-05-29T10:59:37.098245933+00:00",
//                        payloadJSON:
//                    """
//                    {
//                      "version": 3,
//                      "text": "Some Text to state your request",
//                      "transactionID": "ABCD-EFGH-IJKL-MNOP",
//                      "communicationType": "paymentInfo",
//                      "totalAmount": 12530,
//                      "paymentMethods": [
//                        {
//                          "method": "cash"
//                        },
//                        {
//                          "method": "bankaccount",
//                          "url": "https://my.payment.provider.de/pay/<payment_transaction_id>"
//                        },
//                        {
//                          "method": "paypal",
//                          "url": "https://paypal.me/<some_account>"
//                        },
//                        {
//                          "method": "paypal",
//                          "url": "https://paypal.me/<some_account>"
//                        },
//                        {
//                          "method": "bankaccount",
//                          "url": "https://my.payment.provider.de/pay/<payment_transaction_id>"
//                        },
//                        {
//                          "method": "paypal",
//                          "url": "https://paypal.me/<some_account>"
//                        },
//                        {
//                          "method": "paypal",
//                          "url": "https://paypal.me/<some_account>"
//                        }
//                      ]
//                    }
//                    """
            }.padding(.horizontal)

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Colors.backgroundSecondary.ignoresSafeArea())
    }
}
