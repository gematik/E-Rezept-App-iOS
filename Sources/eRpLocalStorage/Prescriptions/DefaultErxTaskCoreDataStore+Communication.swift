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
import CoreData
import eRpKit

/// Communication related local store interfaces
extension DefaultErxTaskCoreDataStore {
    /// Fetch the most recent `timestamp` of all `Communication`s
    /// - Parameter profileId: The profile identifier to which the item belongs to or nil if all data should be
    /// considered
    public func fetchLatestTimestampForCommunications(of profileId: UUID?) -> AnyPublisher<String?, LocalStoreError> {
        let request: NSFetchRequest<ErxTaskCommunicationEntity> = ErxTaskCommunicationEntity.fetchRequest()
        request.fetchLimit = 1
        request.sortDescriptors = [NSSortDescriptor(
            key: #keyPath(ErxTaskCommunicationEntity.timestamp),
            ascending: false
        )]
        if let identifier = profileId {
            request.predicate = NSPredicate(
                format: "%K == %@",
                argumentArray: [#keyPath(ErxTaskCommunicationEntity.task.profile.identifier), identifier]
            )
        }
        return coreDataCrudable.fetch(request)
            .map { $0.first?.timestamp }
            .eraseToAnyPublisher()
    }

    /// List all communications for the given profile contained in the store
    /// - Parameter profileId: The profile identifier to which the item belongs to or nil if all data should be
    /// considered
    /// - Parameter profile: Filters for the passed Profile type
    /// - Returns: array of the fetched communications or error
    public func listAllCommunications(
        for profile: ErxTask.Communication.Profile
    ) -> AnyPublisher<[ErxTask.Communication], LocalStoreError> {
        let request: NSFetchRequest<ErxTaskCommunicationEntity> = ErxTaskCommunicationEntity.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(key: #keyPath(ErxTaskCommunicationEntity.timestamp),
                                                    ascending: false)]
        var subPredicates = [NSPredicate]()
        if !profile.isAll {
            let comProfile = NSPredicate(
                format: "%K == %@",
                #keyPath(ErxTaskCommunicationEntity.profile),
                profile.rawValue
            )
            subPredicates.append(comProfile)
        }
        // exclude communications from DiGas  .taskId.hasPrefix("162.")
        let taskIdPredicate = NSPredicate(
            format: "NOT (%K BEGINSWITH %@)",
            #keyPath(ErxTaskCommunicationEntity.taskId),
            "162."
        )
        subPredicates.append(taskIdPredicate)
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: subPredicates)
        return coreDataCrudable.fetch(request)
            .map { list in
                list.map(ErxTask.Communication.init(entity:))
            }
            .eraseToAnyPublisher()
    }

    /// Returns all unread communications for the given profile
    /// - Parameter profileId: The profile identifier to which the item belongs to or nil if all data should be
    /// considered
    /// - Parameter profile: profile for which you want to have the count
    public func allUnreadCommunications(
        of profileId: UUID?,
        for profile: ErxTask.Communication.Profile
    ) -> AnyPublisher<[ErxTask.Communication], LocalStoreError> {
        let request: NSFetchRequest<ErxTaskCommunicationEntity> = ErxTaskCommunicationEntity.fetchRequest()
        request.sortDescriptors = []
        var predicates = [NSPredicate]()
        let isNotReadPredicate = NSCompoundPredicate(
            orPredicateWithSubpredicates: [
                NSPredicate(
                    format: "%K == %d",
                    #keyPath(ErxTaskCommunicationEntity.isRead),
                    false
                ),
                NSPredicate(
                    format: "%K == nil",
                    #keyPath(ErxTaskCommunicationEntity.isRead)
                ),
            ]
        )
        predicates.append(isNotReadPredicate)
        if let identifier = profileId {
            let profilePredicate = NSPredicate(
                format: "%K == %@",
                argumentArray: [#keyPath(ErxTaskCommunicationEntity.task.profile.identifier), identifier]
            )
            predicates.append(profilePredicate)
        }
        if !profile.isAll {
            let profilePredicate = NSPredicate(
                format: "%K == %@",
                #keyPath(ErxTaskCommunicationEntity.profile),
                profile.rawValue
            )
            predicates.append(profilePredicate)
        }
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        return coreDataCrudable.fetch(request)
            .map { list in
                list.map(ErxTask.Communication.init(entity:))
            }
            .eraseToAnyPublisher()
    }

    // swiftlint:disable function_body_length

    /// Creates or updates the passes sequence of `ErxTaskCommunication`s
    /// - Parameter profileId: The profile identifier to which the item belongs to or nil if all data should be
    /// considered
    /// - Parameter communications: Array of communications that should be stored
    /// - Returns: `true` if save operation was successful
    public func save(communications: [ErxTask.Communication],
                     of profileId: UUID?) -> AnyPublisher<Bool, LocalStoreError> {
        coreDataCrudable.save(mergePolicy: .error) { [weak self] moc in
            _ = communications.map { erxTaskCommunication -> ErxTaskCommunicationEntity in
                let request: NSFetchRequest<ErxTaskCommunicationEntity> = ErxTaskCommunicationEntity
                    .fetchRequest()
                request.predicate = NSPredicate(
                    format: "%K == %@",
                    #keyPath(ErxTaskCommunicationEntity.identifier),
                    erxTaskCommunication.identifier
                )

                if let updatedCommunicationEntity = try? moc.fetch(request).first {
                    // only update property isRead if it changes to true
                    if !updatedCommunicationEntity.isRead {
                        updatedCommunicationEntity.isRead = erxTaskCommunication.isRead
                    }
                    // isArchived travels in both directions, since a message can be marked as
                    // completed and then be reopened again
                    if let archived = erxTaskCommunication.archived {
                        updatedCommunicationEntity.isArchived = archived
                    }
                    return updatedCommunicationEntity
                } else {
                    let newCommunicationEntity = ErxTaskCommunicationEntity.from(
                        communication: erxTaskCommunication,
                        in: moc
                    )

                    // stores the oderId of a dispReq communication in the related reply communication
                    // swiftlint:disable:next todo
                    // FIXME: This is potentially broken. Currently it`s possible to redeem a task several times.
                    // That can cause a wrong match between the dispReq and the reply
                    if newCommunicationEntity.profile == ErxTask.Communication.Profile.reply.rawValue
                        || newCommunicationEntity.profile == ErxTask.Communication.Profile.diga.rawValue {
                        // check if in the new communications is also the related disp req
                        var communicationDispReq = communications
                            .first { $0.profile == .dispReq &&
                                $0.taskId == newCommunicationEntity.taskId &&
                                $0.telematikId == newCommunicationEntity.telematikId
                            }
                        if communicationDispReq == nil {
                            communicationDispReq = self?.fetchCommunication(
                                of: profileId,
                                for: .dispReq,
                                with: erxTaskCommunication.taskId,
                                telematikId: erxTaskCommunication.telematikId,
                                on: moc
                            )
                        }
                        newCommunicationEntity.orderId = communicationDispReq?.orderId
                    }

                    let requestTask: NSFetchRequest<ErxTaskEntity> = ErxTaskEntity.fetchRequest()
                    requestTask.predicate = NSPredicate(
                        format: "%K == %@",
                        #keyPath(ErxTaskEntity.identifier),
                        erxTaskCommunication.taskId
                    )
                    let taskEntity = try? moc.fetch(requestTask).first
                    taskEntity?.addToCommunications(newCommunicationEntity)
                    return newCommunicationEntity
                }
            }
        }
    }

    // swiftlint:enable function_body_length

    private func fetchCommunication(of profileId: UUID?,
                                    for profile: ErxTask.Communication.Profile,
                                    with taskId: ErxTask.ID,
                                    telematikId: String,
                                    on moc: NSManagedObjectContext) -> ErxTask.Communication? {
        let request: NSFetchRequest<ErxTaskCommunicationEntity> = ErxTaskCommunicationEntity.fetchRequest()

        var predicates = [NSPredicate]()
        if let identifier = profileId {
            let profilePredicate = NSPredicate(
                format: "%K == %@",
                argumentArray: [#keyPath(ErxTaskCommunicationEntity.task.profile.identifier), identifier]
            )
            predicates.append(profilePredicate)
        }
        let communicationPredicate = NSPredicate(
            format: "%K == %@ AND %K == %@ AND %K == %@",
            argumentArray: [
                #keyPath(ErxTaskCommunicationEntity.taskId),
                taskId,
                #keyPath(ErxTaskCommunicationEntity.telematikId),
                telematikId,
                #keyPath(ErxTaskCommunicationEntity.profile),
                profile.rawValue,
            ]
        )
        predicates.append(communicationPredicate)
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        let entity = try? moc.fetch(request).first
        return entity.map(ErxTask.Communication.init(entity:))
    }
}
