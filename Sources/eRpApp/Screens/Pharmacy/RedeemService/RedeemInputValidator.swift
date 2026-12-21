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

import Dependencies
import DependenciesMacros
import eRpKit
import eRpResources
import Foundation
import Sharing

public enum Validity: Equatable {
    case valid
    case invalid(String)
}

@DependencyClient
struct RedeemOrderInputValidator {
    var type: @Sendable (RedeemServiceOption?) -> RedeemInputValidator?
}

extension RedeemOrderInputValidator: DependencyKey {
    static let liveValue = Self { option in
        @Shared(.communicationsV3Feature) var communicationsV3Feature

        switch option {
        case .erxTaskRepository, .erxTaskRepositoryAvailable:
            return ErxTaskOrder.Validator(version: communicationsV3Feature ? .v3 : .v1)
        case .noService, .none:
            return nil
        }
    }
}

extension DependencyValues {
    var redeemOrderInputValidator: RedeemOrderInputValidator {
        get { self[RedeemOrderInputValidator.self] }
        set { self[RedeemOrderInputValidator.self] = newValue }
    }
}

extension RedeemOrderInputValidator: TestDependencyKey {
    static let previewValue = Self()
    static let testValue = Self()
}

protocol RedeemInputValidator {
    var service: RedeemServiceOption { get }

    func isValid(name: String?) -> Validity
    func isValid(street: String?) -> Validity
    func isValid(zip: String?) -> Validity
    func isValid(city: String?) -> Validity
    func isValid(hint: String?) -> Validity
    func isValid(text: String?) -> Validity
    func isValid(phone: String?) -> Validity
    func isValid(mail: String?) -> Validity

    func ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
        optionType: RedeemOption,
        phone: String?,
        mail: String?
    ) -> Validity

    func onPremiseOrElseIsNonEmptyContactData( // swiftlint:disable:this function_parameter_count
        optionType: RedeemOption,
        name: String?,
        street: String?,
        zip: String?,
        city: String?,
        phone: String?
    ) -> Bool
}

struct RedeemInputValidatorDependency: DependencyKey {
    // Is initially unimplemented because there is no reasonable default
    static let liveValue: RedeemInputValidator = UnimplementedRedeemInputValidator()
    static let previewValue: RedeemInputValidator = DemoRedeemInputValidator()
}

extension DependencyValues {
    var redeemInputValidator: RedeemInputValidator {
        get { self[RedeemInputValidatorDependency.self] }
        set { self[RedeemInputValidatorDependency.self] = newValue }
    }
}

extension RedeemInputValidator {
    func isValid(address: Address?) -> Validity {
        if isValid(street: address?.street) != .valid {
            return isValid(street: address?.street)
        }
        if isValid(zip: address?.zip) != .valid {
            return isValid(zip: address?.zip)
        }
        if isValid(city: address?.city) != .valid {
            return isValid(city: address?.city)
        }
        return .valid
    }
}

struct DemoRedeemInputValidator: RedeemInputValidator {
    var service: RedeemServiceOption = .erxTaskRepository

    func isValid(name _: String?) -> Validity {
        .valid
    }

    func isValid(street _: String?) -> Validity {
        .valid
    }

    func isValid(zip _: String?) -> Validity {
        .valid
    }

    func isValid(city _: String?) -> Validity {
        .valid
    }

    func isValid(hint _: String?) -> Validity {
        .valid
    }

    func isValid(text _: String?) -> Validity {
        .valid
    }

    func isValid(phone _: String?) -> Validity {
        .valid
    }

    func isValid(mail _: String?) -> Validity {
        .valid
    }

    func ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
        optionType _: RedeemOption,
        phone _: String?,
        mail _: String?
    ) -> Validity {
        .valid
    }

    func onPremiseOrElseIsNonEmptyContactData( // swiftlint:disable:this function_parameter_count
        optionType _: RedeemOption,
        name _: String?,
        street _: String?,
        zip _: String?,
        city _: String?,
        phone _: String?
    ) -> Bool {
        true
    }
}

extension String {
    func countIsLessOrEqual(_ limit: Int) -> Bool {
        count <= limit
    }

    var isValidEmail: Bool {
        let emailRegex = "^[^@\\s]+@([^@\\s.]+\\.)+[^@\\s.]+$"
        return NSPredicate(format: "SELF MATCHES %@", emailRegex).evaluate(with: self)
    }

    var containsOnlyPrintableCharacters: Bool {
        unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0)
                && !CharacterSet.illegalCharacters.contains($0)
        }
    }

    var containsURL: Bool {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return false }
        let range = NSRange(startIndex ..< endIndex, in: self)
        return detector.firstMatch(in: self, options: [], range: range) != nil
    }
}
