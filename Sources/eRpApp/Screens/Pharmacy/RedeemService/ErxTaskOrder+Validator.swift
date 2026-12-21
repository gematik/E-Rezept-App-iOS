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
import eRpResources
import Foundation

private protocol ErxTaskOrderInputValidating: RedeemInputValidator {
    func isValidErxTaskOrderInput(
        input: ErxTaskOrder.ErxTaskOrderInput
    ) -> Validity
}

extension ErxTaskOrder {
    struct ErxTaskOrderInput: Equatable {
        let redeemOption: RedeemOption
        let name: String?
        let address: Address?
        let hint: String?
        let text: String?
        let phone: String?
        let mail: String?

        init(redeemOption: RedeemOption,
             name: String?,
             address: Address?,
             hint: String?,
             text: String?,
             phone: String?,
             mail: String?) {
            self.redeemOption = redeemOption
            self.name = name
            self.address = address
            self.hint = hint
            self.text = text
            self.phone = phone
            self.mail = mail
        }
    }

    struct Validator: RedeemInputValidator, Equatable {
        enum Version: Equatable {
            case v1 // swiftlint:disable:this identifier_name
            case v3 // swiftlint:disable:this identifier_name
        }

        let version: Version
        private let validator: any ErxTaskOrderInputValidating

        init(version: Version) {
            self.version = version
            validator = switch version {
            case .v1: ValidatorV1()
            case .v3: ValidatorV3()
            }
        }

        static func ==(lhs: Self, rhs: Self) -> Bool {
            lhs.version == rhs.version
        }

        var service: RedeemServiceOption {
            validator.service
        }

        func isValidErxTaskOrderInput(
            input: ErxTaskOrderInput
        ) -> Validity {
            validator.isValidErxTaskOrderInput(
                input: input
            )
        }

        func isValid(name: String?) -> Validity {
            validator.isValid(name: name)
        }

        func isValid(street: String?) -> Validity {
            validator.isValid(street: street)
        }

        func isValid(zip: String?) -> Validity {
            validator.isValid(zip: zip)
        }

        func isValid(city: String?) -> Validity {
            validator.isValid(city: city)
        }

        func isValid(hint: String?) -> Validity {
            validator.isValid(hint: hint)
        }

        func isValid(text: String?) -> Validity {
            validator.isValid(text: text)
        }

        func isValid(phone: String?) -> Validity {
            validator.isValid(phone: phone)
        }

        func isValid(mail: String?) -> Validity {
            validator.isValid(mail: mail)
        }

