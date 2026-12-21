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

import ComposableArchitecture
import ConcurrencyExtras
@testable import eRpFeatures
import Nimble
import UserNotifications
import XCTest

/// Exercises the `APNSRegistrationService.liveValue` authorization mapping via the injected
/// `UserNotificationAuthorization` seam (no real `UNUserNotificationCenter` involved).
final class APNSRegistrationServiceLiveTests: XCTestCase {
    func testIsAuthorizationDenied_trueWhenStatusDenied() async {
        let denied = await withDependencies {
            $0.userNotificationAuthorization.status = { .denied }
        } operation: {
            await APNSRegistrationService.liveValue.isAuthorizationDenied()
        }
        expect(denied) == true
    }

    func testIsAuthorizationDenied_falseWhenStatusAuthorized() async {
        let denied = await withDependencies {
            $0.userNotificationAuthorization.status = { .authorized }
        } operation: {
            await APNSRegistrationService.liveValue.isAuthorizationDenied()
        }
        expect(denied) == false
    }

    func testRequestAuthorizationAndRegister_throwsPermissionDenied_whenAuthorizationNotGranted() async {
        // The user denied the OS prompt: `request` returns false → `.permissionDenied` is thrown before any
        // APNs registration is attempted.
        let capturedOptions = LockIsolated<UNAuthorizationOptions>([])
        await withDependencies {
            $0.userNotificationAuthorization.request = { options in
                capturedOptions.setValue(options)
                return false
            }
        } operation: {
            do {
                _ = try await APNSRegistrationService.liveValue.requestAuthorizationAndRegister()
                Nimble.fail("expected APNSRegistrationError.permissionDenied to be thrown")
            } catch {
                expect(error as? APNSRegistrationError) == .permissionDenied
            }
        }
        expect(capturedOptions.value) == UNAuthorizationOptions([.alert, .badge, .sound])
    }
}
