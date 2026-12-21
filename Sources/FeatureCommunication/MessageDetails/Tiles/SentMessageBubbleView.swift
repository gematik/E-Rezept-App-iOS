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

/// Chat bubble for a free-text message the user sent to the pharmacy (`.dispReq` communication with
/// `communicationType == .text`). Styled as the outgoing/right-aligned counterpart to
/// `ReplyBubbleView`, which renders the pharmacy's incoming replies.
struct SentMessageBubbleView: View {
    let payload: Payload

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let title: String? = nil
        let text: AttributedString?
        var chips: [String] {
            []
        }

        var icon: TileIcon {
            .systemName("")
        }

        var iconColor: Color {
            .clear
        }

        var iconBackgroundColor: Color {
            .clear
        }
    }

    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 24,
            bottomLeadingRadius: 24,
            bottomTrailingRadius: 4,
            topTrailingRadius: 24,
            style: .continuous
        )
    }

    @Dependency(\.uiDateFormatter.relativeDateAndTimeFormatter) var uiDateFormatter

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 40)

            VStack(alignment: .trailing, spacing: 4) {
                if let text = payload.text {
                    UIKitTextView(attributedString: text, foregroundColor: .white) { _ in }
                        .background(Colors.primary)
                        .accessibilityElement(children: .contain)
                        .accessibility(identifier: A11y.orderDetail.message.msgTxtTitle)
                }

                Text(payload.timestamp, formatter: uiDateFormatter)
                    .font(Font.footnote)
                    .foregroundColor(Colors.systemColorWhite)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .background(Colors.primary)
            .clipShape(bubbleShape)
            .contextMenu(ContextMenu {
                if let text = payload.text {
                    Button(L10n.orderTxtCopyToClipboard) {
                        UIPasteboard.general.string = String(text.characters[...])
                    }
                }
            })
        }
    }
}
