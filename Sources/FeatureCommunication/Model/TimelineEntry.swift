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

// swiftlint:disable file_length type_body_length

import CasePaths
import Dependencies
import eRpKit
import eRpResources
import FeatureHelpers
import Foundation
import IdentifiedCollections
import Pharmacy
import SwiftUI
import UIKit

@CasePathable
enum TimelineEntry: Equatable, Identifiable {
    case dispReq(ErxTask.Communication.Unique, DispenseRequestTile.Payload)
    /// A free-text message the user sent to the pharmacy. Shares the `.dispReq` FHIR profile with
    /// real dispense requests (see gemSpec_FD_eRp 6.5.2.1), but carries a v3 payload with
    /// `communicationType == .text` — `entries(from:pharmacy:tasks:)` uses that to tell the two
    /// apart instead of always rendering a `DispenseRequestTile`.
    case sentMessage(ErxTask.Communication.Unique, SentMessageBubbleView.Payload)
    case chargeItem(ErxChargeItem, InvoiceTile.Payload)
    case euEntry(EuCommunication, EUEntry)

    enum EUEntry: PayloadProtocol, Equatable {
        var timestamp: Date {
            payloadProtocol.timestamp
        }

        var title: String? {
            payloadProtocol.title
        }

        var text: AttributedString? {
            payloadProtocol.text
        }

        var chips: [String] {
            payloadProtocol.chips
        }

        var icon: TileIcon {
            payloadProtocol.icon
        }

        var iconColor: Color {
            payloadProtocol.iconColor
        }

        var iconBackgroundColor: Color {
            payloadProtocol.iconBackgroundColor
        }

        var payloadProtocol: PayloadProtocol {
            switch self {
            case let .createdAccessCode(payload as PayloadProtocol),
                 let .refreshedAccessCode(payload as PayloadProtocol),
                 let .deletedAccessCode(payload as PayloadProtocol),
                 let .addedTask(payload as PayloadProtocol),
                 let .removedTask(payload as PayloadProtocol),
                 let .redeemedTask(payload as PayloadProtocol),
                 let .unknown(payload as PayloadProtocol):
                return payload
            }
        }

        case createdAccessCode(EuAccessCodeTile.Payload)
        case refreshedAccessCode(EuAccessCodeTile.Payload)
        case deletedAccessCode(EuAccessCodeTile.Payload)
        case addedTask(EuTaskAddTile.Payload)
        case removedTask(EuTaskRemoveTile.Payload)
        case redeemedTask(EuTaskRedeemedTile.Payload)
        case unknown(EuAccessCodeTile.Payload)
    }

    case reply2(ReplyEntry)

    enum ReplyEntry: Equatable, Identifiable {
        case text(ErxTask.Communication.Unique, ReplyBubbleView.Payload)
        case link(ErxTask.Communication.Unique, LinkTile.Payload)
        case reservationStatus(ErxTask.Communication.Unique, ReservationStatusTile.Payload)
        case pickupCodeHR(ErxTask.Communication.Unique, PickupTile.Payload)
        case pickupCodeDMC(ErxTask.Communication.Unique, PickupTile.Payload)
        case deliveryStatus(ErxTask.Communication.Unique, DeliveryStatusTile.Payload)
        case paymentInfo(ErxTask.Communication.Unique, PaymentTile.Payload)

        /// Suffixed with a case discriminator since a single v1 communication can expand into
        /// several `ReplyEntry` cases (see `TimelineEntry.entries(from:pharmacy:tasks:)`) that would
        /// otherwise all share the same `communication.identifier`.
        var id: String {
            switch self {
            case let .text(communication, _):
                return "\(communication.identifier)-text"
            case let .link(communication, _):
                return "\(communication.identifier)-link"
            case let .reservationStatus(communication, _):
                return "\(communication.identifier)-reservationStatus"
            case let .pickupCodeHR(communication, _):
                return "\(communication.identifier)-pickupCodeHR"
            case let .pickupCodeDMC(communication, _):
                return "\(communication.identifier)-pickupCodeDMC"
            case let .deliveryStatus(communication, _):
                return "\(communication.identifier)-deliveryStatus"
            case let .paymentInfo(communication, _):
                return "\(communication.identifier)-paymentInfo"
            }
        }

