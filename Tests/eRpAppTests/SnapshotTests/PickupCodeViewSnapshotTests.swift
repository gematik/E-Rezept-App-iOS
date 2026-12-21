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

import CombineSchedulers
@testable import eRpFeatures
import SnapshotTesting
import SwiftUI
import XCTest

final class PickupCodeViewSnapshotTests: ERPSnapshotTestCase {
    func testPickupCodeViewWithHRCodeAndDMCCode() {
        let state = PickupCodeDomain.State(pickupCodeHR: "4911",
                                           pickupCodeDMC: "This is a data matrix code.",
                                           dmcImage: Asset.qrcode.image)
        let sut = NavigationStack {
            PickupCodeView(store: PickupCodeDomain.Dummies.storeFor(state))
        }
        assertSnapshots(of: sut, as: snapshotModiOnDevices())
    }

    func testPickupCodeViewWithHRCodeOnly() {
        let state = PickupCodeDomain.State(pickupCodeHR: "4911")
        let sut = NavigationStack {
            PickupCodeView(store: PickupCodeDomain.Dummies.storeFor(state))
        }
        assertSnapshots(of: sut, as: snapshotModiOnDevices())
    }

    func testPickupCodeViewWithDMCCodeOnly() {
        let state = PickupCodeDomain.State(pickupCodeDMC: "This is a data matrix code.",
                                           dmcImage: Asset.qrcode.image)
        let sut = NavigationStack {
            PickupCodeView(store: PickupCodeDomain.Dummies.storeFor(state))
        }
        assertSnapshots(of: sut, as: snapshotModiOnDevices())
    }
}
