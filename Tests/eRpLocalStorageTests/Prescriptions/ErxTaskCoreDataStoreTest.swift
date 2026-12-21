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

import Combine
import CombineSchedulers
import CoreData
import Dependencies
import eRpKit
@testable import eRpLocalStorage
import eRpRemoteStorage
import Foundation
import Nimble
import Sharing
import TestUtils
import XCTest

// swiftlint:disable file_length
final class ErxTaskCoreDataStoreTest: XCTestCase {
    private var databaseFile: URL!
    private let fileManager = FileManager.default
    private var coreDataFactory: CoreDataControllerFactory?

    override func setUp() {
        super.setUp()
        databaseFile = fileManager.temporaryDirectory.appendingPathComponent("testDB_ErxTaskCoreDataStoreTest.db")
    }

    override func tearDown() {
        // important to destory the store so that each test starts with an empty database
        if let controller = try? coreDataFactory?.loadCoreDataController() {
            expect(try controller.destroyPersistentStore(at: self.databaseFile)).toNot(throwError())
        }

        super.tearDown()
    }

    private func loadFactory() -> CoreDataControllerFactory {
        guard let factory = coreDataFactory else {
            let factory: CoreDataControllerFactory = .init(databaseUrl: { self.databaseFile }) {
                @Shared(.coreDataController) var coreDataController

                let fileProtection: FileProtectionType = {
                    #if os(macOS)
                    return FileProtectionType(rawValue: "none")
                    #else
                    return .completeUnlessOpen
                    #endif
                }()

                if let controller = coreDataController {
                    return controller
                }
                guard Thread.isMainThread else {
                    return try DispatchQueue.main.sync {
                        try loadCoreDataController()
                    }
                }
                func loadCoreDataController() throws -> CoreDataController {
                    let controller = try CoreDataController(
                        url: self.databaseFile,
                        fileProtection: fileProtection
                    )
                    $coreDataController.withLock { $0 = controller }
                    return controller
                }
                return try loadCoreDataController()
            }
            coreDataFactory = factory
            return factory
        }
        return factory
    }

    private func loadErxCoreDataStore() -> ErxTaskCoreDataStore {
        DefaultErxTaskCoreDataStore(
            coreDataControllerFactory: loadFactory(),
            foregroundQueue: .immediate,
            backgroundQueue: .main,
            dateProvider: { Date() }
        )
    }

    private func loadProfileCoreDataStore() -> ProfileCoreDataStore {
        ProfileCoreDataStore(
            coreDataControllerFactory: loadFactory(),
            foregroundQueue: .immediate,
            backgroundQueue: .immediate
        )
    }

    // MARK: - ErxTasks

    lazy var task1: ErxTask = .init(identifier: "id_1",
                                    status: .ready,
                                    flowType: ErxTask.FlowType.pharmacyOnly,
                                    lastModified: "2021-07-10T10:55:04+02:00")

    lazy var task2: ErxTask = .init(identifier: "id_2",
                                    status: .ready,
                                    flowType: ErxTask.FlowType.pharmacyOnly,
                                    lastModified: "2021-07-20T10:55:04+02:00")

    @MainActor
    func testSaveTasks() async throws {
        let store = loadErxCoreDataStore()
        let task = ErxTask(
            identifier: "id",
            status: .ready,
            flowType: ErxTask.FlowType.pharmacyOnly,
            accessCode: "access"
        )
        try await store.add(tasks: [task])

        _ = try await awaitPublisher(store.delete(tasks: [task], in: nil))
    }

