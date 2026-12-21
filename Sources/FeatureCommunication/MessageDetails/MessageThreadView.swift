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
import eRpStyleKit
import FeatureHelpers
import SwiftUI

public struct MessageThreadView: View {
    @Bindable var store: StoreOf<MessageThreadDomain>

    public init(store: StoreOf<MessageThreadDomain>) {
        self.store = store
    }

    public var body: some View {
        BottomAnchoredScrollView(scrollAnchorID: store.messages.last?.id) {
            LazyVStack(spacing: 16) {
                ForEach(store.messages) { message in
                    Group {
                        if let timelineEntry = message.message {
                            MessageThreadElementView(
                                store: store,
                                timelineEntry: timelineEntry
                            )
                        } else {
                            SentMessageBubbleView(payload: .init(
                                timestamp: message.timestamp ?? Date(),
                                text: AttributedString(message.content)
                            ))
                        }
                    }
                    .id(message.id)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        } input: {
            Group {
                if store.showsMessageInput {
                    InputBarView(store: store)
                }
            }
        } scrollBackButton: {
            Image(systemName: "chevron.down.circle.fill")
                .font(.title)
                .foregroundStyle(.white, .blue)
                .shadow(radius: 4)
        }
        .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
        .fullScreenCover(
            item: $store.scope(state: \.destination?.courierMap, action: \.destination.courierMap),
            content: CourierMapView.init(store:)
        )
        .refreshable {
            await store.send(.refresh).finish()
        }
        .task {
            await store.send(.task).finish()
        }
    }
}

private struct InputBarView: View {
    @Bindable var store: StoreOf<MessageThreadDomain>

    var body: some View {
        HStack(spacing: 8) {
            TextField("Message", text: $store.inputText, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1 ... 5)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .disabled(!store.canSendMessage || store.isSending)

            Button {
                store.send(.sendButtonTapped)
            } label: {
                Image(systemName: SFSymbolName.sendMessage)
                    .font(.title2)
            }
            .disabled(
                store.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !store.canSendMessage
                    || store.isSending
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Colors.systemBackground.ignoresSafeArea())
    }
}

#Preview {
    NavigationStack {
        MessageThreadView(
            store: Store(initialState: .init(message: CommunicationMessage.order(Order.Dummies.orderCommunications1))) {
                MessageThreadDomain()
            }
        )
    }
}
