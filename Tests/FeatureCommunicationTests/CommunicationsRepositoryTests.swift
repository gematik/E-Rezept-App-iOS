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
import eRpKit
@testable import FeatureCommunication
import Foundation
import Nimble
import XCTest

final class CommunicationsRepositoryTests: XCTestCase {
    private let pharmacy = PharmacyLocation(
        id: "pharmacy",
        status: .active,
        telematikID: "telematikID",
        name: "Albrecht Apotheke",
        types: []
    )

    private func task(accessCode: String? = "accessCode") -> ErxTask {
        ErxTask(
            identifier: "taskID",
            status: .ready,
            flowType: .pharmacyOnly,
            accessCode: accessCode
        )
    }

    private func order(pharmacy: PharmacyLocation? = nil, erxTasks: [ErxTask] = []) -> Order {
        Order(
            orderId: "orderId",
            communications: [],
            chargeItems: [],
            pharmacy: pharmacy,
            erxTasks: erxTasks
        )
    }

    // MARK: - Success

    func testSendCommunicationBuildsErxTaskOrderFromFirstTaskAndSendsIt() async throws {
        let sentOrder = LockIsolated<ErxTaskOrder?>(nil)
        let expectedTransactionID = try XCTUnwrap(UUID(uuidString: "e621e1f8-c36c-495a-93fc-0c247a3e6e5f"))

        try await withDependencies {
            $0.erxTaskRepository.sendCommunication = { erxTaskOrder in
                sentOrder.setValue(erxTaskOrder)
                return erxTaskOrder
            }
            $0.uuid = .constant(expectedTransactionID)
        } operation: {
            let sut = CommunicationsRepository.defaultValue
            try await sut.sendCommunication(order(pharmacy: pharmacy, erxTasks: [task()]), "Hello there")
        }

        expect(sentOrder.value?.identifier) == "orderId"
        expect(sentOrder.value?.erxTaskId) == "taskID"
        expect(sentOrder.value?.accessCode) == "accessCode"
        expect(sentOrder.value?.telematikId) == "telematikID"
        expect(sentOrder.value?.flowType) == ErxTask.FlowType.pharmacyOnly.rawValue
        expect(sentOrder.value?.payload?.communicationType) == .text
        expect(sentOrder.value?.payload?.text) == "Hello there"
        expect(sentOrder.value?.payload?.transactionID) == expectedTransactionID.uuidString
    }

    /// Only the first task is used for now; fanning out to multiple tasks is a pending product decision.
    func testSendCommunicationUsesFirstTaskWhenMultipleTasksArePresent() async throws {
        let sentOrder = LockIsolated<ErxTaskOrder?>(nil)
        let firstTask = task(accessCode: "first-access-code")
        let secondTask = ErxTask(
            identifier: "second-task",
            status: .ready,
            flowType: .pharmacyOnly,
            accessCode: "second-access-code"
        )

        try await withDependencies {
            $0.erxTaskRepository.sendCommunication = { erxTaskOrder in
                sentOrder.setValue(erxTaskOrder)
                return erxTaskOrder
            }
        } operation: {
            let sut = CommunicationsRepository.defaultValue
            try await sut.sendCommunication(
                order(pharmacy: pharmacy, erxTasks: [firstTask, secondTask]),
                "Hello there"
            )
        }

        expect(sentOrder.value?.erxTaskId) == firstTask.id
        expect(sentOrder.value?.accessCode) == "first-access-code"
    }

    func testSendCommunicationGeneratesAFreshTransactionIDForEachMessage() async throws {
        let sentOrders = LockIsolated<[ErxTaskOrder]>([])

        try await withDependencies {
            $0.erxTaskRepository.sendCommunication = { erxTaskOrder in
                sentOrders.withValue { $0.append(erxTaskOrder) }
                return erxTaskOrder
            }
            $0.uuid = .incrementing
        } operation: {
            let sut = CommunicationsRepository.defaultValue
            try await sut.sendCommunication(order(pharmacy: pharmacy, erxTasks: [task()]), "First message")
            try await sut.sendCommunication(order(pharmacy: pharmacy, erxTasks: [task()]), "Second message")
        }

        expect(sentOrders.value.count) == 2
        let transactionIDs = sentOrders.value.compactMap(\.payload?.transactionID)
        expect(transactionIDs.count) == 2
        expect(transactionIDs[0]) != transactionIDs[1]
    }

    // MARK: - Failure

    func testSendCommunicationThrowsMissingPharmacyWhenOrderHasNoPharmacy() async {
        await withDependencies {
            $0.erxTaskRepository.sendCommunication = { $0 }
        } operation: {
            let sut = CommunicationsRepository.defaultValue

            await expectAsyncError {
                try await sut.sendCommunication(self.order(pharmacy: nil, erxTasks: [self.task()]), "Hello")
            } errorHandler: { error in
                expect(error as? OrdersRepositoryError) == .missingPharmacy
            }
        }
    }

    func testSendCommunicationThrowsMissingTaskWhenOrderHasNoTasks() async {
        await withDependencies {
            $0.erxTaskRepository.sendCommunication = { $0 }
        } operation: {
            let sut = CommunicationsRepository.defaultValue

            await expectAsyncError {
                try await sut.sendCommunication(self.order(pharmacy: self.pharmacy, erxTasks: []), "Hello")
            } errorHandler: { error in
                expect(error as? OrdersRepositoryError) == .missingTask
            }
        }
    }

    func testSendCommunicationThrowsMissingAccessCodeWhenTaskHasNoAccessCode() async {
        await withDependencies {
            $0.erxTaskRepository.sendCommunication = { $0 }
        } operation: {
            let sut = CommunicationsRepository.defaultValue

            await expectAsyncError {
                try await sut.sendCommunication(
                    self.order(pharmacy: self.pharmacy, erxTasks: [self.task(accessCode: nil)]),
                    "Hello"
                )
            } errorHandler: { error in
                expect(error as? OrdersRepositoryError) == .missingAccessCode
            }
        }
    }
}

/// Awaits an async throwing operation and asserts the thrown error, failing the test if no error was thrown.
private func expectAsyncError(
    file: StaticString = #filePath,
    line: UInt = #line,
    operation: () async throws -> Void,
    errorHandler: (Error) -> Void
) async {
    do {
        try await operation()
        XCTFail("Expected an error to be thrown", file: file, line: line)
    } catch {
        errorHandler(error)
    }
}