    @MainActor
    func testSavingTaskWithAllPropertiesSet() async throws {
        let store = loadErxCoreDataStore()
        // given
        let taskToFetch = ErxTask.Fixtures.taskWithAllFieldsFilled
        // medication dispenses must be stored before tasks
        try await store.add(medicationDispenses: taskToFetch.medicationDispenses)
        try await store.add(tasks: [taskToFetch])
        try await store.add(communications: taskToFetch.communications)

        // when
        var receivedFetchResult: ErxTask?
        let cancellable = store.fetchTask(by: taskToFetch.identifier, accessCode: nil)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedFetchResult = result
            })

        // then
        await expect(receivedFetchResult).toEventually(nodiff(taskToFetch))

        cancellable.cancel()
        _ = try await awaitPublisher(store.delete(tasks: [taskToFetch], in: nil))
    }

    @MainActor
    func testUpdatingPreviouslySavedTask() async throws {
        let store = loadErxCoreDataStore()
        let task = ErxTask(
            identifier: "id",
            status: .ready,
            flowType: ErxTask.FlowType.pharmacyOnly,
            accessCode: "access"
        )
        try await store.add(tasks: [task])

        let updatedTask = ErxTask(
            identifier: "id",
            status: .ready,
            flowType: ErxTask.FlowType.pharmacyOnly,
            accessCode: "new access code"
        )

        // when updating a previously saved task with same id
        try await store.add(tasks: [updatedTask])

        var receivedListAllTasksValues = [[ErxTask]]()
        let cancellable = store.listAllTasks(of: nil)
            .sink(receiveCompletion: { _ in
                fail("did not expect completion")
            }, receiveValue: { erxTasks in
                receivedListAllTasksValues.append(erxTasks)
            })

        // then there should be only one in store with the updated values
        await expect(receivedListAllTasksValues.count).toEventually(equal(1))
        expect(receivedListAllTasksValues[0].count).to(equal(1))
        let result = receivedListAllTasksValues[0].first
        expect(result) == updatedTask

        cancellable.cancel()
    }

    @MainActor
    func testSaveTasksWithFailingLoadingDatabase() async {
        let factory = CoreDataControllerFactory(databaseUrl: { self.databaseFile },
                                                loadCoreDataController: { throw LocalStoreError.notImplemented })
        let store = DefaultErxTaskCoreDataStore(
            coreDataControllerFactory: factory,
            foregroundQueue: AnyScheduler.main,
            backgroundQueue: .main,
            dateProvider: { Date() }
        )

        var receivedSaveCompletions = [Subscribers.Completion<LocalStoreError>]()
        var receivedSaveResults = [Bool]()

        let cancellable = store.save(tasks: [task1], in: nil, updateProfileLastAuthenticated: false)
            .sink(receiveCompletion: { completion in
                receivedSaveCompletions.append(completion)
            }, receiveValue: { result in
                fail("did not expect to receive a value")
                receivedSaveResults.append(result)
            })

        await expect(receivedSaveResults.count).toEventually(equal(0))
        await expect(receivedSaveCompletions.count).toEventually(equal(1))

        cancellable.cancel()
    }

    @MainActor
    func testFetchTaskByIdCodeSuccess() async throws {
        let store = loadErxCoreDataStore()
        // given
        let taskToFetch = ErxTask(identifier: "id_1", status: .ready, flowType: ErxTask.FlowType.pharmacyOnly)
        try await store.add(tasks: [taskToFetch])

        // when
        var receivedFetchResult: ErxTask?
        let cancellable = store.fetchTask(by: taskToFetch.identifier, accessCode: nil)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedFetchResult = result
            })

        // then
        await expect(receivedFetchResult).toEventually(equal(taskToFetch))

        cancellable.cancel()
    }

    @MainActor
    func testFetchTaskByIdWithAccessCodeSuccess() async throws {
        let store = loadErxCoreDataStore()
        // given
        let taskToFetch = ErxTask(
            identifier: "id_1",
            status: .ready,
            flowType: .pharmacyOnly,
            accessCode: "accessCode_1"
        )
        try await store.add(tasks: [taskToFetch])

        // when
        var receivedFetchResult: ErxTask?
        let cancellable = store.fetchTask(by: taskToFetch.identifier, accessCode: taskToFetch.accessCode)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedFetchResult = result
            })

        // then
        await expect(receivedFetchResult).toEventually(equal(taskToFetch))

        cancellable.cancel()
    }

    @MainActor
    func testFetchTaskByIdNoResults() async {
        let store = loadErxCoreDataStore()
        let taskToFetch = ErxTask(identifier: "not_in_store_id", status: .ready, flowType: .pharmacyOnly)

        var receivedNoResult = false
        // when fetching a profile that has not been added to the store
        let cancellable = store.fetchTask(by: taskToFetch.identifier, accessCode: nil)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedNoResult = result == nil
            })

        // then it should return none
        await expect(receivedNoResult).toEventually(beTrue())

        cancellable.cancel()
    }

    @MainActor
    func testFetchTaskByIdWithRelationshipToProfile() async throws {
        // given
        let testProfile = Profile(name: "TestProfile")
        let tasks = [ErxTask(identifier: "id1", status: .ready, flowType: .pharmacyOnly, accessCode: "accessCode1"),
                     ErxTask(identifier: "id2", status: .ready, flowType: .pharmacyOnly, accessCode: "accessCode2")]
        try await prepareStores(with: tasks, profiles: [testProfile], profileId: testProfile.id)

        let store = loadErxCoreDataStore()
        let taskRelatedToProfile = ErxTask(identifier: "id3", status: .ready, flowType: .pharmacyOnly)
        try await store.add(tasks: [taskRelatedToProfile], profileId: testProfile.id)

        // when
        var receivedValue: ErxTask?
        let cancellable = store.fetchTask(by: taskRelatedToProfile.identifier, accessCode: nil)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedValue = result
            })

        // then
        await expect(receivedValue).toEventually(equal(taskRelatedToProfile))

        cancellable.cancel()
    }

    @MainActor
    func testFetchTaskByIdWhichDoesNotBelongToProfile() async throws {
        // given
        let testProfile = Profile(name: "TestProfile")
        let tasks = [ErxTask(identifier: "id1", status: .ready, flowType: .pharmacyOnly, accessCode: "accessCode1"),
                     ErxTask(identifier: "id2", status: .ready, flowType: .pharmacyOnly, accessCode: "accessCode2")]
        try await prepareStores(with: tasks, profiles: [], profileId: testProfile.id)

        // when setting the profile of the store
        let store = loadErxCoreDataStore()

        var receivedValue: ErxTask?
        let cancellable = store.fetchTask(by: tasks[0].identifier, accessCode: nil)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedValue = result
            })

        // than the task should be fetched even it did not have a relationship to the profile
        await expect(receivedValue).toEventually(equal(tasks[0]))

        cancellable.cancel()
    }

    @MainActor
    func testSaveTaskWithProfileRelationshipToSameInsuranceId() async throws {
        // given
        let patient = ErxPatient(name: "Anna", insuranceId: "X123456789")
        let testProfile = Profile(name: "Anna", insuranceId: patient.insuranceId)
        let profileStore = loadProfileCoreDataStore()
        try await profileStore.add(profiles: [testProfile])
        let tasks = [ErxTask(identifier: "id1", status: .ready, flowType: .pharmacyOnly, patient: patient)]

        // when
        let store = loadErxCoreDataStore()
        try await store.add(tasks: tasks, profileId: testProfile.id)

        var receivedProfile: Profile?
        let cancellable = profileStore.fetchProfile(by: testProfile.id)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedProfile = result
            })

        // then
        await expect(receivedProfile?.erxTasks).toEventually(equal(tasks))

        cancellable.cancel()
    }

    @MainActor
    func testListAllTasks() async throws {
        // given
        let testProfile = Profile(name: "Anna")
        try await prepareStores(profiles: [testProfile])
        let store = loadErxCoreDataStore()
        let task = ErxTask(identifier: "id", status: .ready, flowType: .pharmacyOnly, accessCode: "access")
        try await store.add(tasks: [task], profileId: testProfile.id)

        // when
        var receivedValues = [[ErxTask]]()
        var receivedCompletions = [Subscribers.Completion<LocalStoreError>]()
        let cancellable = store.listAllTasks(of: testProfile.id)
            .sink(receiveCompletion: { completion in
                receivedCompletions.append(completion)
            }, receiveValue: { list in
                receivedValues.append(list)
            })

        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedCompletions.count) == 0

        // then
        expect(receivedValues.first) == [task]

        cancellable.cancel()
    }

    @MainActor
    func testFetchingLatestTask() async throws {
        // given
        let testProfile = Profile(name: "Anna")
        try await prepareStores(profiles: [testProfile])
        let store = loadErxCoreDataStore()
        try await store.add(
            tasks: [task1, task2, ErxTask(identifier: "taskId_3", status: .ready, flowType: .pharmacyOnly)],
            profileId: testProfile.id
        )
        var receivedLatesValues = [String?]()
        _ = store.fetchLatestLastModifiedForErxTasks(of: nil)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { timestamp in
                receivedLatesValues.append(timestamp)
            })

        await expect(receivedLatesValues.count).toEventually(equal(1))
        // then the latest date has to be returned
        expect(receivedLatesValues.first) == task2.lastModified

        // verify that two erxTasks have been in store
        var receivedValues = [[ErxTask]]()
        let cancellable = store.listAllTasks(of: testProfile.id)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { erxTasks in
                receivedValues.append(erxTasks)
            })

        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedValues[0].count) == 3

        cancellable.cancel()
    }

    @MainActor
    func testFetchingLatestTaskWithProfileRelationship() async throws {
        // given
        let testProfile = Profile(name: "TestProfile")
        try await prepareStores(
            with: [task2, ErxTask(identifier: "taskId_3", status: .ready, flowType: .pharmacyOnly)],
            profiles: [testProfile],
            profileId: testProfile.id
        )

        let store = loadErxCoreDataStore()
        try await store.add(tasks: [task1], profileId: testProfile.id)

        // when
        var receivedLatesValues = [String?]()
        _ = store.fetchLatestLastModifiedForErxTasks(of: testProfile.id)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { timestamp in
                receivedLatesValues.append(timestamp)
            })

        // then lastModified of the task with a relationship is returned even though
        // there is a newer task in store
        await expect(receivedLatesValues.count).toEventually(equal(1))
        expect(receivedLatesValues.first) == task2.lastModified
        expect(self.task1.lastModified?.date) < task2.lastModified!.date!
    }

    @MainActor
    func testListingOnlyTasksWithRelationshipToProfile() async throws {
        // given having a profile in store
        let testProfile = Profile(name: "TestProfile")
        let otherProfile = Profile(name: "OtherProfile")
        // and having tasks that do not belong to that profile
        let tasks = [ErxTask(identifier: "id1", status: .ready, flowType: .pharmacyOnly, accessCode: "accessCode1"),
                     ErxTask(identifier: "id2", status: .ready, flowType: .pharmacyOnly, accessCode: "accessCode2")]
        try await prepareStores(with: tasks, profiles: [testProfile, otherProfile], profileId: otherProfile.id)

        // when accessing the store with a profile and saving a task to that profile
        let store = loadErxCoreDataStore()
        let taskWithProfile = ErxTask(
            identifier: "id3",
            status: .ready,
            flowType: .pharmacyOnly,
            accessCode: "accessCode3"
        )
        try await store.add(tasks: [taskWithProfile], profileId: testProfile.id)

        // then listing tasks for that profile
        var receivedListAllValues = [[ErxTask]]()
        let cancellable = store.listAllTasks(of: testProfile.id)
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { tasks in
                receivedListAllValues.append(tasks)
            })

        // should only return the task with a set relationship to that profile
        await expect(receivedListAllValues.count).toEventually(equal(1))
        expect(receivedListAllValues.first?.count) == 1
        expect(receivedListAllValues[0].first) == taskWithProfile

        cancellable.cancel()
    }

    @MainActor
    func testListingAllTasksWithoutProfile() async throws {
        // given
        let testProfile = Profile(name: "TestProfile")
        let tasks = [
            ErxTask(identifier: "id1",
                    status: .ready,
                    flowType: .pharmacyOnly,
                    authoredOn: "2021-07-10T10:55:04+02:00"),
            ErxTask(
                identifier: "id2",
                status: .ready,
                flowType: .pharmacyOnly,
                authoredOn: "2021-07-12T10:55:04+02:00"
            ),
        ]
        try await prepareStores(with: tasks, profiles: [testProfile], profileId: nil)

        let store = loadErxCoreDataStore()
        let taskWithProfile = ErxTask(
            identifier: "id3",
            status: .ready,
            flowType: .pharmacyOnly,
            accessCode: "accessCode3"
        )
        try await store.add(tasks: [taskWithProfile], profileId: testProfile.id)

        var receivedListAllValues = [[ErxTask]]()
        let cancellable = store.listAllTasksWithoutProfile()
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { tasks in
                receivedListAllValues.append(tasks)
            })

        // then only the tasks without profile relationship should be returned
        await expect(receivedListAllValues.count).toEventually(equal(1))
        expect(receivedListAllValues.first?.count) == 2
        expect(receivedListAllValues[0]).to(contain(tasks[0]))
        expect(receivedListAllValues[0]).to(contain(tasks[1]))

        cancellable.cancel()
    }

    // MARK: - Communications

    // swiftlint:disable line_length
    lazy var communication0: ErxTask.Communication = {
        let payload = ErxTaskOrder.Payload(
            version: 1,
            supplyOptionsType: .shipment,
            name: "Name_0",
            address: [],
            hint: "",
            phone: ""
        )

        var payloadJSONString: String {
            guard let data = try? JSONEncoder().encode(payload) else {
                return ""
            }
            return String(data: data, encoding: .utf8) ?? ""
        }

        return ErxTask.Communication(
            identifier: "id_0",
            profile: .dispReq,
            taskId: "taskID_1",
            userId: "insuranceIdentifier_1",
            telematikId: "TelematikId_1",
            orderId: "OrderId_01",
            timestamp: "2021-07-10T10:55:04+02:00",
            payloadJSON: payloadJSONString
        )
    }()

    lazy var communication1: ErxTask.Communication = {
        let payloadJSON =
            "{\"version\": \"1\",\"supplyOptionsType\": \"shipment\",\"info_text\": \"Wir möchten Sie informieren, dass Ihre bestellten Medikamente versandt wurden! Diese Nachricht hat keine Url.\",\"url\": \"\"}"
        return ErxTask.Communication(
            identifier: "id_1",
            profile: .reply,
            taskId: "taskID_1",
            userId: "insuranceIdentifier_1",
            telematikId: "TelematikId_1",
            timestamp: "2021-07-10T10:55:04+02:00",
            payloadJSON: payloadJSON
        )
    }()

    lazy var communication2: ErxTask.Communication = {
        let payloadJSON =
            "{\"version\": \"1\",\"supplyOptionsType\": \"shipment\",\"info_text\": \"Wir möchten Sie informieren, dass Ihre bestellten Medikamente versandt wurden! Diese Nachricht hat keine Url.\",\"url\": \"\"}"
        return ErxTask.Communication(
            identifier: "id_2",
            profile: .reply,
            taskId: "taskID_2",
            userId: "insuranceIdentifier_2",
            telematikId: "TelematikId_2",
            timestamp: "2021-07-20T10:55:04+02:00",
            payloadJSON: payloadJSON
        )
    }()

    lazy var communication3: ErxTask.Communication = {
        let payloadJSON =
            "{\"version\": \"1\",\"supplyOptionsType\": \"shipment\",\"info_text\": \"Wir möchten Sie informieren, dass Ihre bestellten Medikamente versandt wurden! Diese Nachricht hat keine Url.\",\"url\": \"\"}"
        return ErxTask.Communication(
            identifier: "id_3",
            profile: .reply,
            taskId: "taskID_3",
            userId: "insuranceIdentifier_3",
            telematikId: "TelematikId_3",
            timestamp: "2021-07-23T10:55:04+02:00",
            payloadJSON: payloadJSON
        )
    }()

    @MainActor
    func testSaveCommunicationReply() async throws {
        let store = loadErxCoreDataStore()
        try await store.add(communications: [communication1])
    }

    @MainActor
    func testListAllCommunicationReplies() async throws {
        // given
        let store = loadErxCoreDataStore()
        try await store.add(communications: [communication1])

        // when
        var receivedValues = [[ErxTask.Communication]]()
        var receivedCompletions = [Subscribers.Completion<LocalStoreError>]()
        let cancellable = store.listAllCommunications(for: .reply)
            .sink(receiveCompletion: { completion in
                receivedCompletions.append(completion)
            }, receiveValue: { communication in
                receivedValues.append(communication)
            })

        await expect(receivedValues.count).toEventually(equal(1))
        await expect(receivedValues.first?.count).toEventually(equal(1))
        expect(receivedCompletions.count) == 0
        // then
        expect(receivedValues.first?[0]) == communication1

        cancellable.cancel()
    }

    @MainActor
    func testUpdatingCommunicationReply() async throws {
        let store = loadErxCoreDataStore()

        // listen to any changes in store
        var receivedValues = [[ErxTask.Communication]]()
        let cancellable = store.listAllCommunications(for: .reply)
            .dropFirst() // remove the subscription call
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { communication in
                receivedValues.append(communication)
            })

        try await store.add(communications: [communication1])

        // when updating the same communication
        let updatedCommunication = ErxTask.Communication(
            identifier: communication1.identifier,
            profile: .reply,
            taskId: "updated",
            userId: "updated",
            telematikId: "updated",
            timestamp: "updated",
            payloadJSON: "{\"version\": \"1\",\"supplyOptionsType\": \"onPremise\",\"info_text\": \"Updated\",\"url\": \"updated\"}",
            isRead: true
        )

        try await store.add(communications: [updatedCommunication])

        expect(receivedValues.count) == 3
        expect(receivedValues[0].count) == 1
        expect(receivedValues[0].first) == communication1
        expect(receivedValues[1].count) == 1 // must be 1 otherwise update failed
        // then verify that only `isRead` has been updated
        expect(receivedValues[1].first?.isRead) == true
        expect(receivedValues[1].first?.taskId) == communication1.taskId
        expect(receivedValues[1].first?.insuranceId) == communication1.insuranceId
        expect(receivedValues[1].first?.telematikId) == communication1.telematikId
        expect(receivedValues[1].first?.timestamp) == communication1.timestamp
        expect(receivedValues[1].first?.payloadJSON) == communication1.payloadJSON

        cancellable.cancel()
    }

    @MainActor
    func testPreventingOverwriteOfCommunicationIsRead() async throws {
        let store = loadErxCoreDataStore()
        // given: when having a communication that has isRead == true
        let communication = ErxTask.Communication(
            identifier: "id_1",
            profile: .reply,
            taskId: "taskID",
            userId: "insuranceIdentifier",
            telematikId: "TelematikId",
            timestamp: "timestamp",
            payloadJSON: "{\"version\": \"1\",\"supplyOptionsType\": \"shipment\",\"info_text\": \"Wir möchten Sie informieren, dass Ihre bestellten Medikamente versandt wurden! Diese Nachricht hat keine Url.\",\"url\": \"\"}",
            isRead: true
        )

        try await store.add(communications: [communication])

        // when trying to set it to false
        let updatedCommunication = ErxTask.Communication(
            identifier: communication.identifier,
            profile: .reply,
            taskId: "updated",
            userId: "updated",
            telematikId: "updated",
            timestamp: "updated",
            payloadJSON: "{\"version\": \"1\",\"supplyOptionsType\": \"shipment\",\"info_text\": \"Updated\",\"url\": \"\"}",
            isRead: false
        )

        try await store.add(communications: [updatedCommunication])

        // listen to any changes in store
        var receivedValues = [[ErxTask.Communication]]()
        let cancellable = store.listAllCommunications(for: .reply)
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { communications in
                receivedValues.append(communications)
            })

        // then verify that nothing has been updated
        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedValues[0].count) == 1
        expect(receivedValues[0].first) == communication
        expect(receivedValues[0].first?.isRead) == true

        cancellable.cancel()
    }

    /// A sync must not undo an archive.
    ///
    /// Communications coming back from the server carry no archive flag, and the sync re-saves
    /// everything newer than the latest stored timestamp — so an unguarded write would reopen the
    /// message the user had just marked as completed.
    @MainActor
    func testRemoteSyncDoesNotClearIsArchived() async throws {
        let store = loadErxCoreDataStore()
        let payload = "{\"version\": \"1\",\"supplyOptionsType\": \"shipment\"}"

        // given: a communication the user marked as completed
        let archived = ErxTask.Communication(
            identifier: "id_1",
            profile: .reply,
            taskId: "taskID",
            userId: "insuranceIdentifier",
            telematikId: "TelematikId",
            timestamp: "timestamp",
            payloadJSON: payload,
            isRead: true,
            isArchived: true
        )
        try await store.add(communications: [archived])

        // when the same communication comes back from a sync, which never sets the flag
        let fromRemote = ErxTask.Communication(
            identifier: archived.identifier,
            profile: .reply,
            taskId: "taskID",
            userId: "insuranceIdentifier",
            telematikId: "TelematikId",
            timestamp: "timestamp",
            payloadJSON: payload,
            isRead: false
        )
        expect(fromRemote.archived).to(beNil())
        try await store.add(communications: [fromRemote])

        // then it is still archived
        var receivedValues = [[ErxTask.Communication]]()
        let cancellable = store.listAllCommunications(for: .reply)
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { communications in
                receivedValues.append(communications)
            })

        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedValues[0].first?.isArchived) == true

        cancellable.cancel()
    }

    /// Reopening has to survive too, so the flag cannot simply be one-directional like `isRead`.
    @MainActor
    func testUnarchivingIsPersisted() async throws {
        let store = loadErxCoreDataStore()
        let payload = "{\"version\": \"1\",\"supplyOptionsType\": \"shipment\"}"

        func communication(isArchived: Bool) -> ErxTask.Communication {
            ErxTask.Communication(
                identifier: "id_1",
                profile: .reply,
                taskId: "taskID",
                userId: "insuranceIdentifier",
                telematikId: "TelematikId",
                timestamp: "timestamp",
                payloadJSON: payload,
                isRead: true,
                isArchived: isArchived
            )
        }

        try await store.add(communications: [communication(isArchived: true)])
        try await store.add(communications: [communication(isArchived: false)])

        var receivedValues = [[ErxTask.Communication]]()
        let cancellable = store.listAllCommunications(for: .reply)
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { communications in
                receivedValues.append(communications)
            })

        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedValues[0].first?.isArchived) == false

        cancellable.cancel()
    }

    @MainActor
    func testFetchingLatestCommunication() async throws {
        let store = loadErxCoreDataStore()
        // given
        try await store.add(communications: [communication1, communication3])

        // when
        var receivedLatesValues = [String?]()
        _ = store.fetchLatestTimestampForCommunications(of: nil)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { timestamp in
                receivedLatesValues.append(timestamp)
            })

        // then
        await expect(receivedLatesValues.count).toEventually(equal(1))
        expect(receivedLatesValues.first) == communication3.timestamp

        // verify that two entities have been in store
        var receivedValues = [[ErxTask.Communication]]()
        let cancellable = store.listAllCommunications(for: .all)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { communications in
                receivedValues.append(communications)
            })

        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedValues[0].count) == 2

        cancellable.cancel()
    }

    @MainActor
    func testFetchingLatestCommunicationTimestampWithProfileRelationship() async throws {
        // given
        let testProfile = Profile(name: "TestProfile")
        try await prepareStores(profiles: [testProfile], communications: [communication2, communication3])

        let store = loadErxCoreDataStore()
        let task = ErxTask(identifier: communication1.taskId, status: .ready, flowType: .pharmacyOnly)
        try await store
            .add(tasks: [task],
                 profileId: testProfile
                     .id) // there must be a related task with a relationship to the profil, testProfile.ide
        try await store.add(communications: [communication1])

        // when
        var receivedLatesValues = [String?]()
        _ = store.fetchLatestTimestampForCommunications(of: testProfile.id)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { timestamp in
                receivedLatesValues.append(timestamp)
            })

        // then the timestamp of the communication with a relationship is returned even though
        // there is a newer communication in store
        await expect(receivedLatesValues.count).toEventually(equal(1))
        expect(receivedLatesValues.first) == communication1.timestamp
        expect(self.communication1.timestamp.date) < communication3.timestamp.date!
    }

    @MainActor
    func testSaveCommunicationDisReqAndReplyWithOrderID() async throws {
        let testProfile = Profile(name: "TestProfile")
        try await prepareStores(profiles: [testProfile], communications: [])

        let store = loadErxCoreDataStore()
        let task = ErxTask(identifier: communication1.taskId, status: .ready, flowType: .pharmacyOnly)
        try await store.add(tasks: [task], profileId: testProfile.id)
        try await store.add(communications: [communication0, communication1])

        var receivedValues = [ErxTask.Communication]()
        let cancellable = store.listAllCommunications(for: .all)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { communications in
                receivedValues = communications
            })

        await expect(receivedValues.count).toEventually(equal(2))
        expect(receivedValues.first?.orderId).to(equal(receivedValues.last?.orderId))

        cancellable.cancel()
    }

    @MainActor
    func testSaveCommunicationReplyAfterDisReqWithOrderID() async throws {
        let testProfile = Profile(name: "TestProfile")
        try await prepareStores(profiles: [testProfile], communications: [])

        let store = loadErxCoreDataStore()
        let task = ErxTask(identifier: communication1.taskId, status: .ready, flowType: .pharmacyOnly)
        try await store.add(tasks: [task], profileId: testProfile.id)
        try await store.add(communications: [communication0])

        var receivedValues = [ErxTask.Communication]()
        let cancellable = store.listAllCommunications(for: .all)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { communications in
                receivedValues = communications
            })

        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedValues.first?.orderId).to(equal(communication0.orderId))

        try await store.add(communications: [communication1])
        await expect(receivedValues.count).toEventually(equal(2))
        expect(receivedValues.first?.orderId).to(equal(receivedValues.last?.orderId))

        cancellable.cancel()
    }

    // swiftlint:enable line_length

    // MARK: - MedicationDispense

    @MainActor
    func testSaveMedicationDispenses() async throws {
        let store = loadErxCoreDataStore()
        try await store.add(medicationDispenses: [ErxTask.Fixtures.medicationDispense])
    }

    @MainActor
    func testUpdatingMedicationDispenses() async throws {
        let store = loadErxCoreDataStore()
        var receivedValues = [[ErxMedicationDispense]]()
        var receivedCompletions = [Subscribers.Completion<LocalStoreError>]()

        // listen to any changes in store
        let cancellable = store.listAllMedicationDispenses(of: nil)
            .dropFirst() // remove the subscription call
            .sink(receiveCompletion: { completion in
                receivedCompletions.append(completion)
            }, receiveValue: { medicationDispense in
                receivedValues.append(medicationDispense)
            })

        // given: a `MedicationDispense` that has been saved
        try await store.add(medicationDispenses: [ErxTask.Fixtures.medicationDispense])

        let updatedMedicationDispense = ErxMedicationDispense(
            identifier: ErxTask.Fixtures.medicationDispense.identifier,
            taskId: ErxTask.Fixtures.medicationDispense.taskId,
            insuranceId: "Updated insurance_id",
            dosageInstruction: "Updated dosage_instructions",
            telematikId: "Updated telematik_id",
            whenHandedOver: "Updated 2021-07-23T10:55:04+02:00",
            quantity: .init(value: "updated"),
            noteText: "Updated text",
            medication: .init(
                name: "updated name",
                profile: .unknown,
                drugCategory: .btm,
                pzn: "updated pzn",
                isVaccine: true,
                amount: .init(numerator: .init(value: "42")),
                dosageForm: "updated form",
                normSizeCode: "updated does",
                batch: .init(
                    lotNumber: "updated charge num.",
                    expiresOn: "Updated 2049-07-10T10:55:04+02:00"
                ),
                packaging: "updated package",
                manufacturingInstructions: "updated manu",
                ingredients: [.init(text: "updated text",
                                    number: "updated number",
                                    form: "updated form",
                                    strength: nil,
                                    strengthFreeText: nil)]
            ),
            epaMedication: nil,
            diGaDispense: nil
        )

        // when updating the same medication dispense (when taskId is equal)
        try await store.add(medicationDispenses: [updatedMedicationDispense])

        expect(receivedValues.count) == 3
        expect(receivedValues[0].count) == 1
        expect(receivedValues[0].first) == ErxTask.Fixtures.medicationDispense
        expect(receivedValues[1].count) == 1 // must be 1 otherwise update failed
        // then verify that the same medication dispense has been updated
        expect(receivedValues[1].first) == updatedMedicationDispense

        cancellable.cancel()
    }

    @MainActor
    func testFetchingMedicationDispense() async throws {
        let store = loadErxCoreDataStore()
        // given two medicationDispenses that have been saved
        try await store.add(medicationDispenses: [
            ErxTask.Fixtures.medicationDispense,
            ErxTask.Fixtures.medicationDispenseWithPZN,
        ])

        // verify that two medicationDispenses have been in store
        var receivedValues = [ErxMedicationDispense]()
        let cancellable = store.listAllMedicationDispenses(of: nil)
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { medicationDispense in
                receivedValues.append(contentsOf: medicationDispense)
            })

        await expect(receivedValues.count).toEventually(equal(2))
        cancellable.cancel()
    }

    @MainActor
    func testFetchingMedicationDispensesWithProfileRelationship() async throws {
        // given
        let testProfile = Profile(name: "TestProfile")
        try await prepareStores(
            profiles: [testProfile],
            medicationDispenses: [ErxTask.Fixtures.medicationDispenseWithPZN]
        )
        let medicationDispense = ErxTask.Fixtures.medicationDispense

        let store = loadErxCoreDataStore()
        let task = ErxTask(identifier: medicationDispense.taskId, status: .ready, flowType: .pharmacyOnly)
        try await store.add(medicationDispenses: [ErxTask.Fixtures.medicationDispense])
        try await store
            .add(tasks: [task],
                 profileId: testProfile
                     .id) // there must be a related task with a relationship to the profil, testProfile.ide

        // when
        var receivedValues = [ErxMedicationDispense]()
        _ = store.listAllMedicationDispenses(of: testProfile.id)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { result in
                receivedValues.append(contentsOf: result)
            })

        // then the timestamp of the medicationDispense with a relationship is returned even though
        // there is a newer medicationDispense in store
        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedValues.first) == ErxTask.Fixtures.medicationDispense
        expect(try XCTUnwrap(medicationDispense.whenHandedOver?.date)) < ErxTask.Fixtures.medicationDispenseWithPZN
            .whenHandedOver!
            .date!
    }

    @MainActor
    func testListingOnlyMedicationDispenseWithRelationshipToProfile() async throws {
        // given having a profile and communications that do not belong to that profile
        let testProfile = Profile(name: "TestProfile")
        try await prepareStores(profiles: [testProfile], medicationDispenses: [ErxTask.Fixtures.medicationDispense])

        // when accessing the store with a profile and saving a communication to that profile
        let store = loadErxCoreDataStore()

        let task = ErxTask(
            identifier: ErxTask.Fixtures.medicationDispenseWithPZN.taskId,
            status: .ready,
            flowType: .pharmacyOnly
        )
        try await store.add(medicationDispenses: [ErxTask.Fixtures.medicationDispenseWithPZN])
        try await store
            .add(tasks: [task],
                 profileId: testProfile
                     .id) // there must be a related task with a relationship to the profil, testProfile.ide

        // then listing medicationDispense for that profile
        var receivedListAllValues = [[ErxMedicationDispense]]()
        let cancellable = store.listAllMedicationDispenses(of: testProfile.id)
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { medicationDispenses in
                receivedListAllValues.append(medicationDispenses)
            })

        // should only return the medicationDispense with a set relationship to that profile
        await expect(receivedListAllValues.count).toEventually(equal(1))
        expect(receivedListAllValues.first?.count) == 1
        expect(receivedListAllValues[0].first) == ErxTask.Fixtures.medicationDispenseWithPZN

        cancellable.cancel()
    }

    // MARK: - ChargeItems

    @MainActor
    func testSaveChargeItems() async throws {
        let store = loadErxCoreDataStore()
        let item = ErxSparseChargeItem(
            identifier: "id_12345",
            taskId: "task_id_12345",
            fhirData: Data(),
            enteredDate: "2023-01-12T14:42:32+00:00"
        )
        try await store.add(chargeItems: [item])

        _ = try await awaitPublisher(store.delete(of: nil, chargeItems: [item]))
    }

    @MainActor
    func testSavingSparseChargeItem() async throws {
        let store = loadErxCoreDataStore()
        // given
        let chargeItemToFetch = ErxSparseChargeItem.Fixtures.chargeItem
        try await store.add(chargeItems: [chargeItemToFetch])

        // when
        var receivedFetchResult = [ErxSparseChargeItem]()
        let cancellable = store.listAllChargeItems(of: nil)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedFetchResult = result
            })

        // then
        await expect(receivedFetchResult.first).toEventually(equal(chargeItemToFetch))

        cancellable.cancel()

        _ = try await awaitPublisher(store.delete(of: nil, chargeItems: [chargeItemToFetch]))
    }

    @MainActor
    func testUpdatingChargeItemIsRead() async throws {
        let store = loadErxCoreDataStore()
        let chargeItemInStore = ErxSparseChargeItem.Fixtures.chargeItem

        // listen to any changes in store
        var receivedValues = [[ErxSparseChargeItem]]()
        let cancellable = store.listAllChargeItems(of: nil)
            .dropFirst() // remove the subscription call
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { chargeItems in
                receivedValues.append(chargeItems)
            })

        try await store.add(chargeItems: [chargeItemInStore])

        // when updating the chargeItem
        let updatedChargeItem = ErxSparseChargeItem(
            identifier: chargeItemInStore.identifier,
            taskId: chargeItemInStore.taskId,
            fhirData: chargeItemInStore.fhirData,
            enteredDate: chargeItemInStore.enteredDate,
            isRead: true,
            medication: chargeItemInStore.medication,
            invoice: chargeItemInStore.invoice
        )

        try await store.add(chargeItems: [updatedChargeItem])

        expect(receivedValues.count) == 3
        expect(receivedValues[0].count) == 1
        expect(receivedValues[0].first) == chargeItemInStore
        expect(receivedValues[1].count) == 1 // must be 1 otherwise update failed
        // then verify that only `isRead` has been updated
        expect(receivedValues[1].first?.isRead) == true
        expect(receivedValues[1].first?.taskId) == chargeItemInStore.taskId
        expect(receivedValues[1].first?.identifier) == chargeItemInStore.identifier
        expect(receivedValues[1].first?.fhirData) == chargeItemInStore.fhirData
        expect(receivedValues[1].first?.enteredDate) == chargeItemInStore.enteredDate
        expect(receivedValues[1].first?.medication) == chargeItemInStore.medication
        expect(receivedValues[1].first?.invoice) == chargeItemInStore.invoice

        cancellable.cancel()

        _ = try await awaitPublisher(store.delete(of: nil, chargeItems: [chargeItemInStore]))
    }

    @MainActor
    func testListingOnlyChargeItemsWithRelationshipToProfile() async throws {
        // given
        let testProfile = Profile(name: "TestProfile")
        try await prepareStores(profiles: [testProfile], chargeItems: [ErxSparseChargeItem.Fixtures.chargeItem1,
                                                                       ErxSparseChargeItem.Fixtures.chargeItem2])

        // when accessing the store with a profile and saving a charge item to that profile
        let store = loadErxCoreDataStore()
        try await store.add(chargeItems: [ErxSparseChargeItem.Fixtures.chargeItem3], profileId: testProfile.id)

        // then listing tasks for that profile
        var receivedListAllValues = [[ErxSparseChargeItem]]()
        let cancellable = store.listAllChargeItems(of: testProfile.id)
            .sink(receiveCompletion: { _ in
                fail("did not expect to receive a completion")
            }, receiveValue: { result in
                receivedListAllValues.append(result)
            })

        // should only return the charge item with a set relationship to that profile
        await expect(receivedListAllValues.count).toEventually(equal(1))
        expect(receivedListAllValues.first?.count) == 1
        expect(receivedListAllValues[0].first) == ErxSparseChargeItem.Fixtures.chargeItem3

        cancellable.cancel()

        _ = try await awaitPublisher(store.delete(of: nil, chargeItems: [ErxSparseChargeItem.Fixtures.chargeItem1,
                                                                         ErxSparseChargeItem.Fixtures.chargeItem2]))
    }

    @MainActor
    func testFetchingLatestChargeItem() async throws {
        let store = loadErxCoreDataStore()
        // given
        try await store.add(chargeItems: [ErxSparseChargeItem.Fixtures.chargeItem1,
                                          ErxSparseChargeItem.Fixtures.chargeItem2])

        var receivedLatesValues = [String?]()
        // when fetching the latest `enteredDate` of all `ChargeItem`s
        _ = store.fetchLatestTimestampForChargeItems(of: nil)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { timestamp in
                receivedLatesValues.append(timestamp)
            })

        await expect(receivedLatesValues.count).toEventually(equal(1))
        // then the latest date has to be returned
        expect(receivedLatesValues.first) == ErxSparseChargeItem.Fixtures.chargeItem2.enteredDate

        // verify that two chargeItems have been in store
        var receivedValues = [[ErxSparseChargeItem]]()
        let cancellable = store.listAllChargeItems(of: nil)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { chargeItems in
                receivedValues.append(chargeItems)
            })

        await expect(receivedValues.count).toEventually(equal(1))
        expect(receivedValues[0].count) == 2

        cancellable.cancel()

        _ = try await awaitPublisher(store.delete(of: nil, chargeItems: [ErxSparseChargeItem.Fixtures.chargeItem1,
                                                                         ErxSparseChargeItem.Fixtures.chargeItem2]))
    }

    @MainActor
    func testFetchingLatestChargeItemWithProfileRelationship() async throws {
        // given
        let testProfile = Profile(name: "TestProfile")
        try await prepareStores(profiles: [testProfile], chargeItems: [ErxSparseChargeItem.Fixtures.chargeItem1,
                                                                       ErxSparseChargeItem.Fixtures.chargeItem2])

        let store = loadErxCoreDataStore()
        try await store.add(chargeItems: [ErxSparseChargeItem.Fixtures.chargeItem3], profileId: testProfile.id)

        // when
        var receivedLatesValues = [String?]()
        _ = store.fetchLatestTimestampForChargeItems(of: testProfile.id)
            .sink(receiveCompletion: { _ in
                fail("unexpected complete")
            }, receiveValue: { timestamp in
                receivedLatesValues.append(timestamp)
            })

        // then the timestamp of the charge item with a relationship is returned even though
        // there are newer events in store
        await expect(receivedLatesValues.count).toEventually(equal(1))
        expect(receivedLatesValues.first) == ErxSparseChargeItem.Fixtures.chargeItem3.enteredDate
        expect(ErxSparseChargeItem.Fixtures.chargeItem3.enteredDate?.date) < ErxSparseChargeItem.Fixtures.chargeItem1
            .enteredDate!
            .date!

        _ = try await awaitPublisher(store.delete(
            of: nil, chargeItems: [ErxSparseChargeItem.Fixtures.chargeItem1,
                                   ErxSparseChargeItem.Fixtures.chargeItem2,
                                   ErxSparseChargeItem.Fixtures.chargeItem3]
        ))
    }

    @MainActor
    func testFetchChargeItemByIDWithFullDetail() async throws {
        let store = loadErxCoreDataStore()
        // given
        let chargeItemToFetch = ErxChargeItem.Fixtures.chargeItemWithFHIRData
        try await store.add(chargeItems: [chargeItemToFetch.sparseChargeItem])

        // when
        var receivedFetchResult: ErxSparseChargeItem?
        let cancellable = store.fetchChargeItem(of: nil, by: chargeItemToFetch.identifier)
            .sink(receiveCompletion: { completion in
                expect(completion) == .finished
            }, receiveValue: { result in
                receivedFetchResult = result
            })

        // then
        await expect(receivedFetchResult?.identifier).toEventually(equal(chargeItemToFetch.identifier))
        expect(receivedFetchResult?.chargeItem) == chargeItemToFetch
        expect(receivedFetchResult?.chargeItem).to(nodiff(chargeItemToFetch))

        cancellable.cancel()

        _ = try await awaitPublisher(store.delete(of: nil, chargeItems: [chargeItemToFetch.sparseChargeItem]))
    }

    @MainActor
    private func prepareStores(
        with tasks: [ErxTask] = [],
        profiles: [Profile] = [],
        communications: [ErxTask.Communication] = [],
        medicationDispenses: [ErxMedicationDispense] = [],
        chargeItems: [ErxSparseChargeItem] = [],
        profileId: UUID? = nil
    ) async throws {
        if !profiles.isEmpty {
            try await loadProfileCoreDataStore().add(profiles: profiles)
        }
        let erxTaskStore = loadErxCoreDataStore()
        if !tasks.isEmpty {
            try await erxTaskStore.add(tasks: tasks, profileId: profileId)
        }
        if !communications.isEmpty {
            try await erxTaskStore.add(communications: communications)
        }
        if !medicationDispenses.isEmpty {
            try await erxTaskStore.add(medicationDispenses: medicationDispenses)
        }
        if !chargeItems.isEmpty {
            try await erxTaskStore.add(chargeItems: chargeItems)
        }
    }
}