        var unique: ErxTask.Communication.Unique {
            switch self {
            case let .text(communication, _),
                 let .link(communication, _),
                 let .reservationStatus(communication, _),
                 let .pickupCodeHR(communication, _),
                 let .pickupCodeDMC(communication, _),
                 let .deliveryStatus(communication, _),
                 let .paymentInfo(communication, _):
                return communication
            }
        }
    }

    init(from chargeItem: ErxChargeItem) {
        @Dependency(\.fhirDateFormatter) var fhirDateFormatter

        let timestamp = fhirDateFormatter.date(from: chargeItem.enteredDate ?? "") ?? Date()

        self = .chargeItem(chargeItem, .init(
            timestamp: timestamp,
            bodyText: AttributedString(L10n.ordDetailTxtChargeItem(chargeItem.medication?.name ?? "").text),
            state: .available(label: L10n.ordDetailBtnChargeItem.text),
            chips: chargeItem.medication?.displayName.map { [$0] } ?? []
        ))
    }

    /// - Parameter tasks: The order's related tasks, used to compute this entry's `chipTexts` right
    ///   away — a chip is only shown when the entry does not relate to all of the order's tasks.
    /// - Parameter tasks: The order's related tasks, used to compute this entry's `chipTexts` right
    ///   away — a chip is only shown when the entry does not relate to all of the order's tasks.
    ///
    /// A single `communication` can expand into more than one entry: v1 payloads carry no type
    /// discriminator, so a payload combining e.g. free text and a pickup code renders as one tile
    /// per populated concern instead of picking a single winner.
    static func entries(
        from communication: ErxTask.Communication.Unique,
        pharmacy: PharmacyLocation?,
        tasks: [ErxTask]
    ) -> [TimelineEntry] {
        switch communication.profile {
        case .dispReq:
            guard let payload = communication.payload, payload.communicationType == .text else {
                return [dispReqEntry(from: communication, pharmacy: pharmacy, tasks: tasks)]
            }
            @Dependency(\.fhirDateFormatter) var fhirDateFormatter
            let timestamp = fhirDateFormatter.date(from: communication.timestamp) ?? Date()
            return [sentMessageEntry(communication: communication, payload: payload, timestamp: timestamp)]
        case .reply:
            return replyEntries(from: communication, pharmacy: pharmacy, tasks: tasks)
        default:
            return []
        }
    }

    private static func sentMessageEntry(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        timestamp: Date
    ) -> TimelineEntry {
        .sentMessage(
            communication,
            SentMessageBubbleView.Payload(timestamp: timestamp, text: payload.attributedString)
        )
    }

    private static func dispReqEntry(
        from communication: ErxTask.Communication.Unique,
        pharmacy: PharmacyLocation?,
        tasks: [ErxTask]
    ) -> TimelineEntry {
        @Dependency(\.fhirDateFormatter) var fhirDateFormatter

        let timestamp = fhirDateFormatter.date(from: communication.timestamp) ?? Date()
        let unique = ErxTask.Communication.Unique(from: communication, tasks: tasks)

        let bodyText: AttributedString
        if let name = pharmacy?.name,
           let formattedText = try? AttributedString(markdown: L10n.ordDetailTxtSendTo(
               L10n.ordDetailTxtPresc(1).text,
               Markdown.orderPharmacy(name).link
           ).text) {
            bodyText = formattedText
        } else {
            let pharmacyName = pharmacy?.name ?? L10n.ordTxtNoPharmacyName.text
            bodyText = AttributedString(L10n.ordDetailTxtSendTo(
                L10n.ordDetailTxtPresc(1).text,
                pharmacyName
            ).text)
        }
        let type: DispenseRequestTile.Payload.DeliveryType
        switch unique.payload?.supplyOptionsType {
        case .delivery:
            type = .delivery
        case .shipment:
            type = .shipment
        default:
            type = .pickup
        }

        let payload = DispenseRequestTile.Payload(
            type: type,
            timestamp: timestamp,
            bodyText: bodyText,
            prescriptionChips: tasks.map {
                PrescriptionChip(
                    name: $0.medication?.displayName ?? "",
                    id: $0.identifier
                )
            }
        )
        return .dispReq(unique, payload)
    }

