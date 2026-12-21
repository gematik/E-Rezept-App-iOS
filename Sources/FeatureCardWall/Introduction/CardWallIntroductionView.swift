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

import CasePaths
import Combine
import ComposableArchitecture
import eRpKit
import eRpResources
import eRpStyleKit
import SwiftUI

public struct CardWallIntroductionView: View {
    @Bindable var store: StoreOf<CardWallIntroductionDomain>

    public init(store: StoreOf<CardWallIntroductionDomain>) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack {
                    VStack(alignment: .center, spacing: 0) {
                        Image(asset: Asset.CardWall.scanningCard)
                            .clipShape(Circle())
                            .accessibilityLabel(L10n.cdwTxtIntroImageDescription)

                        Text(L10n.cdwTxtIntroHeaderTop)
                            .font(Font.largeTitle.weight(.bold))
                            .foregroundColor(Colors.systemLabel)
                            .padding(.bottom, 8)
                            .accessibilityAddTraits(.isHeader)

                        Text(L10n.cdwTxtIntroSubheader)
                            .font(.subheadline)
                            .foregroundColor(Colors.systemLabelSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)

                        VStack(spacing: 0) {
                            if store.hasEgkAlternative {
                                Button(action: {
                                    store.send(.advance)
                                }, label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(L10n.cdwBtnIntroNfc)
                                                .font(Font.body.weight(.medium))
                                                .foregroundColor(!store.isNFCReady ? Colors.disabled : Colors
                                                    .systemLabel)
                                                .accessibilityIdentifier(A11y.cardWall.intro.cdwBtnIntroAdvance)

                                            Text(!store.isNFCReady ? L10n.cdwBtnSubintroNonfc : L10n.cdwBtnSubintroNfc)
                                                .font(.subheadline)
                                                .foregroundColor(Colors.systemLabelSecondary)
                                        }
                                        .multilineTextAlignment(.leading)

                                        Spacer(minLength: 8)
                                        Image(systemName: SFSymbolName.rightDisclosureIndicator)
                                            .font(Font.headline.weight(.semibold))
                                            .foregroundColor(store.isNFCReady ? Colors.primary : Colors
                                                .systemLabelTertiary)
                                            .padding(8)
                                    }
                                    .padding()
                                })
                                .buttonStyle(DefaultButtonStyle())
                                .background(Colors.systemBackgroundTertiary)
                                .border(Colors.separator, width: 0.5, cornerRadius: 16)
                                .padding(.bottom)
                                .disabled(!store.isNFCReady)
                            }

