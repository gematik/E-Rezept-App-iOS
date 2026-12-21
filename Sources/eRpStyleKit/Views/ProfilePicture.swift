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

import eRpResources
import Foundation
import SwiftUI

public enum ProfilePicture: String, CaseIterable {
    case baby
    case boyWithCard
    case developer
    case doctorFemale
    case pharmacist
    case manWithPhone
    case oldDoctor
    case oldMan
    case oldWoman
    case doctorMale
    case pharmacist2
    case wheelchair
    case womanWithPhone
    case none

    public var description: eRpResources.ImageAsset? {
        switch self {
        case .baby:
            return eRpResources.Asset.Profile.baby
        case .boyWithCard:
            return eRpResources.Asset.Profile.boyWithCard
        case .developer:
            return eRpResources.Asset.Profile.developer
        case .doctorFemale:
            return eRpResources.Asset.Profile.doctor
        case .pharmacist:
            return eRpResources.Asset.Profile.doctor2
        case .manWithPhone:
            return eRpResources.Asset.Profile.manWithPhone
        case .oldDoctor:
            return eRpResources.Asset.Profile.oldDoctor
        case .oldMan:
            return eRpResources.Asset.Profile.oldMan
        case .oldWoman:
            return eRpResources.Asset.Profile.oldWoman
        case .doctorMale:
            return eRpResources.Asset.Profile.pharmacist
        case .pharmacist2:
            return eRpResources.Asset.Profile.pharmacist2
        case .wheelchair:
            return eRpResources.Asset.Profile.wheelchair
        case .womanWithPhone:
            return eRpResources.Asset.Profile.womanWithPhone
        case .none:
            return .none
        }
    }

    public var accessibility: StringAsset {
        switch self {
        case .baby:
            return L10n.profileTxtBaby
        case .boyWithCard:
            return L10n.profileTxtBoy
        case .developer:
            return L10n.profileTxtDeveloper
        case .doctorFemale:
            return L10n.profileTxtDoctorW
        case .pharmacist:
            return L10n.profileTxtPharmacist
        case .manWithPhone:
            return L10n.profileTxtMann
        case .oldDoctor:
            return L10n.profileTxtOldDoctor
        case .oldMan:
            return L10n.profileTxtOldMan
        case .oldWoman:
            return L10n.profileTxtOldWoman
        case .doctorMale:
            return L10n.profileTxtDoctor
        case .pharmacist2:
            return L10n.profileTxtPharmacistHandy
        case .wheelchair:
            return L10n.profileTxtBlindMan
        case .womanWithPhone:
            return L10n.profileTxtWoman
        case .none:
            return L10n.profileTxtNone
        }
    }
}
