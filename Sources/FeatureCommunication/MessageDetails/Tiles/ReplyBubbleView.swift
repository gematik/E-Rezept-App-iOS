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

import Dependencies
import eRpStyleKit
import SwiftUI

struct ReplyBubbleView: View {
    let payload: Payload

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let title: String?
        let text: AttributedString?
        var chips: [String] {
            []
        }

        var icon: TileIcon {
            .systemName("")
        }

        var iconColor: Color {
            .red
        }

        var iconBackgroundColor: Color {
            .red
        }
    }

    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 24,
            bottomLeadingRadius: 4,
            bottomTrailingRadius: 24,
            topTrailingRadius: 24,
            style: .continuous
        )
    }

    @Dependency(\.uiDateFormatter.relativeDateAndTimeFormatter) var uiDateFormatter

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    Text(payload.title.map { $0 + " – " } ?? "") +
                        Text(payload.timestamp, formatter: uiDateFormatter)
                }
                .font(Font.footnote)
                .foregroundColor(Colors.primary900)

                if let text = payload.text {
                    UIKitTextView(attributedString: text) { _ in }
                        .background(Color.clear)
                        .accessibilityElement(children: .contain)
                        .accessibility(identifier: A11y.orderDetail.message.msgTxtTitle)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Colors.primary100)
            .clipShape(bubbleShape)
            .overlay(bubbleShape.stroke(Colors.primary300, lineWidth: 0.5))
            .contextMenu(ContextMenu {
                if let text = payload.text {
                    Button(L10n.orderTxtCopyToClipboard) {
                        UIPasteboard.general.string = String(text.characters[...])
                    }
                }
            })

            Spacer(minLength: 40)
        }
    }
}
