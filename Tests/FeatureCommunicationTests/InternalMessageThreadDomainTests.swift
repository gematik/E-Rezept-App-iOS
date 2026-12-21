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
@testable import FeatureCommunication
import Foundation
import Nimble
import XCTest

/// Covers the internal message thread domain. Internal messages are tracked in `userDataStore`,
/// which only exists in eRpApp, so the unread ids are handed upwards instead of written here.
@MainActor
final class InternalMessageThreadDomainTests: XCTestCase {
    private typealias TestStore = TestStoreOf<InternalMessageThreadDomain>

    private func testStore(_ communication: InternalCommunication) -> TestStore {
        TestStore(initialState: InternalMessageThreadDomain.State(communication: communication)) {
            InternalMessageThreadDomain()
        }
    }

    // MARK: - Read state

    func testTaskDelegatesUnreadInternalMessages() async {
        let communication = InternalCommunication(
            messages: [
                InternalCommunication.Message(
                    id: "unread-1",
                    timestamp: Date(timeIntervalSince1970: 1_704_067_200),
                    text: "Neu",
                    version: "1.0.0",
                    isRead: false
                ),
                InternalCommunication.Message(
                    id: "read-1",
                    timestamp: Date(timeIntervalSince1970: 1_704_067_200),
                    text: "Gelesen",
                    version: "1.0.0",
                    isRead: true
                ),
            ]
        )
        let store = testStore(communication)

        await store.send(.task)
        await store.receive(.delegate(.messagesRead(ids: ["unread-1"])))
    }

    func testTaskWithoutUnreadInternalMessagesDoesNothing() async {
        let communication = InternalCommunication(
            messages: [
                InternalCommunication.Message(
                    id: "read-1",
                    timestamp: Date(timeIntervalSince1970: 1_704_067_200),
                    text: "Gelesen",
                    version: "1.0.0",
                    isRead: true
                ),
            ]
        )
        let store = testStore(communication)

        await store.send(.task)
    }
}
