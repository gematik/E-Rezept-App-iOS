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

import CasePaths
import CodedError
import Combine
import Dependencies
import DependenciesMacros
import eRpKit
import eRpRemoteStorage
import ErxTaskRepository
import Foundation
import IdentifiedCollections
import Pharmacy

// MARK: - @DependencyClient struct

@DependencyClient
public struct CommunicationsRepository: Sendable {
    public var loadAllOrders: @Sendable () -> AsyncThrowingStream<IdentifiedArray<String, Order>, Swift.Error> = {
        .finished()
    }

    /// We load all local EuOrders but when fetching from remote we only fetch for current selected profile
    public var loadEuOrders: @Sendable (_ profileId: UUID) -> AsyncThrowingStream<
        IdentifiedArray<String, EuOrder>,
        Swift.Error
    > = { _ in .finished() }

    /// Sends a free-text message to the pharmacy of an existing `Order`, without placing a new redeem
    /// request. The message is not persisted locally: on success the server is expected to hand the
    /// sent communication back on the next `loadAllOrders` refresh.
    /// - Parameters:
    ///   - order: The order (thread) the message belongs to. Its `pharmacy` and first `erxTasks` entry
    ///            provide the recipient/task context.
    ///   - text: The free-text message content.
    public var sendCommunication: @Sendable (_ order: Order, _ text: String) async throws -> Void
}

// MARK: - DependencyKey + DependencyValues

extension CommunicationsRepository: DependencyKey {
    public static let liveValue: CommunicationsRepository = Self.defaultValue

    public static let defaultValue: CommunicationsRepository = {
        @Dependency(\.erxTaskRepository) var erxTaskRepository
        @Dependency(\.pharmacyRepository) var pharmacyRepository
        @Dependency(\.uuid) var uuid

        return Self(
            loadAllOrders: {
                AsyncThrowingStream { continuation in
                    Task {
                        do {
                            let communications = try await erxTaskRepository.loadLocalCommunications(.all)
                            var pharmacyLocations: [String: PharmacyLocation] = [:]
                            for id in communications.map(\.telematikId).unique() {
                                if let pharmacy = try await pharmacyRepository.loadCached(id) {
                                    pharmacyLocations[pharmacy.telematikID] = pharmacy
                                }
                            }

                            let groupedCommunications = Dictionary(grouping: communications) { $0.orderId }

                            var orders: IdentifiedArray<String, Order> = IdentifiedArray()
                            for (orderId, communications) in groupedCommunications {
                                let taskIds = Set(communications.map(\.taskId))
                                let chargeItems = try await loadChargeItems(
                                    for: taskIds,
                                    erxTaskRepository: erxTaskRepository
                                )
                                let erxTasks = try await loadTasks(
                                    for: taskIds,
                                    erxTaskRepository: erxTaskRepository
                                )
                                var pharmacy: PharmacyLocation?
                                if orderId != nil, let telematikId = communications.first?.telematikId {
                                    pharmacy = pharmacyLocations[telematikId]
                                }
                                orders.append(
                                    Order(
                                        orderId: orderId ?? Order.unknownOrderId,
                                        communications: IdentifiedArray(uniqueElements: communications),
                                        chargeItems: chargeItems,
                                        pharmacy: pharmacy,
                                        erxTasks: erxTasks
                                    )
                                )
                            }

                            continuation
                                .yield(IdentifiedArray(uniqueElements: orders
                                        .sorted {
                                            if $0.lastUpdated == $1.lastUpdated,
                                               let pharmacy1Name = $0.pharmacy?.name,
                                               let pharmacy2Name = $1.pharmacy?.name {
                                                return pharmacy1Name < pharmacy2Name
                                            } else {
                                                return $0.lastUpdated > $1.lastUpdated
                                            }
                                        }))
                            continuation.finish()
                        } catch {
                            continuation.finish(throwing: error)
                        }
                    }
                }
            },
            loadEuOrders: { profileId in
                AsyncThrowingStream { continuation in
                    Task {
                        do {
                            var orders: IdentifiedArray<String, EuOrder> = IdentifiedArray()

                            let communications = try await erxTaskRepository.loadEuCommunications(nil, nil)
                            let groupedCommunications = Dictionary(grouping: communications) { $0.orderId }
                            let euErxTasks = try await loadAllEuTasks(
                                profileId: profileId,
                                erxTaskRepository: erxTaskRepository
                            )

                            for (orderId, communications) in groupedCommunications {
                                orders.append(
                                    EuOrder(
                                        orderId: orderId ?? EuOrder.unknownOrderId,
                                        communications: IdentifiedArray(uniqueElements: communications),
                                        countryCode: communications.first?.countryCode ?? EuOrder.unknownCountryCode,
                                        erxTasks: euErxTasks
                                    )
                                )
                            }

                            continuation
                                .yield(IdentifiedArray(
                                    uniqueElements: orders.sorted {
                                        $0.lastUpdated > $1.lastUpdated
                                    }
                                ))
                            continuation.finish()
                        } catch {
                            continuation.finish(throwing: error)
                        }
                    }
                }
            },
            sendCommunication: { order, text in
                try await send(
                    text: text,
                    for: order,
                    transactionID: uuid().uuidString,
                    erxTaskRepository: erxTaskRepository
                )
            }
        )
    }()