        func ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
            optionType: RedeemOption,
            phone: String?,
            mail: String?
        ) -> Validity {
            validator.ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
                optionType: optionType,
                phone: phone,
                mail: mail
            )
        }

        func onPremiseOrElseIsNonEmptyContactData( // swiftlint:disable:this function_parameter_count
            optionType: RedeemOption,
            name: String?,
            street: String?,
            zip: String?,
            city: String?,
            phone: String?
        ) -> Bool {
            validator.onPremiseOrElseIsNonEmptyContactData(
                optionType: optionType,
                name: name,
                street: street,
                zip: zip,
                city: city,
                phone: phone
            )
        }
    }

    /// Input validation for Communication version 1.
    private struct ValidatorV1: ErxTaskOrderInputValidating {
        static let maxHintLength = 500
        static let maxAddressFieldLength = 50
        static let maxPostcodeFieldLength = 50
        static let maxNameLength = 100

        var service: RedeemServiceOption {
            .erxTaskRepository
        }

        func isValidErxTaskOrderInput(
            input: ErxTaskOrderInput
        ) -> Validity {
            let validations = [
                isValid(name: input.name),
                isValid(address: input.address),
                isValid(hint: input.hint),
                isValid(phone: input.phone),
                isValid(mail: input.mail),
                ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
                    optionType: input.redeemOption,
                    phone: input.phone,
                    mail: input.mail
                ),
            ]
            return validations.first { $0 != .valid } ?? .valid
        }

        func isValid(name: String?) -> Validity {
            (name?.countIsLessOrEqual(Self.maxNameLength) ?? true) ? .valid :
                .invalid(L10n.rivTiInvalidName(String(Self.maxNameLength)).text)
        }

        func isValid(street: String?) -> Validity {
            (street?.countIsLessOrEqual(Self.maxAddressFieldLength) ?? true) ? .valid :
                .invalid(L10n.rivTiInvalidStreet(String(Self.maxAddressFieldLength)).text)
        }

        func isValid(zip: String?) -> Validity {
            (zip?.countIsLessOrEqual(Self.maxPostcodeFieldLength) ?? true) ? .valid :
                .invalid(L10n.rivTiInvalidZip(String(Self.maxPostcodeFieldLength)).text)
        }

        func isValid(city: String?) -> Validity {
            (city?.countIsLessOrEqual(Self.maxAddressFieldLength) ?? true) ? .valid :
                .invalid(L10n.rivTiInvalidCity(String(Self.maxAddressFieldLength)).text)
        }

        func isValid(hint: String?) -> Validity {
            (hint?.countIsLessOrEqual(Self.maxHintLength) ?? true) ? .valid :
                .invalid(L10n.rivTiInvalidHint(String(Self.maxHintLength)).text)
        }

        /// Not specified for Communication version 1.
        func isValid(text _: String?) -> Validity {
            .valid
        }

        func isValid(phone: String?) -> Validity {
            guard let phone, !phone.isEmpty else {
                return .valid
            }
            guard phone.starts(with: "00") || phone.starts(with: "+") else {
                return .invalid(L10n.rivTiInvalidPhone.text)
            }

            let types: NSTextCheckingResult.CheckingType = [.phoneNumber]
            guard let detector = try? NSDataDetector(types: types.rawValue) else { return .valid }
            let range = NSRange(phone.startIndex ..< phone.endIndex, in: phone)
            let matches = detector.matches(in: phone, options: [], range: range)
            guard matches.count == 1,
                  let match = matches.first,
                  match.resultType == .phoneNumber,
                  match.phoneNumber != nil else {
                return .invalid(L10n.rivTiInvalidPhone.text)
            }
            return .valid
        }

        func isValid(mail: String?) -> Validity {
            guard let mail, !mail.isEmpty else {
                return .valid
            }
            return mail.isValidEmail ? .valid : .invalid(L10n.rivTiInvalidMail.text)
        }

        func ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
            optionType: RedeemOption,
            phone: String?,
            mail _: String?
        ) -> Validity {
            switch optionType {
            case .onPremise:
                return .valid
            case .delivery, .shipment:
                guard let phone, !phone.isEmpty else {
                    return .invalid(L10n.rivTiInvalidMissingContact.text)
                }
                return .valid
            }
        }

        func onPremiseOrElseIsNonEmptyContactData( // swiftlint:disable:this function_parameter_count
            optionType: RedeemOption,
            name: String?,
            street: String?,
            zip: String?,
            city: String?,
            phone: String?
        ) -> Bool {
            switch optionType {
            case .onPremise:
                return true
            case .shipment, .delivery:
                return isCompleteContactData(name: name, street: street, zip: zip, city: city, phone: phone)
            }
        }

        private func isCompleteContactData(name: String?, street: String?, zip: String?, city: String?,
                                           phone: String?) -> Bool {
            name != nil && street != nil && zip != nil && city != nil && phone != nil
        }
    }

    /// Input validation for Communication version 3.
    private struct ValidatorV3: ErxTaskOrderInputValidating {
        static let maxFirstnameLength = 45
        static let maxLastnameLength = 45
        static let minAddressLength = 3
        static let maxAddressLength = 100
        static let minPostcodeLength = 3
        static let maxPostcodeLength = 10
        static let minCityLength = 2
        static let maxCityLength = 100
        static let maxHintLength = 100
        static let maxTextLength = 800
        static let maxPhoneLength = 32
        static let maxMailLength = 70

        var service: RedeemServiceOption {
            .erxTaskRepository
        }

        func isValidErxTaskOrderInput(
            input: ErxTaskOrderInput
        ) -> Validity {
            let validations = [
                isValid(name: input.name),
                isValidRequiredName(input.name, for: input.redeemOption),
                isValidRequiredAddress(input.address, for: input.redeemOption),
                isValid(address: input.address),
                isValid(hint: input.hint),
                isValid(text: input.text),
                isValid(phone: input.phone),
                isValid(mail: input.mail),
            ]
            return validations.first { $0 != .valid } ?? .valid
        }

        func isValid(name: String?) -> Validity {
            guard name?.containsOnlyPrintableCharacters ?? true else {
                return .invalid(L10n.rivTiInvalidCharacters.text)
            }

            let nameParts = ErxTaskOrder.Payload.nameParts(from: name)
            guard nameParts.firstname.countIsLessOrEqual(Self.maxFirstnameLength) else {
                return .invalid(L10n.rivTiInvalidFirstname(String(Self.maxFirstnameLength)).text)
            }
            guard nameParts.lastname.countIsLessOrEqual(Self.maxLastnameLength) else {
                return .invalid(L10n.rivTiInvalidLastname(String(Self.maxLastnameLength)).text)
            }
            return .valid
        }

        func isValid(street: String?) -> Validity {
            isValidTextField(
                street,
                minLength: Self.minAddressLength,
                maxLength: Self.maxAddressLength,
                lengthError: L10n.rivTiInvalidStreetV3(
                    String(Self.minAddressLength),
                    String(Self.maxAddressLength)
                ).text
            )
        }

        func isValid(zip: String?) -> Validity {
            isValidTextField(
                zip,
                minLength: Self.minPostcodeLength,
                maxLength: Self.maxPostcodeLength,
                lengthError: L10n.rivTiInvalidZipV3(
                    String(Self.minPostcodeLength),
                    String(Self.maxPostcodeLength)
                ).text
            )
        }

        func isValid(city: String?) -> Validity {
            isValidTextField(
                city,
                minLength: Self.minCityLength,
                maxLength: Self.maxCityLength,
                lengthError: L10n.rivTiInvalidCityV3(
                    String(Self.minCityLength),
                    String(Self.maxCityLength)
                ).text
            )
        }

        func isValid(hint: String?) -> Validity {
            guard hint?.countIsLessOrEqual(Self.maxHintLength) ?? true else {
                return .invalid(L10n.rivTiInvalidHint(String(Self.maxHintLength)).text)
            }
            guard hint?.containsOnlyPrintableCharacters ?? true else {
                return .invalid(L10n.rivTiInvalidCharacters.text)
            }
            return .valid
        }

        func isValid(text: String?) -> Validity {
            guard let text else {
                return .valid
            }
            guard text.containsOnlyPrintableCharacters else {
                return .invalid(L10n.rivTiInvalidCharacters.text)
            }
            guard text.countIsLessOrEqual(Self.maxTextLength), !text.containsURL else {
                return .invalid(L10n.rivTiInvalidTextV3(String(Self.maxTextLength)).text)
            }
            return .valid
        }

        func isValid(phone: String?) -> Validity {
            guard let phone,
                  !phone.isEmpty,
                  phone.countIsLessOrEqual(Self.maxPhoneLength),
                  phone.range(of: #"^(\+|00)[0-9]+$"#, options: .regularExpression) != nil else {
                return .invalid(L10n.rivTiInvalidPhone.text)
            }
            return .valid
        }

        func isValid(mail: String?) -> Validity {
            guard let mail, !mail.isEmpty else {
                return .valid
            }
            guard mail.countIsLessOrEqual(Self.maxMailLength),
                  mail.containsOnlyPrintableCharacters,
                  mail.isValidEmail else {
                return .invalid(L10n.rivTiInvalidMail.text)
            }
            return .valid
        }

        func ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
            optionType _: RedeemOption,
            phone: String?,
            mail _: String?
        ) -> Validity {
            isValid(phone: phone)
        }

        func onPremiseOrElseIsNonEmptyContactData( // swiftlint:disable:this function_parameter_count
            optionType: RedeemOption,
            name: String?,
            street: String?,
            zip: String?,
            city: String?,
            phone: String?
        ) -> Bool {
            guard phone?.isEmpty == false else {
                return false
            }
            switch optionType {
            case .onPremise:
                return true
            case .shipment, .delivery:
                return name?.isEmpty == false && street?.isEmpty == false && zip?.isEmpty == false &&
                    city?.isEmpty == false
            }
        }

        private func isValidRequiredName(_ name: String?, for optionType: RedeemOption) -> Validity {
            guard optionType != .onPremise else {
                return .valid
            }
            let parts = ErxTaskOrder.Payload.nameParts(from: name)
            return parts.firstname.isEmpty || parts.lastname.isEmpty ?
                .invalid(L10n.rivTiInvalidMissingNameV3.text) : .valid
        }

        private func isValidRequiredAddress(_ address: Address?, for optionType: RedeemOption) -> Validity {
            guard optionType != .onPremise else {
                return .valid
            }
            guard address?.street?.isEmpty == false,
                  address?.zip?.isEmpty == false,
                  address?.city?.isEmpty == false else {
                return .invalid(L10n.rivTiInvalidMissingAddressV3.text)
            }
            return .valid
        }

        private func isValidTextField(
            _ value: String?,
            minLength: Int,
            maxLength: Int,
            lengthError: String
        ) -> Validity {
            guard let value else {
                return .valid
            }
            guard value.containsOnlyPrintableCharacters else {
                return .invalid(L10n.rivTiInvalidCharacters.text)
            }
            return (minLength ... maxLength).contains(value.count) ? .valid : .invalid(lengthError)
        }
    }
}
