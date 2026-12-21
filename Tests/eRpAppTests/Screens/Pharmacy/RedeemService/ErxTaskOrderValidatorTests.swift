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
@testable import eRpFeatures
import eRpKit
import eRpResources
import Foundation
import Nimble
import Sharing
import XCTest

final class ErxTaskOrderValidatorTests: XCTestCase {
    func testValidatorSelectionFollowsCommunicationVersionFeature() {
        withDependencies {
            $0.defaultAppStorage = UserDefaults(suiteName: #function + UUID().uuidString)!
        } operation: {
            @Shared(.communicationsV3Feature) var communicationsV3Feature

            $communicationsV3Feature.withLock { $0 = false }
            let validatorV1 = RedeemOrderInputValidator.liveValue.type(.erxTaskRepository) as? ErxTaskOrder.Validator
            expect(validatorV1?.version) == .v1

            $communicationsV3Feature.withLock { $0 = true }
            let validatorV3 = RedeemOrderInputValidator.liveValue.type(.erxTaskRepository) as? ErxTaskOrder.Validator
            expect(validatorV3?.version) == .v3
        }
    }

    func testValidatorFailsWhenShipmentAndPhoneIsNil() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        let result = sut.ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
            optionType: .shipment,
            phone: nil,
            mail: nil
        )