                            if let entry = store.entry {
                                ZStack(alignment: .center) {
                                    Button(action: {
                                        store.send(.directExtAuthTapped)
                                    }, label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(L10n.cdwBtnIntroExtauth)
                                                    .font(Font.body.weight(.medium))
                                                    .foregroundColor(Colors.systemLabel)
                                                    .multilineTextAlignment(.leading)
                                                    .accessibilityIdentifier(A11y.cardWall.intro
                                                        .cdwBtnIntroDirectGid)

                                                Text("\(L10n.cdwBtnIntroDirectExtauth.text) \(entry.name)")
                                                    .font(.subheadline)
                                                    .foregroundColor(Colors.systemLabelSecondary)
                                            }
                                            .multilineTextAlignment(.leading)

                                            Spacer(minLength: 8)
                                            Image(systemName: SFSymbolName.rightDisclosureIndicator)
                                                .font(Font.headline.weight(.semibold))
                                                .foregroundColor(Colors.systemLabelSecondary)
                                                .padding(8)
                                        }.padding()
                                    })
                                    .buttonStyle(DefaultButtonStyle())
                                    .background(Colors.systemBackgroundTertiary)
                                    .border(store.hasEgkAlternative ? Colors.primary : Colors.separator,
                                            width: store.hasEgkAlternative ? 2.0 : 0.5,
                                            cornerRadius: 16)
                                    .overlay(alignment: .topLeading) {
                                        if store.hasEgkAlternative {
                                            RecommendedBadge()
                                                .padding(.leading, 16)
                                                .offset(y: -10)
                                        }
                                    }
                                    .accessibilityLabel(
                                        Text(store.hasEgkAlternative ? "\(L10n.cdwBtnIntroRecommendation.text). " : "")
                                            + Text(L10n.cdwBtnIntroExtauth)
                                            + Text(", ")
                                            + Text("\(L10n.cdwBtnIntroDirectExtauth.text) \(entry.name)")
                                    )
                                    .padding(.bottom)
                                    .opacity(store.loading ? 0.4 : 1)

                                    if store.loading {
                                        ProgressView()
                                            .progressViewStyle(.circular)
                                            .padding(.bottom)
                                    }
                                }
                            } else {
                                // [REQ:BSI-eRp-ePA:O.Auth_4#2] Button the user may use to start login via gID
                                Button(action: {
                                    store.send(.extAuthTapped)
                                }, label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(L10n.cdwBtnIntroExtauth)
                                                .font(Font.body.weight(.medium))
                                                .foregroundColor(Colors.systemLabel)
                                                .multilineTextAlignment(.leading)
                                                .accessibilityIdentifier(A11y.cardWall.intro.cdwBtnIntroLater)

                                            Text(L10n.cdwBtnIntroExtauthDescription)
                                                .font(.subheadline)
                                                .foregroundColor(Colors.systemLabelSecondary)
                                        }
                                        .multilineTextAlignment(.leading)

                                        Spacer(minLength: 8)
                                        Image(systemName: SFSymbolName.rightDisclosureIndicator)
                                            .font(Font.headline.weight(.semibold))
                                            .foregroundColor(Colors.systemLabelSecondary)
                                            .padding(8)
                                    }
                                    .padding()
                                })
                                .buttonStyle(DefaultButtonStyle())
                                .background(Colors.systemBackgroundTertiary)
                                .border(store.hasEgkAlternative ? Colors.primary : Colors.separator,
                                        width: store.hasEgkAlternative ? 2.0 : 0.5,
                                        cornerRadius: 16)
                                .overlay(alignment: .topLeading) {
                                    if store.hasEgkAlternative {
                                        RecommendedBadge()
                                            .padding(.leading, 16)
                                            .offset(y: -9)
                                    }
                                }
                                .accessibilityLabel(
                                    Text(store.hasEgkAlternative ? "\(L10n.cdwBtnIntroRecommendation.text). " : "")
                                        + Text(L10n.cdwBtnIntroExtauth)
                                        + Text(", ")
                                        + Text(L10n.cdwBtnIntroExtauthDescription)
                                )
                            }
                        }
                        .padding()
                    }

                    if !store.hasEgkAlternative {
                        Spacer()
                    } else {
                        VStack(alignment: .leading) {
                            Text(L10n.cdwTxtIntroFootnote)
                                .font(.subheadline)
                                .foregroundColor(Colors.systemLabelSecondary)
                                .padding([.leading, .trailing])

                            Button(action: {
                                store.send(.egkButtonTapped)
                            }, label: {
                                Label(L10n.cdwBtnIntroFootnote, systemImage: SFSymbolName.arrowForward)
                            })
                            .buttonStyle(.tertiary)
                            .labelStyle(.trailingIcon)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding()
                            .foregroundColor(Colors.primary)
                            .accessibility(identifier: A11y.cardWall.intro.cdwBtnIntroMore)
                            .fullScreenCover(
                                item: $store.scope(state: \.destination?.egk, action: \.destination.egk),
                                onDismiss: {
                                    store.send(.resetNavigation)
                                },
                                content: { store in
                                    NavigationStack {
                                        OrderHealthCardListView(store: store)
                                    }
                                    .tint(Colors.primary700)
                                    .navigationViewStyle(StackNavigationViewStyle())
                                }
                            )
                        }
                    }
                }
            }
            .navigationBarItems(
                trailing: Button {
                    store.send(.delegate(.close))
                } label: {
                    Text(L10n.navCancel)
                }
                .accessibility(identifier: A11y.cardWall.intro.cdwBtnIntroCancel)
                .accessibility(label: Text(L10n.cdwBtnIntroCancelLabel))
            )
            .navigationDestination(
                item: $store.scope(state: \.destination?.can, action: \.destination.can)
            ) { store in
                CardWallCANView(store: store)
            }
            .navigationDestination(
                item: $store.scope(state: \.destination?.extAuth, action: \.destination.extAuth)
            ) { store in
                CardWallExtAuthSelectionView(store: store)
            }
        }
        .task {
            await store.send(.task).finish()
        }
        .confirmationDialog($store.scope(state: \.destination?.contactSheet, action: \.destination.contactSheet))
        .alert($store.scope(state: \.destination?.alert?.alert, action: \.destination.alert))
        .tint(Colors.primary700)
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

private struct RecommendedBadge: View {
    var body: some View {
        Text(L10n.cdwBtnIntroRecommendation)
            .font(.subheadline.bold())
            .foregroundColor(Colors.primary)
            .padding(.horizontal, 4)
            .background(Colors.primary100, in: RoundedRectangle(cornerRadius: 4))
            .accessibilityHidden(true)
    }
}

struct IntroductionView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            CardWallIntroductionView(
                store: CardWallIntroductionDomain.Dummies.store
            )
        }
    }
}
