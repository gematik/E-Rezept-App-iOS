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

/// Counterpart to `MainPushNotificationConsentUITests`: a profile that was already asked must not be
/// nagged again on app start. Needs its own class because the alert would be decided at launch, before
/// a test could flip the mock via the bridge — so the scenario answers `hasPresentedConsentAlert` with
/// a constant `true`.
@MainActor
final class MainPushNotificationConsentPresentedUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        try await super.setUp()

        app = XCUIApplication()

        // setup host application
        app.launchEnvironment["UITEST.DISABLE_ANIMATIONS"] = "YES"
        app.launchEnvironment["UITEST.DISABLE_AUTHENTICATION"] = "YES"

        app.launchEnvironment["UITEST.SCENARIO_NAME"] = "MainPushNotificationConsentPresentedUITests"
        app.launchEnvironment["UITEST.RESET"] = "1"

        app.launch()

        _ = app.wait(for: .runningForeground, timeout: 10.0)
    }

    @MainActor
    func testAlreadyPresentedShowsNoConsentAlert() async {
        let main = MainScreen(app: app)

        // Wait for the main screen to be up — the alert, if it came, would be up by then too.
        await expect(main.scanButton().exists)
            .toEventually(beTrue(), timeout: .seconds(10))

        // Poll for a while: an alert would arrive through an async effect, so a single check right
        // after the main screen renders could pass before it had a chance to appear.
        await expect(main.consentAlert().exists).toNever(beTrue(), until: .seconds(3))
    }
}
