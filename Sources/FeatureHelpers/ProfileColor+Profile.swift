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

import eRpKit
import eRpStyleKit
import Foundation

// Bridges the `eRpKit` profile model to the presentation enums in `eRpStyleKit`. This lives here
// because `FeatureHelpers` is the only shared module depending on both — `eRpStyleKit` deliberately
// knows nothing about `eRpKit`.

extension Profile.Color {
    /// The presentation colour pair for this profile colour.
    public var viewModelColor: ProfileColor {
        switch self {
        case .grey: return .grey
        case .yellow: return .yellow
        case .red: return .red
        case .green: return .green
        case .blue: return .blue
        }
    }
}

extension ProfileColor {
    /// The persisted profile colour for this presentation colour.
    public var erxColor: Profile.Color {
        switch self {
        case .grey: return .grey
        case .yellow: return .yellow
        case .red: return .red
        case .green: return .green
        case .blue: return .blue
        }
    }
}
