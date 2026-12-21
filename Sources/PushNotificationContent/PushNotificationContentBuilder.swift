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
import OSLog
import PushNotificationCrypto
import UserNotifications

/// Builds the `UNNotificationContent` for an encrypted Fachdienst push; extracted from the
/// notification service extension for unit-testability.
/// [REQ:gemF_PushNotification:A_27178] Implements "Push Notifications empfangen": derive key, decrypt, display
public enum PushNotificationContentBuilder {
    /// Decrypts the payload and maps it to displayable content; any failure yields fallback content.
    public static func content(
        for userInfo: [AnyHashable: Any],
        crypto: PushNotificationCrypto
    ) -> UNNotificationContent {
        guard let timeMessageEncrypted = userInfo["time_message_encrypted"] as? String,
              let keyIdentifier = userInfo["key_identifier"] as? String,
              let ciphertextBase64 = userInfo["ciphertext"] as? String,
              let ciphertext = Data(base64Encoded: ciphertextBase64) else {
            Logger.pushNotificationContent.error(
                "Push payload incomplete or ciphertext not base64-decodable, showing fallback content"
            )
            return errorContent()
        }

        Logger.pushNotificationContent.debug(
            "Received encrypted push for month \(timeMessageEncrypted, privacy: .public)"
        )

        // [REQ:gemF_PushNotification:A_27179#2,A_27181#2] Derive missing key material and decrypt the notification
        do {
            let decryptedMessageSerialized = try crypto.decrypt(
                ciphertext, timeMessageEncrypted, keyIdentifier
            )
            let decryptedMessage = try JSONDecoder().decode(
                DecryptedMessage.self,
                from: decryptedMessageSerialized
            )
            Logger.pushNotificationContent.debug("Decrypted push successfully, presenting content")
            return unNotificationContent(from: decryptedMessage)
        } catch PushNotificationCryptoError.noKeyAvailable, PushNotificationCryptoError.keyNotFoundForMonth {
            // Key material purged (e.g. profile deleted) — never decryptable again. Without the
            // `com.apple.developer.usernotifications.filtering` entitlement a banner must be
            // shown; once granted, this branch can suppress it entirely.
            Logger.pushNotificationContent.error(
                "No key material for this push (purged or never derived), showing silent fallback content"
            )
            return errorContent(silent: true)
        } catch {
            Logger.pushNotificationContent.error(
                "Failed to decrypt or decode push: \(error, privacy: .public)"
            )
            return errorContent()
        }
    }

    /// Maps a decrypted message to displayable banner content.
    public static func unNotificationContent(from message: DecryptedMessage) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        let copy = Self.copy(for: message.channelId)
        content.title = copy.title
        content.body = copy.body
        content.categoryIdentifier = "myCategory"
        // Without an explicit sound the notification stays silent, also when the app is in the
        // foreground and `willPresent` returns `.sound`.
        content.sound = .default
        // Group all events affecting the same prescription (TaskId) into one thread. Fall back to
        // the channel id when no identifier is present so grouping never silently collapses.
        content.threadIdentifier = message.identifier.isEmpty ? message.channelId : message.identifier
        return content
    }

    /// Maps a Fachdienst `ChannelId` to the localized banner title and body. Channels not listed
    /// here — including the soon-to-be-retired `erp.task.close` / `erp.eu.prescription.close` and
    /// any future/unknown channel — fall back to the generic copy.
    public static func copy(for channelId: String) -> (title: String, body: String) {
        switch channelId {
        case "erp.task.activate":
            return (L10n.pshTxtNotificationBannerActivateTitle.text, L10n.pshTxtNotificationBannerActivateBody.text)
        case "erp.communication.new":
            return (
                L10n.pshTxtNotificationBannerCommunicationNewTitle.text,
                L10n.pshTxtNotificationBannerCommunicationNewBody.text
            )
        case "erp.task.reject":
            return (L10n.pshTxtNotificationBannerRejectTitle.text, L10n.pshTxtNotificationBannerRejectBody.text)
        case "erp.task.accept":
            return (L10n.pshTxtNotificationBannerAcceptTitle.text, L10n.pshTxtNotificationBannerAcceptBody.text)
        case "erp.task.abort":
            return (L10n.pshTxtNotificationBannerAbortTitle.text, L10n.pshTxtNotificationBannerAbortBody.text)
        case "erp.task.vertreter", "erp.eu.prescription.get":
            return (L10n.pshTxtNotificationBannerAccessedTitle.text, L10n.pshTxtNotificationBannerAccessedBody.text)
        case "erp.chargeitem.update":
            return (
                L10n.pshTxtNotificationBannerChargeitemUpdateTitle.text,
                L10n.pshTxtNotificationBannerChargeitemUpdateBody.text
            )
        case "erp.chargeitem.create":
            return (
                L10n.pshTxtNotificationBannerChargeitemCreateTitle.text,
                L10n.pshTxtNotificationBannerChargeitemCreateBody.text
            )
        case "erp.task.dispense", "erp.eu.prescription.redeem":
            return (L10n.pshTxtNotificationBannerDispenseTitle.text, L10n.pshTxtNotificationBannerDispenseBody.text)
        default:
            return (L10n.pshTxtNotificationBannerGenericTitle.text, L10n.pshTxtNotificationBannerGenericBody.text)
        }
    }

    /// Fallback content for malformed or undecryptable payloads. `silent` drops the sound for
    /// pushes that can never be decrypted again (key material purged).
    public static func errorContent(silent: Bool = false) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = L10n.pshTxtNotificationBannerErrorTitle.text
        content.body = L10n.pshTxtNotificationBannerErrorBody.text
        content.sound = silent ? nil : .default
        return content
    }

    public struct DecryptedMessage: Codable {
        public let channelId: String
        public let identifier: String
        public let identifierType: String

        public init(channelId: String, identifier: String, identifierType: String) {
            self.channelId = channelId
            self.identifier = identifier
            self.identifierType = identifierType
        }

        enum CodingKeys: String, CodingKey {
            case channelId = "ChannelId"
            case identifier = "Identifier"
            case identifierType = "IdentifierType"
        }
    }
}

extension Logger {
    static let pushNotificationContent = Logger(
        subsystem: "de.gematik.erp4ios.eRezept",
        category: "PushNotificationService"
    )
}
