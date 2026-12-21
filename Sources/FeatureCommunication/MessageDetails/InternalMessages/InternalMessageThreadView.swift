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
import eRpKit
import eRpStyleKit
import FeatureHelpers
import SwiftUI

/// A read-only, top-anchored list of the app-generated internal messages (welcome note and
/// version change-log). Newer messages appear first.
public struct InternalMessageThreadView: View {
    @Bindable var store: StoreOf<InternalMessageThreadDomain>

    public init(store: StoreOf<InternalMessageThreadDomain>) {
        self.store = store
    }

    public var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                ForEach(store.communication.messages) { message in
                    InternalMessageTile(
                        payload: CommunicationMessage.internalCommunicationPayload(from: message)
                    ) { action in
                        if case let .handleURL(url) = action {
                            store.send(.openUrl(url: url))
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
        .alert($store.scope(
            state: \.destination?.alert?.alert,
            action: \.destination.alert
        ))
        .task {
            await store.send(.task).finish()
        }
    }
}

#Preview {
    NavigationStack {
        InternalMessageThreadView(
            store: Store(initialState: .init(
                communication: InternalCommunication(
                    messages: [
                        InternalCommunication.Message(
                            id: "2",
                            timestamp: Date(),
                            text: "**🔐 Anmelden für Privatversicherte**\nDas Anmelden für Privatversicherte ist jetzt"
                                + " optimiert.",
                            version: "1.33.0",
                            isRead: true
                        ),
                        InternalCommunication.Message(
                            id: "1",
                            timestamp: Date().addingTimeInterval(-60 * 60 * 24),
                            text: L10n.internMsgWelcome.text,
                            version: "0.0.0",
                            isRead: true
                        ),
                    ]
                )
            )) {
                InternalMessageThreadDomain()
            }
        )
    }
}
