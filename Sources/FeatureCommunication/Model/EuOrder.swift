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
import eRpResources
import Foundation
import IdentifiedCollections
import Pharmacy

extension EuCommunication {
    var tileState: EuAccessCodeTile.Payload.State {
        @Dependency(\.date) var date
        if euAccessCode?.accessCode != nil,
           let validUntil = euAccessCode?.validUntil, date.now < validUntil {
            return .active
        }
        return .none
    }
}

extension TimelineEntry.EUEntry {
    static func from(euCommunication: EuCommunication, chips: [String]) -> Self {
        let timestamp = euCommunication.timestamp ?? Date()
        let (title, body) = EuOrder.euCommunicationMessage(communication: euCommunication)

        switch euCommunication.eventType {
        case .createdAccessCode:
            return TimelineEntry.EUEntry.createdAccessCode(
                .init(timestamp: timestamp, titleText: title, bodyText: body, state: euCommunication.tileState)
            )
        case .refreshedAccessCode:
            return TimelineEntry.EUEntry.refreshedAccessCode(
                .init(timestamp: timestamp, titleText: title, bodyText: body, state: euCommunication.tileState)
            )
        case .deletedAccessCode:
            return TimelineEntry.EUEntry.deletedAccessCode(
                .init(timestamp: timestamp, titleText: title, bodyText: body, state: euCommunication.tileState)
            )
        case .addedTask:
            return .addedTask(
                .init(timestamp: timestamp, titleText: title, bodyText: body, chips: chips)
            )
        case .removedTask:
            return .removedTask(
                .init(timestamp: timestamp, titleText: title, bodyText: body)
            )
        case .redeemedTask:
            return .redeemedTask(
                .init(timestamp: timestamp, titleText: title, bodyText: body)
            )
        case .unknown:
            return .unknown(
                .init(timestamp: timestamp, titleText: title, bodyText: body, state: euCommunication.tileState)
            )
        }
    }
}

public struct EuOrder: Identifiable, Equatable {
    static let unknownOrderId = "unknown"
    static let unknownCountryCode = "unknownCountryCode"

    let orderId: String
    public var id: String {
        orderId
    }

    let countryCode: String
    var communications: IdentifiedArrayOf<EuCommunication>
    let erxTasks: [ErxTask] // Task events are missing, related tasks + task events
    let lastUpdated: String
    let tasksCount: Int
    let timelineEntries: [TimelineEntry]

    init(
        orderId: String,
        communications: IdentifiedArrayOf<EuCommunication>,
        countryCode: String,
        erxTasks: [ErxTask]
    ) {
        self.orderId = orderId
        self.erxTasks = erxTasks
        self.countryCode = countryCode
        self.communications = communications
        // Transform Date into FHIR-DateString else the sorting is wrong later on
        @Dependency(\.fhirDateFormatter) var formatter: FHIRDateFormatter
        lastUpdated = {
            let communicationsTimestamps = communications.compactMap(\.timestamp)
            guard let date = communicationsTimestamps.max() else {
                return ""
            }
            return formatter.stringWithLongUTCTimeZone(from: date)
        }()
        tasksCount = erxTasks.count
        timelineEntries = {
            let displayedCommunications = IdentifiedArray(uniqueElements: communications)
            var timelineEntries: [TimelineEntry] = []
            // Set Chiptext for EuCommunications that have an taskId
            timelineEntries.append(contentsOf: displayedCommunications.map { item in
                if item.euAccessCode == nil,
                   let chipText = erxTasks.first(where: { $0.identifier == item.taskId })?.medication?.displayName {
                    return TimelineEntry.euEntry(
                        item,
                        TimelineEntry.EUEntry.from(euCommunication: item, chips: [chipText])
                    )
                }
                return TimelineEntry.euEntry(
                    item,
                    TimelineEntry.EUEntry.from(euCommunication: item, chips: [])
                )
            })
            return timelineEntries.sorted { $0.lastUpdated > $1.lastUpdated }
        }()
    }

