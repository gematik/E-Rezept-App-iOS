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
@testable import PushNotificationContent
import PushNotificationCrypto
import UserNotifications
import XCTest

final class PushNotificationContentBuilderTests: XCTestCase {
    /// Syntactically complete payload; the ciphertext is irrelevant because crypto is stubbed.
    private func validPayload() -> [AnyHashable: Any] {
        [
            "time_message_encrypted": "2026-08",
            "key_identifier": "key-1",
            "ciphertext": Data("cipher".utf8).base64EncodedString(),
        ]
    }

    private func crypto(returning result: Result<Data, Error>) -> PushNotificationCrypto {
        var crypto = PushNotificationCrypto()
        crypto.decrypt = { _, _, _ in try result.get() }
        return crypto
    }

    private func decryptedMessageJSON(
        channelId: String,
        identifier: String = "160.000.000.000.000.01"
    ) -> Data {
        Data(
            """
            {"ChannelId": "\(channelId)", "Identifier": "\(identifier)", "IdentifierType": "TaskId"}
            """.utf8
        )
    }

    // MARK: - Malformed payload

    func testMissingPayloadKeys_showsErrorContentWithSound() {
        let content = PushNotificationContentBuilder.content(
            for: ["key_identifier": "key-1"],
            crypto: crypto(returning: .failure(PushNotificationCryptoError.noKeyAvailable))
        )

        XCTAssertEqual(content.title, L10n.pshTxtNotificationBannerErrorTitle.text)
        XCTAssertNotNil(content.sound)
    }

    func testCiphertextNotBase64_showsErrorContentWithSound() {
        var payload = validPayload()
        payload["ciphertext"] = "definitely not base64 !!!"

        let content = PushNotificationContentBuilder.content(
            for: payload,
            crypto: crypto(returning: .success(Data()))
        )

        XCTAssertEqual(content.title, L10n.pshTxtNotificationBannerErrorTitle.text)
        XCTAssertNotNil(content.sound)
    }

    // MARK: - Key material missing (e.g. purged after profile deletion)

    func testNoKeyAvailable_showsSilentErrorContent() {
        let content = PushNotificationContentBuilder.content(
            for: validPayload(),
            crypto: crypto(returning: .failure(PushNotificationCryptoError.noKeyAvailable))
        )

        XCTAssertEqual(content.title, L10n.pshTxtNotificationBannerErrorTitle.text)
        XCTAssertNil(content.sound)
    }

    func testKeyNotFoundForMonth_showsSilentErrorContent() {
        let content = PushNotificationContentBuilder.content(
            for: validPayload(),
            crypto: crypto(returning: .failure(PushNotificationCryptoError.keyNotFoundForMonth("2026-08")))
        )

        XCTAssertEqual(content.title, L10n.pshTxtNotificationBannerErrorTitle.text)
        XCTAssertNil(content.sound)
    }

    // MARK: - Other decryption/decoding failures keep the audible fallback

    func testOtherCryptoError_showsErrorContentWithSound() {
        let content = PushNotificationContentBuilder.content(
            for: validPayload(),
            crypto: crypto(returning: .failure(PushNotificationCryptoError.invalidPNM1Prefix))
        )

        XCTAssertEqual(content.title, L10n.pshTxtNotificationBannerErrorTitle.text)
        XCTAssertNotNil(content.sound)
    }

    func testUndecodableDecryptedMessage_showsErrorContentWithSound() {
        let content = PushNotificationContentBuilder.content(
            for: validPayload(),
            crypto: crypto(returning: .success(Data("not json".utf8)))
        )

        XCTAssertEqual(content.title, L10n.pshTxtNotificationBannerErrorTitle.text)
        XCTAssertNotNil(content.sound)
    }

    // MARK: - Successful decryption

    func testSuccessfulDecryption_mapsChannelCopyAndThreadIdentifier() {
        let content = PushNotificationContentBuilder.content(
            for: validPayload(),
            crypto: crypto(returning: .success(decryptedMessageJSON(channelId: "erp.task.activate")))
        )

        XCTAssertEqual(content.title, L10n.pshTxtNotificationBannerActivateTitle.text)
        XCTAssertEqual(content.body, L10n.pshTxtNotificationBannerActivateBody.text)
        XCTAssertEqual(content.threadIdentifier, "160.000.000.000.000.01")
        XCTAssertEqual(content.categoryIdentifier, "myCategory")
        XCTAssertNotNil(content.sound)
    }

    func testSuccessfulDecryption_emptyIdentifierFallsBackToChannelIdThread() {
        let content = PushNotificationContentBuilder.content(
            for: validPayload(),
            crypto: crypto(
                returning: .success(decryptedMessageJSON(channelId: "erp.communication.new", identifier: ""))
            )
        )

        XCTAssertEqual(content.threadIdentifier, "erp.communication.new")
    }

    // MARK: - Channel → copy mapping

    func testCopyMapping_coversAllKnownChannelsAndFallsBackForUnknown() {
        let expected: [(channelId: String, title: String)] = [
            ("erp.task.activate", L10n.pshTxtNotificationBannerActivateTitle.text),
            ("erp.communication.new", L10n.pshTxtNotificationBannerCommunicationNewTitle.text),
            ("erp.task.reject", L10n.pshTxtNotificationBannerRejectTitle.text),
            ("erp.task.accept", L10n.pshTxtNotificationBannerAcceptTitle.text),
            ("erp.task.abort", L10n.pshTxtNotificationBannerAbortTitle.text),
            ("erp.task.vertreter", L10n.pshTxtNotificationBannerAccessedTitle.text),
            ("erp.eu.prescription.get", L10n.pshTxtNotificationBannerAccessedTitle.text),
            ("erp.chargeitem.update", L10n.pshTxtNotificationBannerChargeitemUpdateTitle.text),
            ("erp.chargeitem.create", L10n.pshTxtNotificationBannerChargeitemCreateTitle.text),
            ("erp.task.dispense", L10n.pshTxtNotificationBannerDispenseTitle.text),
            ("erp.eu.prescription.redeem", L10n.pshTxtNotificationBannerDispenseTitle.text),
            ("erp.task.close", L10n.pshTxtNotificationBannerGenericTitle.text),
            ("erp.eu.prescription.close", L10n.pshTxtNotificationBannerGenericTitle.text),
            ("erp.some.future.channel", L10n.pshTxtNotificationBannerGenericTitle.text),
        ]

        for (channelId, title) in expected {
            XCTAssertEqual(
                PushNotificationContentBuilder.copy(for: channelId).title,
                title,
                "unexpected copy for channel \(channelId)"
            )
        }
    }
}