    private static func replyEntries(
        from communication: ErxTask.Communication.Unique,
        pharmacy: PharmacyLocation?,
        tasks: [ErxTask]
    ) -> [TimelineEntry] {
        guard let payload = communication.payload else { return [] }

        @Dependency(\.fhirDateFormatter) var fhirDateFormatter
        let timestamp = fhirDateFormatter.date(from: communication.timestamp) ?? Date()

        switch payload.communicationType {
        case .text:
            return [textEntry(communication: communication, payload: payload, pharmacy: pharmacy, timestamp: timestamp)]
        case .link:
            return [linkEntry(communication: communication, payload: payload, timestamp: timestamp, tasks: tasks)]
        case .reservationStatus:
            return [reservationStatusEntry(communication: communication, payload: payload, tasks: tasks)]
        case .pickupCodeHR:
            return [pickupCodeHREntry(
                communication: communication,
                payload: payload,
                timestamp: timestamp,
                tasks: tasks
            )]
        case .pickupCodeDMC:
            return [pickupCodeDMCEntry(
                communication: communication,
                payload: payload,
                timestamp: timestamp,
                tasks: tasks
            )]
        case .deliveryStatus:
            guard let entry = deliveryStatusEntry(communication: communication, pharmacy: pharmacy, tasks: tasks) else {
                return []
            }
            return [entry]
        case .paymentInfo:
            return [paymentInfoEntry(communication: communication, payload: payload, tasks: tasks)]
        case .none:
            return v1ReplyEntries(
                communication: communication,
                payload: payload,
                pharmacy: pharmacy,
                timestamp: timestamp,
                tasks: tasks
            )
        }
    }

    /// v1 payloads carry no `communicationType` discriminator, so a single payload can combine
    /// free text, HR/DMC pickup codes, and a shipment URL all at once. Instead of picking one
    /// winner (as the pre-v3 UI did), we emit one entry per populated concern; each tile embeds
    /// `infoText` on its own, so shared payload data appears in every applicable tile.
    private static func v1ReplyEntries(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        pharmacy: PharmacyLocation?,
        timestamp: Date,
        tasks: [ErxTask]
    ) -> [TimelineEntry] {
        var entries: [TimelineEntry] = []

        if let text = payload.infoText, !text.isEmpty {
            entries.append(textEntry(
                communication: communication,
                payload: payload,
                pharmacy: pharmacy,
                timestamp: timestamp
            ))
        }
        if let hrCode = payload.pickUpCodeHR, !hrCode.isEmpty {
            entries.append(pickupCodeHREntry(
                communication: communication,
                payload: payload,
                timestamp: timestamp,
                tasks: tasks
            ))
        }
        if let dmcCode = payload.pickUpCodeDMC, !dmcCode.isEmpty {
            entries.append(pickupCodeDMCEntry(
                communication: communication,
                payload: payload,
                timestamp: timestamp,
                tasks: tasks
            ))
        }
        if let url = payload.url, !url.isEmpty {
            entries.append(linkEntry(
                communication: communication,
                payload: payload,
                timestamp: timestamp,
                tasks: tasks
            ))
        }

        return entries
    }

    private static func textEntry(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        pharmacy: PharmacyLocation?,
        timestamp: Date
    ) -> TimelineEntry {
        .reply2(.text(
            communication,
            ReplyBubbleView.Payload(timestamp: timestamp, title: pharmacy?.name, text: payload.attributedString)
        ))
    }

    private static func linkEntry(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        timestamp: Date,
        tasks: [ErxTask]
    ) -> TimelineEntry {
        .reply2(.link(communication, .init(
            timestamp: timestamp,
            titleText: L10n.ordDetailSheetTitleShipment.text,
            bodyText: AttributedString(L10n.ordDetailMsgsTxtUrl.text),
            noteTitle: L10n.ordDetailShipmentLinkText.text,
            note: payload.infoText ?? "",
            url: payload.url.flatMap(URL.init(string:)),
            chips: chipTexts(for: communication, tasks: tasks)
        )))
    }