    /// A test value which does not load any data but can be used for testing or SwiftUI previews
    public static let testValue: CommunicationsRepository = Self()

    /// A preview value which returns dummy orders for use in SwiftUI previews
    public static let previewValue: CommunicationsRepository = Self(
        loadAllOrders: {
            AsyncThrowingStream { continuation in
                continuation.yield(IdentifiedArray(uniqueElements: Order.Dummies.multipleOrderCommunications))
                continuation.finish()
            }
        },
        loadEuOrders: { _ in
            .finished()
        },
        sendCommunication: { _, _ in }
    )
}

extension DependencyValues {
    /// The repository which provides access to the messages related data, such as order messages and internal
    /// communications
    public var communicationsRepository: CommunicationsRepository {
        get { self[CommunicationsRepository.self] }
        set { self[CommunicationsRepository.self] = newValue }
    }
}

// MARK: - Live helpers

private func loadChargeItems(
    for taskIds: Set<ErxTask.ID>,
    erxTaskRepository: ErxTaskRepository
) async throws -> IdentifiedArray<String, ErxChargeItem> {
    var foundChargeItems: IdentifiedArray<String, ErxChargeItem> = IdentifiedArray()
    for taskId in taskIds {
        if let sparse = try await erxTaskRepository.loadLocalChargeItem(nil, taskId) {
            // Parse FHIR data on the main thread to avoid stack overflow from large
            // FHIR value types (ResourceProxy) on the cooperative thread pool's limited stack
            if let chargeItem = await MainActor.run(body: { sparse.chargeItem }) {
                foundChargeItems.append(chargeItem)
            }
        }
    }
    return foundChargeItems
}

private func loadTasks(
    for taskIds: Set<ErxTask.ID>,
    erxTaskRepository: ErxTaskRepository
) async throws -> [ErxTask] {
    var foundTasks: [ErxTask] = []
    for taskId in taskIds {
        if let task = try await erxTaskRepository.loadLocalTask(taskId, nil).async() {
            foundTasks.append(task)
        }
    }
    return foundTasks
}

private func loadAllEuTasks(
    profileId: UUID?,
    erxTaskRepository: ErxTaskRepository
) async throws -> [ErxTask] {
    let tasks = try await erxTaskRepository.loadLocalAllTasks(profileId).async()
    return tasks.filter { task in
        task.isSetEURedeemableByPatient == true
    }
}

