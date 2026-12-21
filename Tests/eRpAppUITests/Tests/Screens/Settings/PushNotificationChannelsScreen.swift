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
import XCTest

@MainActor
struct PushNotificationChannelsScreen: Screen {
    let app: XCUIApplication

    /// Mirrors `PushNotificationChannelsDomain.ChannelID`. Deliberately duplicated rather than imported:
    /// the domain type is internal to `eRpFeatures`, and no UI test in this target imports app code
    /// beyond the public `eRpResources`.
    enum NotificationChannel: CaseIterable {
        case newPrescription
        case newMessage
        case statusChange
        case newPharmacyInvoice
        case externalAccess

        var identifier: String {
            switch self {
            case .newPrescription:
                return A11y.settings.notificationChannels.stgTogNotificationChannelNewPrescription
            case .newMessage:
                return A11y.settings.notificationChannels.stgTogNotificationChannelNewMessage
            case .statusChange:
                return A11y.settings.notificationChannels.stgTogNotificationChannelStatusChange
            case .newPharmacyInvoice:
                return A11y.settings.notificationChannels.stgTogNotificationChannelNewPharmacyInvoice
            case .externalAccess:
                return A11y.settings.notificationChannels.stgTogNotificationChannelExternalAccess
            }
        }
    }

    func toggle(
        _ channel: NotificationChannel,
        fileID: String = #fileID,
        file: String = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        switches(by: channel.identifier, fileID: fileID, file: file, line: line)
    }

    /// `"1"` when on, `"0"` when off — `nil` if the switch has no value yet.
    func toggleValue(
        _ channel: NotificationChannel,
        fileID: String = #fileID,
        file: String = #filePath,
        line: UInt = #line
    ) -> String? {
        toggle(channel, fileID: fileID, file: file, line: line).value as? String
    }

    // MARK: - Not-authenticated bottom banner

    func bottomBannerMessage(fileID: String = #fileID, file: String = #filePath,
                             line: UInt = #line) -> XCUIElement {
        staticText(
            by: A11y.settings.notificationChannels.stgTxtNotificationChannelsBottomBannerMessage,
            fileID: fileID,
            file: file,
            line: line,
            checkExistence: false
        )
    }

    func loginButton(fileID: String = #fileID, file: String = #filePath, line: UInt = #line) -> XCUIElement {
        button(
            by: A11y.settings.notificationChannels.stgBtnNotificationChannelsBottomBanner,
            fileID: fileID,
            file: file,
            line: line,
            checkExistence: false
        )
    }

    /// Taps „Anmelden" on the bottom banner, which presents the card wall as a full screen cover.
    func tapLogin(
        fileID: String = #fileID,
        file: String = #filePath,
        line: UInt = #line
    ) -> CardWallIntroductionScreen {
        button(
            by: A11y.settings.notificationChannels.stgBtnNotificationChannelsBottomBanner,
            fileID: fileID,
            file: file,
            line: line
        ).tap()

        return .init(app: app)
    }

    // MARK: - Consent alert

    /// The app level "Möchten Sie Push Nachrichten empfangen?" dialog. Note this is *not* the OS
    /// notification permission prompt - that never appears while the registration service is mocked.
    func consentAlert() -> XCUIElement {
        app.alerts.firstMatch
    }

    func tapConsentYes() {
        consentAlert().buttons[L10n.stgBtnNotificationsConsentYes.text].tap()
    }

    // MARK: - Registered pushers

    func tapRegisteredPushers(
        fileID: String = #fileID,
        file: String = #filePath,
        line: UInt = #line
    ) -> RegisteredPushersScreen {
        button(
            by: A11y.settings.notificationChannels.stgBtnNotificationChannelsRegisteredPushers,
            fileID: fileID,
            file: file,
            line: line
        ).tap()

        return .init(app: app)
    }
}
