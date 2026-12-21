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
import SwiftUI

struct RegisteredPushersView: View {
    @Bindable var store: StoreOf<RegisteredPushersDomain>

    private func description(for entry: RegisteredPushersDomain.State.Entry) -> String {
        entry.isThisDevice ? L10n.stgTxtRegPushersThisDevice.text : entry.appName
    }

    var body: some View {
        VStack(spacing: 0) {
            switch store.content {
            case let .loading(entries):
                if entries.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    pusherList(entries, loading: true)
                }
            case let .loaded(entries):
                if entries.isEmpty {
                    emptyState
                } else {
                    pusherList(entries, loading: false)
                }
            case .notLoaded:
                // Transient: `.task` moves straight to `.loading`; show a spinner in the meantime.
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
        .task { await store.send(.task).finish() }
        .subTitleStyle(PlainSectionContainerSubTitleStyle())
        .alert($store.scope(state: \.alert, action: \.alert))
        .navigationTitle(L10n.stgTxtRegPushersTitle)
        .navigationBarTitleDisplayMode(.inline)
        .background(Color(.secondarySystemBackground).ignoresSafeArea())
    }

    private func pusherList(_ entries: [RegisteredPushersDomain.State.Entry], loading: Bool) -> some View {
        List {
            Section(
                content: {
                    ForEach(entries) { entry in
                        HStack {
                            SubTitle(title: entry.deviceName, description: description(for: entry))
                                .accessibilityElement(children: .combine)

                            Spacer()

                            // [REQ:gemF_PushNotification:A_27665#2] Lets the user delete a registered pusher
                            Button {
                                store.send(.deleteButtonTapped(entry))
                            } label: {
                                Image(systemName: SFSymbolName.trash)
                            }
                            .tint(Colors.red700)
                            .disabled(entry.pushkey.isEmpty)
                            .accessibilityLabel(Text(L10n.stgBtnRegPushersDeleteConfirmDelete))
                            .accessibilityIdentifier(A11y.settings.registeredPushers.stgBtnRegisteredPushersDelete)
                        }
                        .padding(.vertical)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier(A11y.settings.registeredPushers.stgConRegisteredPushersRow)
                    }
                },
                header: {
                    if loading {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .center)
                    }
                }
            )
        }
        .listStyle(InsetGroupedListStyle())
        .accessibilityIdentifier(A11y.settings.registeredPushers.stgConRegisteredPushersList)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text(L10n.stgTxtRegPushersEmptyTitle)
                .font(.headline)

            Text(L10n.stgTxtRegPushersEmptyMessage)
                .font(.subheadline)
                .foregroundColor(Colors.systemLabelSecondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

#Preview("Loaded") {
    NavigationStack {
        RegisteredPushersView(store: RegisteredPushersDomain.Dummies.store)
    }
}

#Preview("Empty") {
    NavigationStack {
        RegisteredPushersView(
            store: Store(initialState: RegisteredPushersDomain.Dummies.emptyState) {
                RegisteredPushersDomain()
            }
        )
    }
}
