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

import SwiftUI

public struct BottomAnchoredScrollView<Content: View, Input: View, ScrollBackButton: View, AnchorID: Hashable>: View {
    let scrollAnchorID: AnchorID?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let input: () -> Input
    @ViewBuilder let scrollBackButton: () -> ScrollBackButton

    @State private var showScrollBackButton = false

    public init(
        scrollAnchorID: AnchorID?,
        content: @escaping () -> Content,
        input: @escaping () -> Input,
        scrollBackButton: @escaping () -> ScrollBackButton
    ) {
        self.scrollAnchorID = scrollAnchorID
        self.content = content
        self.input = input
        self.scrollBackButton = scrollBackButton
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    content()
                        .background(
                            GeometryReader { contentGeo in
                                Color.clear.preference(
                                    key: ContentBottomOffsetKey.self,
                                    value: contentGeo.frame(in: .named(String.bottomAnchoredScrollCoordinateSpace)).maxY
                                )
                            }
                        )
                }
                .defaultScrollAnchor(.bottom)
                .overlay {
                    GeometryReader { scrollGeo in
                        Color.clear.onPreferenceChange(ContentBottomOffsetKey.self) { contentMaxY in
                            let distanceFromBottom = contentMaxY - scrollGeo.size.height
                            showScrollBackButton = distanceFromBottom > 30
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if showScrollBackButton {
                        Button {
                            withAnimation {
                                proxy.scrollTo(scrollAnchorID, anchor: .bottom)
                            }
                        } label: {
                            scrollBackButton()
                        }
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: showScrollBackButton)
                .onChange(of: scrollAnchorID, initial: true) {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(50))
                        withAnimation {
                            proxy.scrollTo(scrollAnchorID, anchor: .bottom)
                        }
                    }
                }
            }
            .coordinateSpace(name: String.bottomAnchoredScrollCoordinateSpace)

            Divider()

            input()
        }
    }
}

private struct ContentBottomOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

extension String {
    static let bottomAnchoredScrollCoordinateSpace = "bottomAnchoredScroll"
}
