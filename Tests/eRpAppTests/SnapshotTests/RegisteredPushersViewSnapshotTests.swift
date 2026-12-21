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
@testable import eRpFeatures
import SnapshotTesting
import SwiftUI
import XCTest

final class RegisteredPushersViewSnapshotTests: ERPSnapshotTestCase {
    let entries: [RegisteredPushersDomain.State.Entry] = [
        .init(
            id: "pk-this-device",
            deviceName: "Blob's iPhone 15 Pro",
            appName: "E-Rezept",
            isThisDevice: true,
            pushkey: "pk-this-device",
            appId: "de.gematik.erp4ios.eRezept.apns"
        ),
        .init(
            id: "pk-ipad",
            deviceName: "Mr. Dummy's iPad Air",
            appName: "E-Rezept",
            isThisDevice: false,
            pushkey: "pk-ipad",
            appId: "de.gematik.erp4ios.eRezept.apns"
        ),
        .init(
            id: "pk-long-name",
            deviceName: "really really long iPhone device name for testing wrapping",
            appName: "E-Rezept",
            isThisDevice: false,
            pushkey: "pk-long-name",
            appId: "de.gematik.erp4ios.eRezept.apns"
        ),
        .init(
            id: "pk-old-iphone",
            deviceName: "iPhone SE",
            appName: "E-Rezept",
            isThisDevice: false,
            pushkey: "pk-old-iphone",
            appId: "de.gematik.erp4ios.eRezept.apns"
        ),
    ]

    func testRegisteredPushersLoadedSnapshots() {
        let sut = NavigationStack {
            RegisteredPushersView(
                store: Store(
                    initialState: RegisteredPushersDomain.State(profileId: UUID(), content: .loaded(entries))
                ) {
                    EmptyReducer()
                }
            )
        }

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testRegisteredPushersEmptySnapshots() {
        let sut = NavigationStack {
            RegisteredPushersView(
                store: Store(
                    initialState: RegisteredPushersDomain.State(profileId: UUID(), content: .loaded([]))
                ) {
                    EmptyReducer()
                }
            )
        }

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testRegisteredPushersLoadingSnapshots() {
        let sut = NavigationStack {
            RegisteredPushersView(
                store: Store(
                    initialState: RegisteredPushersDomain.State(profileId: UUID(), content: .loading([]))
                ) {
                    EmptyReducer()
                }
            )
        }

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testRegisteredPushersLoadingWithPreviousEntriesSnapshots() {
        let sut = NavigationStack {
            RegisteredPushersView(
                store: Store(
                    initialState: RegisteredPushersDomain.State(profileId: UUID(), content: .loading(entries))
                ) {
                    EmptyReducer()
                }
            )
        }

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }
}
