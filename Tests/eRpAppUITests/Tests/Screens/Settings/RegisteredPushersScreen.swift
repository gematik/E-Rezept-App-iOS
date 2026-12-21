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
struct RegisteredPushersScreen: Screen {
    let app: XCUIApplication

    func rows(fileID: String = #fileID, file: String = #filePath, line: UInt = #line) -> [XCUIElement] {
        elementsByIndex(
            for: A11y.settings.registeredPushers.stgConRegisteredPushersRow,
            fileID: fileID,
            file: file,
            line: line
        )
    }

    func numberOfRows() -> Int {
        app.otherElements
            .matching(identifier: A11y.settings.registeredPushers.stgConRegisteredPushersRow)
            .count
    }

    /// Rows share one identifier, so they can only be addressed positionally.
    func row(at index: Int) -> XCUIElement {
        app.otherElements
            .matching(identifier: A11y.settings.registeredPushers.stgConRegisteredPushersRow)
            .element(boundBy: index)
    }

    /// Delete buttons share one identifier too — same positional addressing.
    func deleteButton(at index: Int) -> XCUIElement {
        app.buttons
            .matching(identifier: A11y.settings.registeredPushers.stgBtnRegisteredPushersDelete)
            .element(boundBy: index)
    }

    /// `true` when a device with that name is currently listed.
    func hasDeviceNamed(_ name: String) -> Bool {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.exists
    }

    // MARK: - Delete confirmation alert

    func deleteConfirmationAlert() -> XCUIElement {
        app.alerts.firstMatch
    }

    /// Scoped to the alert on purpose: the row's trash button carries the very same accessibility
    /// label („Löschen"), so an unscoped `app.buttons["Löschen"]` query is ambiguous.
    func tapConfirmDelete() {
        deleteConfirmationAlert().buttons[L10n.stgBtnRegPushersDeleteConfirmDelete.text].tap()
    }

    func tapCancelDelete() {
        deleteConfirmationAlert().buttons[L10n.stgBtnRegPushersDeleteConfirmCancel.text].tap()
    }

    // MARK: - Navigation

    /// The back button carries the previous screen's title („Push Nachrichten").
    func tapBackButton(fileID: String = #fileID, file: String = #filePath,
                       line: UInt = #line) -> PushNotificationChannelsScreen {
        button(
            within: app.navigationBars,
            by: L10n.stgBtnEditProfileNotifications.text,
            fileID: fileID,
            file: file,
            line: line
        ).tap()

        return .init(app: app)
    }
}