        expect(result) == .invalid(L10n.rivTiInvalidMissingContact.text)
    }

    func testValidatorSucceedsWhenDeliveryAndPhoneIsValid() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        let result = sut.ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
            optionType: .delivery,
            phone: "1234567",
            mail: nil
        )

        expect(result) == .valid
    }

    func testValidatorFailsWhenDeliveryAndPhoneIsNil() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        let result = sut.ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
            optionType: .delivery,
            phone: nil,
            mail: nil
        )

        expect(result) == .invalid(L10n.rivTiInvalidMissingContact.text)
    }

    func testValidatorSucceedsWhenDeliveryAndPhoneIsInvalid() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        let result = sut.ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
            optionType: .delivery,
            phone: "123",
            mail: nil
        )

        expect(result) == .valid
    }

    func testValidatorSucceedsWhenOnPremiseAndPhoneIsNil() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        let result = sut.ifDeliveryOrShipmentThenIsNonEmptyPhoneOrNonEmptyMail(
            optionType: .onPremise,
            phone: nil,
            mail: nil
        )

        expect(result) == .valid
    }

    func testValidatorFailsWhenNumberIsInvalid() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        expect(sut.isValid(phone: "1")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "12")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "123")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "1234")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "12345")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "123456")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "1C234567")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "ABCDEFGH")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "++1234567")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "123.456.7")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: " 0049  030  345  566  890 ")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "1234567")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "123.4567")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "-1234567")) == .invalid(L10n.rivTiInvalidPhone.text)
    }

    func testPhoneValidatorSucceedsWhenNumberIsValid() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        expect(sut.isValid(phone: "+1234567")) == .valid
        expect(sut.isValid(phone: "0001234567")) == .valid
        expect(sut.isValid(phone: "0030 345 567 890")) == .valid
        expect(sut.isValid(phone: "0030-345-567-890")) == .valid
        expect(sut.isValid(phone: "0049-030 345 567 890")) == .valid
        expect(sut.isValid(phone: "0049  030 345 566 890 ")) == .valid
    }

    func testNameValidatorSucceeds() {
        let sut = ErxTaskOrder.Validator(version: .v1)
        expect(sut.isValid(name: nil)) == .valid
        expect(sut.isValid(name: "")) == .valid
        expect(sut.isValid(name: "1234567")) == .valid
        expect(sut.isValid(name: "Mr. Super Dooper Sonderzeichen §!\"%&()=),.")) == .valid
        expect(sut.isValid(name: "Mr. Super Dooper too long name to be a real")) == .valid
    }

    func testNameValidatorFails() {
        let sut = ErxTaskOrder.Validator(version: .v1)
        expect(
            sut.isValid(
                name: "Mr. and Mrs. Super Dooper way tooooooo long name to be a true with more than 100 characters. That is invalid." // swiftlint:disable:this line_length
            )
        ) == .invalid(L10n.rivTiInvalidName(String(100)).text)
    }

    func testNamePartsSplitsAtFirstSpace() {
        let parts = ErxTaskOrder.Payload.nameParts(from: "Ingrid Erbprinzessin von und zu der Schimmelpfennig")
        expect(parts.firstname) == "Ingrid"
        expect(parts.lastname) == "Erbprinzessin von und zu der Schimmelpfennig"
    }

    func testNamePartsTreatsSingleWordAsLastname() {
        expect(ErxTaskOrder.Payload.nameParts(from: "Mustermann").firstname).to(beEmpty())
        expect(ErxTaskOrder.Payload.nameParts(from: "Mustermann").lastname) == "Mustermann"
    }

    func testNamePartsWithoutNameAreEmpty() {
        expect(ErxTaskOrder.Payload.nameParts(from: nil).firstname).to(beEmpty())
        expect(ErxTaskOrder.Payload.nameParts(from: nil).lastname).to(beEmpty())
        expect(ErxTaskOrder.Payload.nameParts(from: "").firstname).to(beEmpty())
        expect(ErxTaskOrder.Payload.nameParts(from: "").lastname).to(beEmpty())
    }

    func testNamePartsTrimSurroundingWhitespace() {
        let parts = ErxTaskOrder.Payload.nameParts(from: " Anna  Maria Müller ")
        expect(parts.firstname) == "Anna"
        expect(parts.lastname) == "Maria Müller"
    }

    func testNameValidatorForVersion3Succeeds() {
        let sut = ErxTaskOrder.Validator(version: .v3)

        expect(sut.isValid(name: nil)) == .valid
        expect(sut.isValid(name: "")) == .valid
        expect(sut.isValid(name: "Ingrid Meyer")) == .valid
        expect(sut.isValid(name: "Anna Maria Müller-Lüdenscheidt")) == .valid
    }

    func testNameValidatorForVersion3FailsWhenLastnameExceedsLimit() {
        let sut = ErxTaskOrder.Validator(version: .v3)

        // 73 characters — below the combined limit of version 1, above the version 3 limit for a single field
        let name = "Ingrid Erbprinzessin von und zu der Schimmelpfennig-Hammerschmidt Federmannssohn"
        expect(ErxTaskOrder.Validator(version: .v1).isValid(name: name)) == .valid
        expect(sut.isValid(name: name)) ==
            .invalid(L10n.rivTiInvalidLastname(String(45)).text)
    }

    func testNameValidatorForVersion3FailsWhenFirstnameExceedsLimit() {
        let sut = ErxTaskOrder.Validator(version: .v3)

        let name = String(repeating: "a", count: 45 + 1) + " Meyer"
        expect(sut.isValid(name: name)) ==
            .invalid(L10n.rivTiInvalidFirstname(String(45)).text)
    }

    func testVersion3RequiresNameAndAddressForDelivery() {
        let sut = ErxTaskOrder.Validator(version: .v3)
        let validAddress = Address(street: "Musterstraße 1", zip: "12345", city: "Berlin")

        expect(sut.isValidErxTaskOrderInput(
            input: .init(
                redeemOption: .delivery,
                name: nil,
                address: validAddress,
                hint: nil,
                text: nil,
                phone: "+491234567",
                mail: nil
            )
        )) == .invalid(L10n.rivTiInvalidMissingNameV3.text)
        expect(sut.isValidErxTaskOrderInput(
            input: .init(
                redeemOption: .delivery,
                name: "Erika Mustermann",
                address: nil,
                hint: nil,
                text: nil,
                phone: "+491234567",
                mail: nil
            )
        )) == .invalid(L10n.rivTiInvalidMissingAddressV3.text)
    }

    func testVersion3RequiresPhoneForEveryOrderType() {
        let sut = ErxTaskOrder.Validator(version: .v3)

        expect(sut.isValidErxTaskOrderInput(
            input: .init(
                redeemOption: .onPremise,
                name: nil,
                address: nil,
                hint: nil,
                text: nil,
                phone: nil,
                mail: nil
            )
        )) == .invalid(L10n.rivTiInvalidPhone.text)
    }

    func testVersion3AcceptsCompleteOrders() {
        let sut = ErxTaskOrder.Validator(version: .v3)

        expect(sut.isValidErxTaskOrderInput(
            input: .init(
                redeemOption: .shipment,
                name: "Erika Mustermann",
                address: Address(street: "Musterstraße 1", zip: "12345", city: "Berlin"),
                hint: "Bitte klingeln",
                text: nil,
                phone: "+491234567",
                mail: "erika@example.de"
            )
        )) == .valid
    }

    func testVersion3PhoneValidatorEnforcesSchema() {
        let sut = ErxTaskOrder.Validator(version: .v3)
        let maximumLengthPhone = "+" + String(repeating: "1", count: 32 - 1)

        expect(sut.isValid(phone: "+491234567")) == .valid
        expect(sut.isValid(phone: "00491234567")) == .valid
        expect(sut.isValid(phone: maximumLengthPhone)) == .valid
        expect(sut.isValid(phone: nil)) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "+49 1234567")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: "0049-1234567")) == .invalid(L10n.rivTiInvalidPhone.text)
        expect(sut.isValid(phone: maximumLengthPhone + "1")) ==
            .invalid(L10n.rivTiInvalidPhone.text)
    }

    func testVersion3AddressValidatorEnforcesSchemaLengths() {
        let sut = ErxTaskOrder.Validator(version: .v3)

        expect(sut.isValid(street: "Ab")) == .invalid(L10n.rivTiInvalidStreetV3(
            String(3),
            String(100)
        ).text)
        expect(sut.isValid(street: String(repeating: "a", count: 100))) == .valid
        expect(sut.isValid(street: String(repeating: "a", count: 101))) == .invalid(
            L10n.rivTiInvalidStreetV3(
                String(3),
                String(100)
            ).text
        )
        expect(sut.isValid(zip: "12")) == .invalid(L10n.rivTiInvalidZipV3(
            String(3),
            String(10)
        ).text)
        expect(sut.isValid(zip: "1234567890")) == .valid
        expect(sut.isValid(zip: "12345678901")) == .invalid(L10n.rivTiInvalidZipV3(
            String(3),
            String(10)
        ).text)
        expect(sut.isValid(city: "B")) == .invalid(L10n.rivTiInvalidCityV3(
            String(2),
            String(100)
        ).text)
        expect(sut.isValid(city: String(repeating: "a", count: 100))) == .valid
        expect(sut.isValid(city: String(repeating: "a", count: 101))) == .invalid(
            L10n.rivTiInvalidCityV3(
                String(2),
                String(100)
            ).text
        )
    }

    func testVersion3OptionalFieldsEnforceSchema() {
        let sut = ErxTaskOrder.Validator(version: .v3)

        expect(sut.isValid(hint: String(repeating: "a", count: 100))) == .valid
        expect(sut.isValid(hint: String(repeating: "a", count: 101))) ==
            .invalid(L10n.rivTiInvalidHint(String(100)).text)
        expect(sut.isValid(mail: nil)) == .valid
        expect(sut.isValid(mail: "")) == .valid
        expect(sut.isValid(mail: String(repeating: "a", count: 59) + "@example.de")) == .valid
        expect(sut.isValid(mail: String(repeating: "a", count: 60) + "@example.de")) ==
            .invalid(L10n.rivTiInvalidMail.text)
    }

    func testVersion3RejectsNonPrintableCharactersAndURLsInText() {
        let sut = ErxTaskOrder.Validator(version: .v3)

        expect(sut.isValid(name: "Erika\nMustermann")) ==
            .invalid(L10n.rivTiInvalidCharacters.text)
        expect(sut.isValid(street: "Muster\tstraße")) ==
            .invalid(L10n.rivTiInvalidCharacters.text)
        expect(sut.isValid(hint: "Bitte\nklingeln")) ==
            .invalid(L10n.rivTiInvalidCharacters.text)
        expect(sut.isValid(text: String(repeating: "a", count: 800))) == .valid
        expect(sut.isValid(text: String(repeating: "a", count: 801))) ==
            .invalid(L10n.rivTiInvalidTextV3(String(800)).text)
        expect(sut.isValid(text: "Details unter https://example.de")) ==
            .invalid(L10n.rivTiInvalidTextV3(String(800)).text)
    }

    func testVersion3PayloadSplitsTheNameIntoBothFields() {
        let order = OrderRequest(
            redeemType: .onPremise,
            name: "Ingrid Meyer",
            flowType: "160",
            hint: "Bitte klingeln",
            text: "Freitext",
            taskID: "task_id_1",
            accessCode: "access_code_1"
        )

        let payload = withDependencies {
            $0.uuid = .incrementing
        } operation: {
            order.asErxTaskOrderPayloadV3()
        }

        expect(payload.firstname) == "Ingrid"
        expect(payload.lastname) == "Meyer"
        expect(payload.hint) == "Bitte klingeln"
        expect(payload.text) == "Freitext"
    }

    func testHintValidatorWithFails() {
        let sut = ErxTaskOrder.Validator(version: .v1)
        expect(sut.isValid(
            hint: "The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!.." // swiftlint:disable:this line_length
        )).to(equal(.valid))
        expect(sut.isValid(
            hint: "The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. The hint cannot be longer than 500 characters. That is now the same as using the AVS service, yay!. Too long." // swiftlint:disable:this line_length
        )) == .invalid(L10n.rivTiInvalidHint(String(500)).text)
    }

    func testHintValidatorWithSuccess() {
        let sut = ErxTaskOrder.Validator(version: .v1)
        expect(sut.isValid(hint: nil)) == .valid
        expect(sut.isValid(hint: "")) == .valid
        expect(sut.isValid(
            hint: "This is only a short hint within the range allowed!"
        )) == .valid
    }

    func testMailValidatorFails() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        expect(sut.isValid(mail: "1")) == .invalid(L10n.rivTiInvalidMail.text)
        expect(sut.isValid(mail: "@")) == .invalid(L10n.rivTiInvalidMail.text)
        expect(sut.isValid(mail: "mail@gematik")) == .invalid(L10n.rivTiInvalidMail.text)
        expect(sut.isValid(mail: "mail@gematik.")) == .invalid(L10n.rivTiInvalidMail.text)
        expect(sut.isValid(mail: "gematik.de")) == .invalid(L10n.rivTiInvalidMail.text)
        expect(sut.isValid(mail: "@gematik.de")) == .invalid(L10n.rivTiInvalidMail.text)
        expect(sut.isValid(mail: "mail@gematik..de")) == .invalid(L10n.rivTiInvalidMail.text)
        expect(sut.isValid(mail: "mail@subdomain@gematik.de")) == .invalid(L10n.rivTiInvalidMail.text)
        expect(sut.isValid(mail: "mail@@gematik.de")) == .invalid(L10n.rivTiInvalidMail.text)
    }

    func testMailValidatorSucceeds() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        expect(sut.isValid(mail: "mail@gematik.de")) == .valid
        expect(sut.isValid(mail: "1@def.g")) == .valid
        expect(sut.isValid(mail: "abc@def.g.j")) == .valid
        expect(sut.isValid(mail: "mail@subdomain.gematik.de")) == .valid
        expect(sut.isValid(mail: "1-2-3.4a@a.c")) == .valid
        expect(sut.isValid(mail: "mail_with_longer.Name.AndDots@gematik.denkbar")) == .valid
    }

    func testAddressValidatorSucceeds() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        expect(sut.isValid(address: nil)) == .valid
        expect(sut.isValid(address: Address(street: nil, zip: nil, city: nil))) == .valid
        expect(sut.isValid(address: Address(street: "", zip: "", city: ""))) == .valid
        expect(sut.isValid(address: Address(street: "Unter den Linden 17", zip: "", city: nil))) == .valid
        expect(sut.isValid(address: Address(street: "Street 16", zip: nil, city: "Berlin"))) == .valid
        expect(sut.isValid(address: Address(street: "Street", zip: "PLZ", city: "Stadt"))) == .valid
        expect(sut.isValid(address: Address(street: nil, zip: "PLZ", city: "Stadt"))) == .valid
    }

    func testAddressValidatorFails() {
        let sut = ErxTaskOrder.Validator(version: .v1)

        expect(
            sut.isValid(address:
                Address(street: "Street", zip: "this should not be more than 50 characters, never ever", city: nil))
        ) == .invalid(L10n.rivTiInvalidZip(String(50)).text)
        expect(
            sut.isValid(address:
                Address(street: "this should not be more than 50 characters, never ever", zip: "", city: ""))
        ) == .invalid(L10n.rivTiInvalidStreet(String(50)).text)
        expect(
            sut.isValid(address:
                Address(street: "", zip: "", city: "this should not be more than 50 characters, never ever"))
        ) == .invalid(L10n.rivTiInvalidCity(String(50)).text)
    }
}