extension ErxTaskCoreDataStore {
    @MainActor
    func add(tasks: [ErxTask], profileId: UUID? = nil) async throws {
        var receivedSaveCompletions = [Subscribers.Completion<LocalStoreError>]()
        var receivedSaveResults = [Bool]()

        let cancellable = save(tasks: tasks, in: profileId, updateProfileLastAuthenticated: false)
            .sink(receiveCompletion: { completion in
                receivedSaveCompletions.append(completion)
            }, receiveValue: { result in
                receivedSaveResults.append(result)
            })

        await expect(receivedSaveResults.count).toEventually(equal(1))
        expect(receivedSaveResults.last).to(beTrue())
        await expect(receivedSaveCompletions.count).toEventually(equal(1))
        expect(receivedSaveCompletions.first) == .finished

        cancellable.cancel()
    }

    @MainActor
    func add(communications: [ErxTask.Communication]) async throws {
        var receivedResults = [Bool]()
        var receivedSaveCompletions = [Subscribers.Completion<LocalStoreError>]()

        let cancellable = save(communications: communications, of: nil)
            .sink(receiveCompletion: { completion in
                receivedSaveCompletions.append(completion)
            }, receiveValue: { result in
                receivedResults.append(result)
            })

        await expect(receivedResults.count).toEventually(equal(1))
        expect(receivedResults.last) == true
        expect(receivedSaveCompletions.count) == 1
        expect(receivedSaveCompletions.first) == .finished

        cancellable.cancel()
    }

