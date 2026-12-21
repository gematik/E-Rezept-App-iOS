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

final class PushNotificationChannelsViewSnapshotTests: ERPSnapshotTestCase {
    let allDisabledChannels: [PushNotificationChannelsDomain.State.NotificationChannel] = [
        .init(id: .newPrescription, value: false),
        .init(id: .newMessage, value: false),
        .init(id: .statusChange, value: false),
        .init(id: .newPharmacyInvoice, value: false),
        .init(id: .externalAccess, value: false),
    ]

    let allEnabledChannels: [PushNotificationChannelsDomain.State.NotificationChannel] = [
        .init(id: .newPrescription, value: true),
        .init(id: .newMessage, value: true),
        .init(id: .statusChange, value: true),
        .init(id: .newPharmacyInvoice, value: true),
        .init(id: .externalAccess, value: true),
    ]

    let mixedChannels: [PushNotificationChannelsDomain.State.NotificationChannel] = [
        .init(id: .newPrescription, value: true),
        .init(id: .newMessage, value: false),
        .init(id: .statusChange, value: true),
        .init(id: .newPharmacyInvoice, value: false),
        .init(id: .externalAccess, value: true),
    ]

    func testChannelsAllDisabledSnapshots() {
        let sut = NavigationStack {
            PushNotificationChannelsView(
                store: Store(
                    initialState: PushNotificationChannelsDomain.State(
                        profileId: UUID(),
                        isRegistered: false,
                        channels: allDisabledChannels
                    )
                ) {
                    EmptyReducer()
                }
            )
        }

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testChannelsAllEnabledSnapshots() {
        let sut = NavigationStack {
            PushNotificationChannelsView(
                store: Store(
                    initialState: PushNotificationChannelsDomain.State(
                        profileId: UUID(),
                        isRegistered: true,
                        channels: allEnabledChannels
                    )
                ) {
                    EmptyReducer()
                }
            )
        }

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testChannelsMixedSnapshots() {
        let sut = NavigationStack {
            PushNotificationChannelsView(
                store: Store(
                    initialState: PushNotificationChannelsDomain.State(
                        profileId: UUID(),
                        isRegistered: true,
                        channels: mixedChannels
                    )
                ) {
                    EmptyReducer()
                }
            )
        }

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }

    func testChannelsNeedsAuthenticationSnapshots() {
        var state = PushNotificationChannelsDomain.State(
            profileId: UUID(),
            isRegistered: false,
            channels: allDisabledChannels
        )
        state.needsAuthentication = true

        let sut = NavigationStack {
            PushNotificationChannelsView(
                store: Store(initialState: state) {
                    EmptyReducer()
                }
            )
        }

        assertSnapshots(of: sut, as: snapshotModiOnDevices())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithAccessibility())
        assertSnapshots(of: sut, as: snapshotModiOnDevicesWithTheming())
    }
}
