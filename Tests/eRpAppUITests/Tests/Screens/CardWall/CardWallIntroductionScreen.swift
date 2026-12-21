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
import Nimble
import XCTest

@MainActor
struct CardWallIntroductionScreen: Screen {
    let app: XCUIApplication

    func tapOrderHealthCard(fileID: String = #fileID, file: String = #filePath,
                            line: UInt = #line) -> OrderHealthCardScreen {
        button(by: A11y.cardWall.intro.cdwBtnIntroMore, fileID: fileID, file: file, line: line).tap()

        return .init(app: app)
    }

    func tapExtAuth(fileID: String = #fileID, file: String = #filePath,
                    line: UInt = #line) -> CardWallExtAuthSelectionScreen {
        button(by: A11y.cardWall.intro.cdwBtnIntroLater, fileID: fileID, file: file, line: line).tap()

        return .init(app: app)
    }

    func tapDirectExtAuth(fileID: String = #fileID, file: String = #filePath,
                          line: UInt = #line) -> CardWallExtAuthSelectionScreen {
        button(by: A11y.cardWall.intro.cdwBtnIntroDirectGid, fileID: fileID, file: file, line: line).tap()

        return .init(app: app)
    }

    /// Dismisses the card wall via `.delegate(.close)`, which makes the presenting screen re-run its
    /// `.task` — used to re-evaluate the authentication state after mocking a login.
    func tapCancel(fileID: String = #fileID, file: String = #filePath, line: UInt = #line) {
        button(by: A11y.cardWall.intro.cdwBtnIntroCancel, fileID: fileID, file: file, line: line).tap()
    }
}