private func send(
    text: String,
    for order: Order,
    transactionID: String,
    erxTaskRepository: ErxTaskRepository
) async throws {
    guard let pharmacy = order.pharmacy else {
        throw OrdersRepositoryError.missingPharmacy
    }
    // swiftlint:disable:next todo
    // TODO: an `Order` can bundle multiple `erxTasks` (e.g. several prescriptions redeemed
    // together). We only attach the message to the first task for now; sending one communication
    // per task needs a product decision on whether/how to fan out (pending team discussion).
    guard let task = order.erxTasks.first else {
        throw OrdersRepositoryError.missingTask
    }
    guard let accessCode = task.accessCode else {
        throw OrdersRepositoryError.missingAccessCode
    }

    let erxTaskOrder = ErxTaskOrder(
        identifier: order.orderId,
        erxTaskId: task.id,
        accessCode: accessCode,
        telematikId: pharmacy.telematikID,
        flowType: task.flowType.rawValue,
        payload: ErxTaskOrder.Payload(communicationType: .text, text: text, transactionID: transactionID)
    )
    _ = try await erxTaskRepository.sendCommunication(erxTaskOrder)
}

// MARK: - Error

@CodedError("037")
@CasePathable
public enum OrdersRepositoryError: Swift.Error, Equatable, LocalizedError {
    @ErrorCode("01")
    case erxRepository(ErxRepositoryError)
    @ErrorCode("02")
    case pharmacyRepository(PharmacyRepositoryError)
    @ErrorCode("03")
    case unspecified(error: Swift.Error)
    /// The order has no pharmacy to send the communication to.
    @ErrorCode("04")
    case missingPharmacy
    /// The order has no task to attach the communication to.
    @ErrorCode("05")
    case missingTask
    /// The task that the communication should be attached to has no access code.
    @ErrorCode("06")
    case missingAccessCode

    public var errorDescription: String? {
        switch self {
        case let .erxRepository(error):
            return error.localizedDescription
        case let .pharmacyRepository(error):
            return error.localizedDescription
        case let .unspecified(error: error):
            return error.localizedDescription
        case .missingPharmacy:
            return "Missing pharmacy"
        case .missingTask:
            return "Missing task"
        case .missingAccessCode:
            return "Missing access code"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case let .erxRepository(error):
            return error.recoverySuggestion
        case let .pharmacyRepository(error):
            return error.recoverySuggestion
        case .missingPharmacy,
             .missingTask,
             .missingAccessCode,
             .unspecified:
            return "Please help us and report this error"
        }
    }

    public static func ==(lhs: OrdersRepositoryError, rhs: OrdersRepositoryError) -> Bool {
        switch (lhs, rhs) {
        case let (.erxRepository(lhsError), .erxRepository(rhsError)):
            lhsError.erpErrorCodeList == rhsError.erpErrorCodeList
        case let (.pharmacyRepository(lhsError), .pharmacyRepository(rhsError)):
            lhsError.erpErrorCodeList == rhsError.erpErrorCodeList
        case let (.unspecified(lhsError), .unspecified(rhsError)):
            lhsError.localizedDescription == rhsError.localizedDescription
        case (.missingPharmacy, .missingPharmacy),
             (.missingTask, .missingTask),
             (.missingAccessCode, .missingAccessCode):
            true
        default:
            false
        }
    }
}

extension Swift.Error {
    /// Map any Error to an OrdersRepositoryError
    func asOrdersError() -> OrdersRepositoryError {
        if let error = self as? OrdersRepositoryError {
            return error
        } else if let error = self as? ErxRepositoryError {
            return .erxRepository(error)
        } else if let error = self as? PharmacyRepositoryError {
            return .pharmacyRepository(error)
        } else {
            return .unspecified(error: self)
        }
    }
}

extension Sequence where Iterator.Element: Hashable {
    func unique() -> [Iterator.Element] {
        var seen: Set<Iterator.Element> = []
        return filter { seen.insert($0).inserted }
    }
}
