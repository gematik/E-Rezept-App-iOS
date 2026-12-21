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

@testable import eRpFeatures
import Nimble
import UserNotifications
import XCTest

/// Guards the foreground presentation behaviour: notifications arriving while the app is open must
/// be shown as a banner, kept in Notification Center and be audible. Returning only `.banner` (the
/// previous behaviour) made them vanish silently.
final class LocalNotificationDelegateTests: XCTestCase {
    func testPresentationOptions_showsBannerListAndSound() {
        let options = SceneDelegate.LocalNotificationDelegate.presentationOptions

        expect(options.contains(.banner)) == true
        expect(options.contains(.list)) == true
        expect(options.contains(.sound)) == true
    }
}