    var euAccessCode: EuAccessCode? {
        communications.first { $0.euAccessCode != nil }?.euAccessCode
    }

    var latestMessage: String {
        timelineEntries.first?.text3 ?? ""
    }

    var hasUnreadEntries: Bool {
        communications.contains { !$0.isRead }
    }

    /// `true` once the user marked this order as completed.
    var isArchived: Bool {
        !communications.isEmpty && communications.allSatisfy(\.isArchived)
    }

    /// Marks every communication of this order as archived or open.
    mutating func setArchived(_ isArchived: Bool) {
        for id in communications.ids {
            communications[id: id]?.isArchived = isArchived
        }
    }

    static func euCommunicationMessage(communication: EuCommunication) -> (String, AttributedString) {
        var body = ""
        var header = ""
        let code = communication.euAccessCode?.countryCode ?? L10n.ordDetailMsgsTxtUnknownCountry.text
        let local = Locale(identifier: Bundle.module.preferredLocalizations.first ?? "de_DE")
        let countryName = local.localizedString(forRegionCode: code) ?? L10n.ordDetailMsgsTxtUnknownCountry.text
        switch communication.eventType {
        case .createdAccessCode:
            body = L10n.ordDetailMsgsTxtEuCodeBody(countryName).text

            if let validUntil = communication.euAccessCode?.validUntil {
                @Dependency(\.uiDateFormatter) var uiFormatter
                let formattedDate = uiFormatter.timeOnlyFormatter.string(from: validUntil)

                @Dependency(\.date) var date
                let valid = validUntil > date.now

                let message = valid ? L10n.ordDetailMsgsTxtCodeValidBody(countryName, formattedDate).text : L10n
                    .ordDetailMsgsTxtCodeInvalidBody(countryName, formattedDate).text
                body.append(message)
            }

            header = L10n.ordDetailMsgsTxtCreateHeader(countryName, TimelineEntry.countryFlag(from: code)).text
        case .refreshedAccessCode:
            body = L10n.ordDetailMsgsTxtEuCodeBody(countryName).text

            if let validUntil = communication.euAccessCode?.validUntil {
                @Dependency(\.uiDateFormatter) var uiFormatter
                let formattedDate = uiFormatter.timeOnlyFormatter.string(from: validUntil)

                @Dependency(\.date) var date
                let valid = validUntil > date.now

                let message = valid ? L10n.ordDetailMsgsTxtCodeValidBody(countryName, formattedDate).text : L10n
                    .ordDetailMsgsTxtCodeInvalidBody(countryName, formattedDate).text
                body.append(message)
            }

            header = L10n.ordDetailMsgsTxtEuRefreshHeader.text
        case let .deletedAccessCode(origin):
            body = L10n.ordDetailMsgsTxtEuCodeBody(countryName).text
            body.append(L10n.ordDetailMsgsTxtEuDeleteBody(countryName).text)

            if origin == .created {
                header = L10n.ordDetailMsgsTxtCreateHeader(countryName, TimelineEntry.countryFlag(from: code)).text
            } else {
                header = L10n.ordDetailMsgsTxtEuRefreshHeader.text
            }
        case .addedTask:
            header = L10n.ordDetailMsgsTxtEuAddHeader.text
            body = L10n.ordDetailMsgsTxtEuAddBody.text
        case .removedTask:
            header = L10n.ordDetailMsgsTxtEuRemoveHeader.text
            body = L10n.ordDetailMsgsTxtEuRemoveBody.text
        case .redeemedTask,
             .unknown:
            header = L10n.ordDetailMsgsTxtEuUnknownHeader.text
            body = L10n.ordDetailMsgsTxtEuUnknownBody.text
        }

        return (header, AttributedString(body))
//        return AttributedString("**\(header)**\n\(body)")
    }
}

extension EuOrder: Comparable {
    public static func <(lhs: EuOrder, rhs: EuOrder) -> Bool {
        lhs.lastUpdated > rhs.lastUpdated
    }
}
