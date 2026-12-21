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

/// Covers the push-notification consent alert presented on the **main screen right after app start**
/// for a profile that is already authenticated at launch (`MainDomain.task` →
/// `checkFirstLoginPushOnboarding`). The card wall / ext-auth triggers for the same alert are not
/// reachable from a simulator, so this is the only UI-level coverage of it.
///
/// `PushNotificationRegistrationService` is mocked from the scenario bundle: no APNs registration and
/// therefore no OS notification permission prompt. The app level dialog is the one under test.
@MainActor
final class MainPushNotificationConsentUITests: XCTestCase {
    var app: XCUIApplication!

    var notificationAlertMonitor: NSObjectProtocol?

    override func setUp() async throws {
        try await super.setUp()

        app = XCUIApplication()

        // setup host application
        app.launchEnvironment["UITEST.DISABLE_ANIMATIONS"] = "YES"
        app.launchEnvironment["UITEST.DISABLE_AUTHENTICATION"] = "YES"

        app.launchEnvironment["UITEST.SCENARIO_NAME"] = "MainPushNotificationConsentUITests"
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

        // No `.loginStatus(false)` here on purpose: the bridge defaults to logged in, which is exactly
        // the "already authenticated when the app starts" case under test.
    }

    override func tearDown() async throws {
        try await super.tearDown()

        notificationAlertMonitor.map { [self] in removeUIInterruptionMonitor($0) }
    }

    @MainActor
    func testConsentAlertOnAppOpenConfirmed() async {
        let bridge = UITestBridgeClient()
        let main = MainScreen(app: app)

        // 1. Authenticated at launch and never asked before, so the consent dialog comes up on its own.
        //    Assert on title *and* message: the query only matches the consent alert, never the
        //    "activate in settings" variant.
        await expect(main.consentAlert().exists)
            .toEventually(beTrue(), timeout: .seconds(10))
        await expect(main.consentAlertMessage().exists)
            .toEventually(beTrue(), timeout: .seconds(5))

        main.tapConsentYes()
        await expect(main.consentAlert().exists)
            .toEventuallyNot(beTrue(), timeout: .seconds(5))

        // 2. The user has now been asked; advance the scenario so `hasPresentedConsentAlert` answers
        //    `true`. Otherwise the settings screen presents its own consent dialog on entry and the
        //    navigation below would run into it.
        await bridge.sendMessage(.scenarioStep(1))

        // 3. Reachability check only: `listPushers` is mocked, so this proves the push settings are
        //    navigable after consenting — not that the registration call happened. That is covered by
        //    `MainDomainTests.testPushNotificationConfirmEnable_registersAndSubscribesAllChannels`.
        let pushers = TabBarScreen(app: app)
            .tapSettingsTab()
            .tapFirstProfile()
            .tapPushNotifications()
            .tapRegisteredPushers()

        await expect(pushers.numberOfRows()).toEventually(equal(2), timeout: .seconds(5))
        expect(pushers.hasDeviceNamed(L10n.stgTxtRegPushersThisDevice.text)).to(beTrue())
    }

    @MainActor
    func testConsentAlertOnAppOpenDeclined() async {
        let main = MainScreen(app: app)

        await expect(main.consentAlert().exists)
            .toEventually(beTrue(), timeout: .seconds(10))
        await expect(main.consentAlertMessage().exists)
            .toEventually(beTrue(), timeout: .seconds(5))

        main.tapConsentNo()

        await expect(main.consentAlert().exists)
            .toEventuallyNot(beTrue(), timeout: .seconds(5))
        // Back on the main screen, nothing else presented.
        expect(main.scanButton()).to(exist(A11y.mainScreen.erxBtnScnPrescription))
    }
}