    private static func reservationStatusEntry(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        tasks: [ErxTask]
    ) -> TimelineEntry {
        .reply2(.reservationStatus(communication, .init(
            unique: communication,
            formattedText: payload.attributedString,
            chips: chipTexts(for: communication, tasks: tasks)
        )))
    }

    private static func pickupPayload(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        timestamp: Date,
        tasks: [ErxTask]
    ) -> PickupTile.Payload {
        .init(
            timestamp: timestamp,
            titleText: L10n.ordDetailSheetTitleOnPremise.text,
            bodyText: payload.attributedString,
            dmcCode: payload.pickUpCodeDMC,
            hrCode: payload.pickUpCodeHR,
            chips: chipTexts(for: communication, tasks: tasks)
        )
    }

    private static func pickupCodeHREntry(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        timestamp: Date,
        tasks: [ErxTask]
    ) -> TimelineEntry {
        .reply2(.pickupCodeHR(
            communication,
            pickupPayload(communication: communication, payload: payload, timestamp: timestamp, tasks: tasks)
        ))
    }

    private static func pickupCodeDMCEntry(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        timestamp: Date,
        tasks: [ErxTask]
    ) -> TimelineEntry {
        .reply2(.pickupCodeDMC(
            communication,
            pickupPayload(communication: communication, payload: payload, timestamp: timestamp, tasks: tasks)
        ))
    }

    private static func deliveryStatusEntry(
        communication: ErxTask.Communication.Unique,
        pharmacy: PharmacyLocation?,
        tasks: [ErxTask]
    ) -> TimelineEntry? {
        guard let deliveryPayload = DeliveryStatusTile.Payload(
            unique: communication,
            pharmacy: pharmacy,
            chips: chipTexts(for: communication, tasks: tasks)
        ) else {
            return nil
        }
        return .reply2(.deliveryStatus(communication, deliveryPayload))
    }

    private static func paymentInfoEntry(
        communication: ErxTask.Communication.Unique,
        payload: ErxTask.Communication.Payload,
        tasks: [ErxTask]
    ) -> TimelineEntry {
        .reply2(.paymentInfo(communication, .init(
            unique: communication,
            formattedText: payload.attributedString,
            chips: chipTexts(for: communication, tasks: tasks)
        )))
    }

    /// A `.reply`/`.reply2` entry only shows a chip when it does not relate to all of the order's
    /// tasks — otherwise there's nothing to disambiguate it from the others. `.text` never shows
    /// chips since `ReplyBubbleView` has no chip UI.
    private static func chipTexts(for communication: ErxTask.Communication.Unique, tasks: [ErxTask]) -> [String] {
        let relatedTasks = tasks.filter { task in communication.taskIds.contains(task.identifier) }
            .compactMap { $0.medication?.displayName }
        if relatedTasks.count > 1, relatedTasks.count == tasks.count {
            return []
        }
        return relatedTasks
    }

    var id: String {
        switch self {
        case let .dispReq(communication, _):
            return communication.identifier
        case let .sentMessage(communication, _):
            return communication.identifier
        case let .chargeItem(chargeItem, _):
            return chargeItem.identifier
        case let .euEntry(communication, _):
            return communication.id.uuidString
        case let .reply2(entry):
            return entry.id
        }
    }

    var lastUpdated: String {
        switch self {
        case let .dispReq(_, payload as PayloadProtocol),
             let .sentMessage(_, payload as PayloadProtocol),
             let .euEntry(_, payload as PayloadProtocol):
            return dateToString(date: payload.timestamp) ?? ""
        case let .reply2(entry):
            // `entry.unique.timestamp` is the raw FHIR string, which can carry fractional seconds
            // or a non-UTC offset — round-trip it through the same UTC-normalized formatting as
            // the other cases so all of them remain lexically comparable.
            @Dependency(\.fhirDateFormatter) var fhirDateFormatter
            let date = fhirDateFormatter.date(from: entry.unique.timestamp)
            return dateToString(date: date) ?? entry.unique.timestamp
        case let .chargeItem(chargeItem, _):
            return chargeItem.enteredDate ?? ""
        }
    }