    @MainActor
    func add(medicationDispenses: [ErxMedicationDispense]) async throws {
        var receivedResults = [Bool]()
        var receivedSaveCompletions = [Subscribers.Completion<LocalStoreError>]()

        let cancellable = save(medicationDispenses: medicationDispenses)
            .sink(receiveCompletion: { completion in
                receivedSaveCompletions.append(completion)
            }, receiveValue: { result in
                receivedResults.append(result)
            })

        await expect(receivedResults.count).toEventually(equal(1))
        expect(receivedResults.last) == true
        expect(receivedSaveCompletions.count) == 1
        expect(receivedSaveCompletions.first) == .finished

        cancellable.cancel()
    }

    @MainActor
    func add(chargeItems: [ErxSparseChargeItem], profileId: UUID? = nil) async throws {
        var receivedResults = [Bool]()
        var receivedSaveCompletions = [Subscribers.Completion<LocalStoreError>]()

        let cancellable = save(chargeItems: chargeItems, of: profileId)
            .sink(receiveCompletion: { completion in
                receivedSaveCompletions.append(completion)
            }, receiveValue: { result in
                receivedResults.append(result)
            })

        await expect(receivedResults.count).toEventually(equal(1))
        expect(receivedResults.last) == true
        expect(receivedSaveCompletions.count) == 1
        expect(receivedSaveCompletions.first) == .finished

        cancellable.cancel()
    }
}

// swiftlint:enable file_length
