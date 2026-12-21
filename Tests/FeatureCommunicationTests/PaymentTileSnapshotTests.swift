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

import eRpKit
import eRpStyleKit
@testable import FeatureCommunication
import SnapshotTesting
import SwiftUI
import XCTest

@MainActor
final class PaymentTileSnapshotTests: ERPSnapshotTestCase {
    private let timestamp = Date(timeIntervalSince1970: 1_704_207_000)

    private var pharmacyNote: AttributedString {
        var attributedString = AttributedString("Bitte den Betrag nicht eigenständig kürzen!")
        attributedString.font = .body
        return attributedString
    }

    private var paymentMethods: [ErxTask.Communication.Payload.PaymentMethod] {
        [
            .init(method: .cash, url: nil),
            .init(method: .bankaccount, url: "https://my.payment.provider.de/pay/<payment_transaction_id>"),
            .init(method: .paypal, url: "https://paypal.me/<some_account>"),
        ]
    }

    func testAllVariants() {
        let sut = VStack(spacing: 16) {
            PaymentTile(
                payload: .init(
                    timestamp: timestamp,
                    text: pharmacyNote,
                    totalAmount: 12530,
                    paymentMethods: paymentMethods,
                    chips: []
                )
            ) { _ in }

            PaymentTile(
                payload: .init(
                    timestamp: timestamp,
                    text: nil,
                    totalAmount: 12530,
                    paymentMethods: [],
                    chips: []
                )
            ) { _ in }

            PaymentTile(
                payload: .init(
                    timestamp: timestamp,
                    text: nil,
                    totalAmount: 0,
                    paymentMethods: [],
                    chips: []
                )
            ) { _ in }

            PaymentTile(
                payload: .init(
                    timestamp: timestamp,
                    text: pharmacyNote,
                    totalAmount: 0,
                    paymentMethods: [],
                    chips: []
                )
            ) { _ in }
        }
        .padding()
        .frame(width: 375)
        .background(Colors.backgroundSecondary)

        assertSnapshots(of: sut, as: snapshotModi())
    }

    func testWithChips() {
        let sut = VStack(spacing: 16) {
            PaymentTile(
                payload: .init(
                    timestamp: timestamp,
                    text: pharmacyNote,
                    totalAmount: 12530,
                    paymentMethods: paymentMethods,
                    chips: ["Ibuprofen 600", "Acnatac 60mg Creme"]
                )
            ) { _ in }
        }
        .padding()
        .frame(width: 375)
        .background(Colors.backgroundSecondary)

        assertSnapshots(of: sut, as: snapshotModi())
    }
}
