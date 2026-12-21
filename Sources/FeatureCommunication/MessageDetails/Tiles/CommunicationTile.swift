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
import eRpResources
import eRpStyleKit
import FeatureHelpers
import Foundation
import SwiftUI

/// The leading icon shown in the circle at the top of a `CommunicationTile`.
enum TileIcon: Equatable {
    /// A SF Symbol, referenced by its name.
    case systemName(String)
    /// A custom image asset.
    case asset(ImageAsset)
    /// A text chip/capsule shown instead of an icon circle (e.g. version badges).
    case chip(String)
}

protocol PayloadProtocol {
    var timestamp: Date { get }
    var title: String? { get }
    var text: AttributedString? { get }
    var chips: [String] { get }

    var icon: TileIcon { get }
    var iconColor: Color { get }
    var iconBackgroundColor: Color { get }
}

struct CommunicationTile<Content: View>: View {
    var payload: PayloadProtocol
    var content: Content
    let action: (TileAction) -> Void

    init(payload: PayloadProtocol, action: @escaping (TileAction) -> Void, @ViewBuilder content: () -> Content) {
        self.payload = payload
        self.action = action
        self.content = content()
    }

    @Dependency(\.uiDateFormatter.relativeDateAndTimeFormatter) var uiDateFormatter

    var body: some View {
        VStack(spacing: 16) {
            iconView

            VStack(spacing: 4) {
                Text(payload.timestamp, formatter: uiDateFormatter)
                    .font(Font.caption.italic())
                    .foregroundColor(Colors.systemLabelSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)

                if let title = payload.title {
                    Text(title)
                        .font(Font.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundColor(Colors.systemLabel)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }

            content

            if let text = payload.text {
                GreyDivider()

                VStack(spacing: 4) {
                    Text(L10n.ordDetailsPaymentPharmacyMessageTitle)
                        .font(Font.caption)
                        .multilineTextAlignment(.center)
                        .foregroundColor(Colors.systemLabelSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    UIKitTextView(attributedString: text) { url in
                        action(.handleURL(url))
                    }
                    .contextMenu {
                        Button(L10n.orderTxtCopyToClipboard) {
                            UIPasteboard.general.string = String(text.characters[...])
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibility(identifier: A11y.orderDetail.message.msgTxtTitle)
                }
            }

            if !payload.chips.isEmpty {
                GreyDivider()

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.ordDetailsAffectedPrescriptionsTitle)
                        .font(Font.caption)
                        .foregroundColor(Colors.systemLabelSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    ForEach(payload.chips, id: \.self) { chip in
                        Text(chip)
                            .font(Font.caption)
                            .multilineTextAlignment(.leading)
                            .foregroundColor(Colors.primary900)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Colors.primary100)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .accessibility(identifier: A11y.orderDetail.message.msgTxtChips)
            }
        }
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .padding()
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

    @ViewBuilder private var iconView: some View {
        switch payload.icon {
        case let .systemName(name):
            Image(systemName: name)
                .font(Font.subheadline)
                .foregroundColor(payload.iconColor)
                .frame(width: 32, height: 32)
                .background(Circle().fill(payload.iconBackgroundColor))
        case let .asset(asset):
            Image(asset: asset)
                .font(Font.subheadline)
                .foregroundColor(payload.iconColor)
                .frame(width: 32, height: 32)
                .background(Circle().fill(payload.iconBackgroundColor))
        case let .chip(text):
            Text(text)
                .font(Font.caption.weight(.semibold))
                .foregroundColor(Colors.primary700)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Colors.primary100)
                .clipShape(Capsule())
        }
    }
}

struct DemoPayload: PayloadProtocol {
    var timestamp: Date = .init()
    var title: String? = L10n.addTxtTitle.text
    var text: AttributedString? = AttributedString("Demo Text")
    var chips: [String] = ["Chip 1", "Chip 2"]

    var icon: TileIcon = .systemName("star.fill")
    var iconColor: Color = .yellow
    var iconBackgroundColor: Color = .gray
}

struct MyTile: View {
    let action: (TileAction) -> Void

    var body: some View {
        CommunicationTile(payload: DemoPayload(), action: action) {
            Text("Hello World2!")
        }
    }
}

#Preview {
    NavigationStack {
        ScrollView {
            MyTile { _ in }
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Colors.backgroundSecondary.ignoresSafeArea())
    }
}
