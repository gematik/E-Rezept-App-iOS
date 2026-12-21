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
@preconcurrency import Nimble
import XCTest

/// Covers the push-notification setup flow: consent, channel toggles, registered devices and the
/// state reset after deleting this device's own pusher.
///
/// `PushNotificationRegistrationService` is mocked from the scenario bundle, so no APNs registration,
/// crypto or Fachdienst traffic happens. One consequence worth knowing: the **OS** notification
/// permission prompt never appears, because the whole orchestration behind it is mocked out. The
/// app level consent dialog („Möchten Sie Push Nachrichten empfangen?") does appear and is answered
/// by the test.
@MainActor
final class PushNotificationChannelsUITests: XCTestCase {
    var app: XCUIApplication!

    var notificationAlertMonitor: NSObjectProtocol?

    override func setUp() async throws {
        try await super.setUp()

        app = XCUIApplication()

        // setup host application
        app.launchEnvironment["UITEST.DISABLE_ANIMATIONS"] = "YES"
        app.launchEnvironment["UITEST.DISABLE_AUTHENTICATION"] = "YES"

        app.launchEnvironment["UITEST.SCENARIO_NAME"] = "PushNotificationChannelsUITests"
        app.launchEnvironment["UITEST.RESET"] = "1"

        app.launch()

        // Wait for the target app to enter .runningForeground state
        _ = app.wait(for: .runningForeground, timeout: 10.0)

        // Defensive: the mocked service should never trigger the OS prompt, but if the flow ever
        // reaches the real APNs path we don't want the suite to hang on a system alert.
        notificationAlertMonitor = addUIInterruptionMonitor(
            withDescription: "Notification Permission Alert"
        ) { alert -> Bool in
            if alert.staticTexts["„E-Rezept“ möchte dir Mitteilungen senden"].exists {
                alert.buttons["Erlauben"].tap()
                return true
            }
            return false
        }

        // Interact somehow with the app, to trigger the registered `addUIInterruptionMonitor`
        // see https://stackoverflow.com/questions/39973904/handler-of-adduiinterruptionmonitor-is-not-called-for-alert-related-to-photos
        // swiftlint:disable:this line_length
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.01)).tap()

        // Start unauthenticated: an authenticated main screen would present the push consent alert
        // there instead, before the test ever reaches the settings screen.
        await UITestBridgeClient().sendMessage(.loginStatus(false))
    }

    override func tearDown() async throws {
        try await super.tearDown()

        notificationAlertMonitor.map { [self] in removeUIInterruptionMonitor($0) }
    }

    @MainActor
    func testUnauthenticatedShowsLoginBanner() async {
        let channels = TabBarScreen(app: app)
            .tapSettingsTab()
            .tapFirstProfile()
            .tapPushNotifications()

        await expect(channels.bottomBannerMessage())
            .toEventually(exist(A11y.settings.notificationChannels.stgTxtNotificationChannelsBottomBannerMessage),
                          timeout: .seconds(5))
        expect(channels.loginButton())
            .to(exist(A11y.settings.notificationChannels.stgBtnNotificationChannelsBottomBanner))

        // The channel section is disabled while unauthenticated.
        expect(channels.toggle(.newPrescription).isEnabled).to(beFalse())
    }

    @MainActor
    func testPushNotificationSetupFlow() async {
        let bridge = UITestBridgeClient()

        let channels = TabBarScreen(app: app)
            .tapSettingsTab()
            .tapFirstProfile()
            .tapPushNotifications()

        // 1. Unauthenticated: the bottom banner offers to log in.
        await expect(channels.bottomBannerMessage())
            .toEventually(exist(A11y.settings.notificationChannels.stgTxtNotificationChannelsBottomBannerMessage),
                          timeout: .seconds(5))

        // 2. Open the card wall, mock a successful login, then close it. Closing sends
        //    `.delegate(.close)`, which makes the screen re-run its `.task` and re-check auth.
        let cardWall = channels.tapLogin()
        await bridge.sendMessage(.loginStatus(true))
        cardWall.tapCancel()

        // 3. Authenticated now, so the consent dialog is presented. Say yes.
        await expect(channels.consentAlert().staticTexts[L10n.stgTxtNotificationsConsentTitle.text].exists)
            .toEventually(beTrue(), timeout: .seconds(5))
        channels.tapConsentYes()

        // 4. `registerAndSubscribeAllChannels` answers `.registeredAndSubscribed`, so every toggle
        //    turns on. This arrives via an async effect — wait for the value, not just existence.
        for channel in PushNotificationChannelsScreen.NotificationChannel.allCases {
            await expect(channels.toggleValue(channel))
                .toEventually(
                    equal("1"),
                    timeout: .seconds(5),
                    description: "expected channel toggle \(channel) to be on"
                )
        }

        // 5. Switch two non-adjacent channels off. `configureChannel` succeeds, so they stay off —
        //    the reducer would revert the optimistic flip had the call failed.
        channels.toggle(.newPrescription).tap()
        channels.toggle(.externalAccess).tap()

        await expect(channels.toggleValue(.newPrescription)).toEventually(equal("0"), timeout: .seconds(5))
        await expect(channels.toggleValue(.externalAccess)).toEventually(equal("0"), timeout: .seconds(5))
        expect(channels.toggleValue(.newMessage)).to(equal("1"))
        expect(channels.toggleValue(.statusChange)).to(equal("1"))
        expect(channels.toggleValue(.newPharmacyInvoice)).to(equal("1"))

        // 6. Registered devices: this device plus one other.
        let pushers = channels.tapRegisteredPushers()

        await expect(pushers.numberOfRows()).toEventually(equal(2), timeout: .seconds(5))
        expect(pushers.hasDeviceNamed("Blob's iPhone 15 Pro")).to(beTrue())
        expect(pushers.hasDeviceNamed("Mr. Dummy's iPad Air")).to(beTrue())
        // The first row is this device (its pushkey matches the locally registered one).
        expect(pushers.hasDeviceNamed(L10n.stgTxtRegPushersThisDevice.text)).to(beTrue())

        // 7. Advance the scenario so the reload after deletion returns only the remaining device.
        await bridge.sendMessage(.scenarioStep(1))

        pushers.deleteButton(at: 0).tap()
        await expect(
            pushers.deleteConfirmationAlert().staticTexts[L10n.stgTxtRegPushersDeleteConfirmTitle.text].exists
        )
        .toEventually(beTrue(), timeout: .seconds(5))
        pushers.tapConfirmDelete()

        await expect(pushers.numberOfRows()).toEventually(equal(1), timeout: .seconds(5))
        expect(pushers.hasDeviceNamed("Mr. Dummy's iPad Air")).to(beTrue())
        expect(pushers.hasDeviceNamed("Blob's iPhone 15 Pro")).to(beFalse())

        // 8. Deleting this device's own pusher notifies the presenting screen
        //    (`.delegate(.thisDeviceDeregistered)`), which resets every toggle.
        let channelsAgain = pushers.tapBackButton()

        for channel in PushNotificationChannelsScreen.NotificationChannel.allCases {
            await expect(channelsAgain.toggleValue(channel))
                .toEventually(
                    equal("0"),
                    timeout: .seconds(5),
                    description: "expected channel toggle \(channel) to be off after deregistration"
                )
        }
    }
}
