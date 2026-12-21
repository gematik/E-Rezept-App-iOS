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

// [REQ:BSI-eRp-ePA:O.Pass_3#2] View for changing the user password
struct CreatePasswordView: View {
    @Bindable var store: StoreOf<CreatePasswordDomain>

    var updatePassword: Bool {
        store.mode == .update
    }

    var body: some View {
        ScrollView {
            if updatePassword {
                SingleElementSectionContainer(
                    header: {
                        HStack {
                            Text(L10n.cpwTxtSectionUpdateTitle)
                                .font(.headline)
                                .foregroundColor(Colors.systemLabel)
                                .accessibilityIdentifier(A11y.settings.createPassword.cpwTxtSectionUpdateTitle)
                                .accessibilityAddTraits(.isHeader)
                                .padding([.top])
                                .padding(.bottom, 8)
                            Spacer()
                        }
                    },
                    footer: {
                        if store.showOriginalPasswordWrong {
                            VStack(alignment: .leading) {
                                Text(L10n.cpwTxtCurrentPasswordWrong)
                                    .foregroundColor(Colors.red700)
                                    .font(.footnote)
                                    .accessibilityIdentifier(A11y.settings.createPassword
                                        .cpwTxtCurrentPasswordWrong)
                            }
                        } else {
                            EmptyView()
                        }

                    },
                    content: {
                        SecureField(text: $store.password) {
                            Text(L10n.cpwInpCurrentPasswordPlaceholder)
                                .foregroundColor(Colors.systemLabelSecondary)
                        }
                        .textContentType(.password)
                        .onSubmit { store.send(.enterButtonTapped) }
                        .accessibility(identifier: A11y.settings.createPassword.cpwInpCurrentPassword)
                        .padding()
                    }
                )
            }

            // This TextField is mandatory to support password autofill from iCloud Keychain, applying  `.hidden()`
            // lets iOS no longer detect it.
            TextField("", text: .constant("E-Rezept App – \(UIDevice.current.name)"))
                .textContentType(.username)
                .frame(width: 1, height: 1, alignment: .leading)
                .opacity(0.01)
                .accessibility(hidden: true)

            SingleElementSectionContainer(
                header: {
                    HStack {
                        Text(L10n.cpwTxtSectionTitle)
                            .font(.headline)
                            .foregroundColor(Colors.systemLabel)
                            .accessibilityIdentifier(A11y.settings.createPassword.cpwTxtSectionTitle)
                            .accessibilityAddTraits(.isHeader)
                            .padding([.top])
                            .padding(.bottom, 8)
                        Spacer()
                    }
                },
                footer: {
                    VStack(spacing: 8) {
                        FootnoteView(
                            text: L10n.cpwTxtPasswordRecommendation,
                            a11y: A11y.settings.createPassword.cpwTxtPasswordRecommendation
                        )

                        // [REQ:BSI-eRp-ePA:O.Pass_2#4] Password strength view within settings.
                        PasswordStrengthView(strength: store.passwordStrength)
                            .accessibility(identifier: A11y.settings.createPassword.cpwTxtPasswordStrength)
                    }
                },
                content: {
                    VStack {
                        SecureField(
                            text: $store.passwordA
                        ) {
                            Text(L10n.cpwInpPasswordAPlaceholder)
                                .foregroundColor(Colors.systemLabelSecondary)
                        }
                        .textContentType(.newPassword)
                        // work around modifier for ios 26 dark mode; could become unnecessary in future
                        .secureFieldAutofillDarkModeFix(text: $store.passwordA)
                        .onSubmit { store.send(.enterButtonTapped) }
                        .padding()
                        .accessibility(identifier: A11y.settings.createPassword.cpwInpPasswordA)
                    }
                }
            )

            SingleElementSectionContainer {
                SecureField(
                    text: $store.passwordB
                ) {
                    Text(L10n.cpwInpPasswordBPlaceholder)
                        .foregroundColor(Colors.systemLabelSecondary)
                }
                .textContentType(.newPassword)
                // work around modifier for ios 26 dark mode; could become unnecessary in future
                .secureFieldAutofillDarkModeFix(text: $store.passwordB)
                .onSubmit { store.send(.saveButtonTapped) }
                .padding()
                .accessibilityLabel(L10n.cpwTxtPasswordBAccessibility)
                .accessibility(identifier: A11y.settings.createPassword.cpwInpPasswordB)
            }

            errorFooter()
                .accessibilityIdentifier(A11y.settings.createPassword.cpwTxtPasswordStrengthErrorFooter)
            saveButtonAndError()
                .padding(.vertical)
        }
        .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
        .navigationTitle(updatePassword ? L10n.cpwTxtUpdateTitle : L10n.cpwTxtTitle)
    }

    @ViewBuilder private func errorFooter() -> some View {
        if let error = store.passwordErrorMessage {
            Text(error)
                .foregroundColor(Colors.red700)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .transformEffect(.init(translationX: 0, y: -16))
        }
    }

    private func saveButtonAndError() -> some View {
        Button {
            UIApplication.shared.dismissKeyboard()
            store.send(.saveButtonTapped)
        } label: {
            Label(updatePassword ? L10n.cpwBtnChange : L10n.cpwBtnSave)
        }
        .buttonStyle(.primary(isEnabled: store.hasValidPasswordEntries))
        .accessibilityIdentifier(
            updatePassword ?
                A11y.settings.createPassword.cpwBtnUpdate :
                A11y.settings.createPassword.cpwBtnSave
        )
    }
}

struct CreatePasswordView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            CreatePasswordView(store: CreatePasswordDomain.Dummies.store)
        }
    }
}
