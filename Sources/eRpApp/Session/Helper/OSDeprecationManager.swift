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

import Dependencies
import DependenciesMacros
import Foundation

/// Detects whether this device runs an iOS version the app will soon stop supporting, and
/// whether the deprecation notice should be presented automatically.
///
/// [ADR-0001](../../../../doc/adr/0001-os-deprecation-banner-and-modal.md) — the banner and the
/// modal deliberately use different persistence rules:
/// - The banner (`OSDeprecationBannerView`) is stateless and shows on every launch while
///   the device runs a deprecated OS version.
/// - The modal (`OSDeprecationView`/`OSDeprecationDomain`) auto-presents only once per installed
///   app version — see `shouldPresentNoticeAutomatically`/`markNoticeShown` — but can always be
///   reopened on demand by tapping the banner.
@DependencyClient
struct OSDeprecationManager: Sendable {
    /// The device's current major iOS version, for display in the banner/modal.
    var currentOSVersion: @Sendable () -> String = {
        String(ProcessInfo().operatingSystemVersion.majorVersion)
    }

    /// `true` the first time the device is detected running a deprecated OS version for the
    /// currently installed app version; `false` on every later check until the app is updated again.
    var shouldPresentNoticeAutomatically: @Sendable () -> Bool = { false }
    /// Records that the notice has been auto-presented for the current app version.
    var markNoticeShown: @Sendable () -> Void
}

extension OSDeprecationManager {
    /// The first iOS major version this app fully supports going forward. Devices below this
    /// version see the deprecation banner/notice.
    static let minimumSupportedMajorVersion = 18
}

// MARK: TCA Dependency

extension OSDeprecationManager: DependencyKey {
    static var liveValue: OSDeprecationManager {
        let lastNoticeAppVersionKey = "kOSDeprecationNoticeAppVersion"

        return Self(
            currentOSVersion: {
                String(ProcessInfo().operatingSystemVersion.majorVersion)
            },
            shouldPresentNoticeAutomatically: {
                @Dependency(\.currentAppVersion) var currentAppVersion
                guard ProcessInfo().operatingSystemVersion.majorVersion
                    < OSDeprecationManager.minimumSupportedMajorVersion else {
                    return false
                }
                let lastNoticeAppVersion = UserDefaults.standard.string(forKey: lastNoticeAppVersionKey)
                return lastNoticeAppVersion != currentAppVersion.productVersion
            },
            markNoticeShown: {
                @Dependency(\.currentAppVersion) var currentAppVersion
                UserDefaults.standard.set(currentAppVersion.productVersion, forKey: lastNoticeAppVersionKey)
            }
        )
    }
}

extension OSDeprecationManager: TestDependencyKey {
    static var testValue: OSDeprecationManager = Self(
        currentOSVersion: { "18" },
        shouldPresentNoticeAutomatically: { false },
        markNoticeShown: {}
    )
}

extension DependencyValues {
    var osDeprecationManager: OSDeprecationManager {
        get { self[OSDeprecationManager.self] }
        set { self[OSDeprecationManager.self] = newValue }
    }
}
