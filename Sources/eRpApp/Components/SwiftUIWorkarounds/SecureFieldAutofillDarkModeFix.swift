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

/// Workaround for iOS 26.6 regression: the "Automatic Strong Password" autofill cover
/// renders a light background but keeps the dark-mode-resolved (white) text color, leaving the
/// suggested password invisible in dark mode.
/// Recreating the `SecureField` after a bulk insertion (autofill accept or paste into an empty
/// field) dismisses the OS cover view; the recreated field draws its secure dots with correctly
/// resolved dynamic colors. The inserted text is preserved because it lives in the domain's state.
struct SecureFieldAutofillDarkModeFix: ViewModifier {
    @Binding var text: String
    @State private var fieldIdentity = UUID()
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .id(fieldIdentity)
            .onChange(of: text) { oldValue, newValue in
                // Bulk insert only: empty -> multiple characters in a single change.
                guard colorScheme == .dark, oldValue.isEmpty, newValue.count > 1 else { return }
                fieldIdentity = UUID()
            }
    }
}

extension View {
    /// Apply to a `SecureField` with `.textContentType(.newPassword)`, after its styling chain.
    func secureFieldAutofillDarkModeFix(text: Binding<String>) -> some View {
        modifier(SecureFieldAutofillDarkModeFix(text: text))
    }
}
