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
import FeatureCardWall
import Perception
import SwiftUI

struct PushNotificationChannelsView: View {
    @Bindable var store: StoreOf<PushNotificationChannelsDomain>

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                SingleElementSectionContainer(
                    header: {
                        Text(L10n.stgTxtNotificationChannelsDescription)
                            .accessibilityIdentifier(A11y.settings.notificationChannels
                                .stgTxtNotificationChannelsDescription)
                            .font(.body)
                    },
                    content: {
                        ForEach(Array(store.channels.enumerated()), id: \.element.id) { index, channel in
                            Toggle(isOn: Binding(
                                get: { channel.value },
                                set: { store.send(.channelToggled(id: channel.id, enabled: $0)) }
                            )) {
                                Label {
                                    Text(channel.name)
                                } icon: {
                                    EmptyView()
                                }
                            }
                            .accessibilityIdentifier(channel.id.accessibilityIdentifier)
                            .modifier(SectionContainerCellModifier(last: index == store.channels.count - 1))
                        }
                    }
                )
                .disabled(store.needsAuthentication)

                // [REQ:gemF_PushNotification:A_27664#2] Entry point to the list of registered pushers/devices.
                SingleElementSectionContainer {
                    Button {
                        store.send(.registeredPushersTapped)
                    } label: {
                        Label {
                            Text(L10n.stgBtnRegPushersOpen)
                        } icon: {
                            Image(systemName: SFSymbolName.ipadLandscapeAndIphone)
                        }
                    }
                    .buttonStyle(.navigation)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(A11y.settings.notificationChannels
                        .stgBtnNotificationChannelsRegisteredPushers)
                }
                .disabled(store.needsAuthentication)
            }

            // Bottom banner
            if store.needsAuthentication {
                HStack {
                    Text(L10n.stgTxtNotificationChannelsBottomBannerMessage)
                        .font(Font.subheadline)
                        .accessibilityIdentifier(A11y.settings.notificationChannels
                            .stgTxtNotificationChannelsBottomBannerMessage)

                    Spacer()

                    Button(
                        action: { store.send(.showCardWall) },
                        label: {
                            Text(L10n.stgBtnNotificationChannelsBottomBannerConnect)
                                .accessibilityIdentifier(A11y.settings.notificationChannels
                                    .stgBtnNotificationChannelsBottomBanner)
                        }
                    )
                    .buttonStyle(.tertiaryFilled)
                    .padding(.leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical)
                .background(Colors.primary100.ignoresSafeArea())
                .topBorder(strokeWith: 0.5, color: Colors.separator)
            }
        }
        .navigationTitle(L10n.stgBtnEditProfileNotifications)
        .navigationBarTitleDisplayMode(.inline)
        .background(Color(.secondarySystemBackground))
        .alert($store.scope(state: \.alert, action: \.alert))
        .navigationDestination(
            item: $store.scope(state: \.destination?.registeredPushers, action: \.destination.registeredPushers)
        ) { store in
            RegisteredPushersView(store: store)
        }
        .fullScreenCover(
            item: $store.scope(state: \.destination?.cardWall, action: \.destination.cardWall)
        ) { store in
            CardWallIntroductionView(store: store)
        }
        .task { await store.send(.task).finish() }
    }
}

#Preview("PushNotificationChannelsView") {
    NavigationStack {
        PushNotificationChannelsView(store: PushNotificationChannelsDomain.Dummies.store)
    }
}