    var isRead: Bool {
        switch self {
        case let .dispReq(communication, _):
            return communication.isRead
        case let .sentMessage(communication, _):
            return communication.isRead
        case let .reply2(entry):
            return entry.unique.isRead
        case let .chargeItem(chargeItem, _):
            return chargeItem.isRead
        case let .euEntry(communication, _):
            return communication.isRead
        }
    }

    var text3: String {
        switch self {
        case let .dispReq(_, payload as PayloadProtocol),
             let .sentMessage(_, payload as PayloadProtocol),
             let .chargeItem(_, payload as PayloadProtocol),
             let .euEntry(_, payload as PayloadProtocol):
            return payload.text.map { String($0.characters[...]) } ?? ""
        case let .reply2(entry):
            switch entry {
            case let .text(_, payload as PayloadProtocol),
                 let .link(_, payload as PayloadProtocol),
                 let .reservationStatus(_, payload as PayloadProtocol),
                 let .pickupCodeHR(_, payload as PayloadProtocol),
                 let .pickupCodeDMC(_, payload as PayloadProtocol),
                 let .deliveryStatus(_, payload as PayloadProtocol),
                 let .paymentInfo(_, payload as PayloadProtocol):
                return payload.text.map { String($0.characters[...]) } ?? ""
            }
        }
    }
}

extension ErxTask.Communication.Payload {
    var attributedString: AttributedString? {
        if let text = infoText, !text.isEmpty {
            @Dependency(\.dataDetector) var dataDetector: DataDetector
            // Replace all detected phone numbers with markdown links
            var formattedText = text
            if let numbers = try? dataDetector.phoneNumbers(text), !numbers.isEmpty {
                for number in numbers {
                    let formattedNumber = TimelineEntry.Markdown.phoneNumber(number).link
                    formattedText = formattedText.replacingOccurrences(of: number, with: formattedNumber)
                }
            }
            if let attributedText = try? AttributedString(markdown: formattedText) {
                return attributedText
            }
        }
        return nil
    }
}

extension TimelineEntry {
    /// Pharmacy replies are rendered as a chat bubble, all other entries as a notification card.
    var isReplyMessage: Bool {
        switch self {
        case .reply2(.text), .sentMessage:
            return true
        case .reply2:
            return false
        case .dispReq, .chargeItem, .euEntry:
            return false
        }
    }

    /// Centered title shown on notification cards. `nil` when the entry carries its title inline.
    var title: String? {
        switch self {
        case .dispReq:
            return L10n.ordDetailTxtOrderPlacedTitle.text
        case .chargeItem:
            return L10n.ordDetailTxtInvoiceReceivedTitle.text
        case .reply2, .euEntry, .sentMessage:
            return nil
        }
    }

    struct Timeline<T> {
        let value: T
        let name: String
    }

    enum Markdown: Equatable {
        case orderPharmacy(_ name: String)
        case phoneNumber(_ name: String)

        var link: String {
            switch self {
            case let .orderPharmacy(name):
                return "[\(name)](screen://OrderPharmacyView)"
            case let .phoneNumber(number):
                let rawNumber = number.filter { $0.isWholeNumber || $0 == "+" }
                return "[\(number)](tel:\(rawNumber))"
            }
        }
    }

    /// Formats a `Date` as a fixed-offset (UTC) ISO-8601-like string so it can be lexically
    /// compared against the raw FHIR timestamp strings used elsewhere in `lastUpdated` (which are
    /// always UTC). `DateFormatter` defaults to the device's local timezone, which — mixed with
    /// UTC-based raw strings — silently broke chronological sorting across cases.
    func dateToString(date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssxxx"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    static func countryFlag(from code: String?) -> String {
        guard let code else { return "" }
        return code.uppercased()
            .unicodeScalars
            .compactMap { UnicodeScalar(127_397 + $0.value) }
            .reduce(into: "") { $0.unicodeScalars.append($1) }
    }
}

// swiftlint:enable file_length type_body_length
