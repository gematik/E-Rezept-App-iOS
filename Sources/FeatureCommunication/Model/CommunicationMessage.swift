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
import ComposableArchitecture
import eRpKit
import eRpResources
import Foundation
import Pharmacy
import UIKit

public enum CommunicationMessage: Identifiable, Equatable {
    case order(Order)
    case internalCommunication(InternalCommunication)
    case euOrder(EuOrder)

    public var id: String {
        switch self {
        case let .order(order):
            return order.id
        case let .internalCommunication(message):
            return message.id
        case let .euOrder(euOrder):
            return euOrder.id
        }
    }

    var title: String {
        switch self {
        case let .order(order):
            return order.pharmacy?.name ?? L10n.ordTxtNoPharmacyName.text
        case let .internalCommunication(message):
            return message.sender
        case .euOrder:
            return L10n.ordTxtEuTitle.text
        }
    }

    var timelineEntries: [TimelineEntry] {
        switch self {
        case let .order(order):
            return order.timelineEntries
        case .internalCommunication:
            return []
        case let .euOrder(euOrder):
            return euOrder.timelineEntries
        }
    }

    /// Builds the `InternalMessageTile` payload for a single internal message: a sparkles icon for
    /// the welcome note (version `0.0.0`), otherwise a centered version chip, and the markdown text.
    static func internalCommunicationPayload(from message: InternalCommunication.Message) -> InternalMessageTile
        .Payload {
        let header: InternalMessageTile.Payload.Header
        if message.version == "0.0.0" {
            header = .icon
        } else {
            header = .chip(L10n.internMsgChangeLogChip(message.version).text)
        }

        return .init(
            timestamp: message.timestamp,
            header: header,
            title: nil,
            text: internalCommunicationText(from: message)
        )
    }

    private static func internalCommunicationText(from message: InternalCommunication.Message) -> AttributedString {
        guard var attributedString = (try? AttributedString(
            markdown: message.text,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )), message.id != "1" else {
            return AttributedString(message.text)
        }
        let paragraphStyle = NSMutableParagraphStyle()
        let text = NSMutableAttributedString(attributedString)
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length),
                                 options: [.reverse]) { attributes, range, _ in
            var newAttributes = attributes
            if let presentationIntents = attributes[.presentationIntentAttributeName] as? PresentationIntent {
                var insertThingy = ""
                for presentationIntent in presentationIntents.components {
                    switch presentationIntent.kind {
                    case .paragraph:
                        break
                    case .orderedList:
                        break
                    case .unorderedList:
                        insertThingy = "\n-. "
                        paragraphStyle.firstLineHeadIndent = 10.0
                        paragraphStyle.headIndent = 28.5

                        newAttributes[.paragraphStyle] = paragraphStyle
                    case let .listItem(ordinal: index):
                        // For formatting the first listItem needs two \n
                        if index == 1 {
                            insertThingy = "\n\n\(index). "
                        } else {
                            insertThingy = "\n\(index). "
                        }
                        // 1. Zeile
                        paragraphStyle.firstLineHeadIndent = 10.0
                        // n. Zeile
                        paragraphStyle.headIndent = 28.5

                        paragraphStyle.paragraphSpacingBefore = 0.0
                        paragraphStyle.paragraphSpacing = 0.0
                        paragraphStyle.lineBreakMode = .byWordWrapping
                        paragraphStyle
                            .tabStops = [NSTextTab(textAlignment: .left, location: 20.0, options: [:])]

                        newAttributes[.paragraphStyle] = paragraphStyle
                    default:
                        break
                    }
                }
                text.insert(NSAttributedString(string: insertThingy), at: range.location)
                text.setAttributes(
                    newAttributes,
                    range: NSRange(location: range.location, length: range.length + insertThingy.count)
                )
            }
        }
        return attributedString
    }

    var latestMessage: AttributedString {
        switch self {
        case let .order(order):
            return AttributedString(order.latestMessage)
        case let .internalCommunication(message):
            if let attributedText = try? AttributedString(markdown: message.latestMessage) {
                return attributedText
            }
            return AttributedString(message.latestMessage)
        case let .euOrder(euOrder):
            if let attributedString = try? AttributedString(
                markdown: euOrder.latestMessage,
                options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            ) {
                return attributedString
            }
            return AttributedString(euOrder.latestMessage)
        }
    }

    var order: Order? {
        switch self {
        case let .order(order):
            return order
        case .internalCommunication,
             .euOrder:
            return nil
        }
    }

    var euOrder: EuOrder? {
        switch self {
        case let .euOrder(euOrder):
            return euOrder
        case .order,
             .internalCommunication:
            return nil
        }
    }

    var lastUpdated: String {
        switch self {
        case let .order(order):
            return order.lastUpdated
        case let .internalCommunication(message):
            return message.latestUpdate?.fhirFormattedString(with: .yearMonthDayTimeMilliSeconds) ?? ""
        case let .euOrder(euOrder):
            return euOrder.lastUpdated
        }
    }

    /// `true` once the user marked this message as completed.
    var isArchived: Bool {
        switch self {
        case let .order(order):
            return order.isArchived
        case let .internalCommunication(message):
            return message.isArchived
        case let .euOrder(euOrder):
            return euOrder.isArchived
        }
    }

    /// Marks this message as completed or open again.
    mutating func setArchived(_ isArchived: Bool) {
        switch self {
        case var .order(order):
            order.setArchived(isArchived)
            self = .order(order)
        case var .internalCommunication(message):
            message.isArchived = isArchived
            self = .internalCommunication(message)
        case var .euOrder(euOrder):
            euOrder.setArchived(isArchived)
            self = .euOrder(euOrder)
        }
    }

    var hasUnreadMessages: Bool {
        switch self {
        case let .order(order):
            return order.hasUnreadEntries
        case let .internalCommunication(message):
            return message.hasUnreadMessages
        case let .euOrder(euOrder):
            return euOrder.hasUnreadEntries
        }
    }

    var tasksCount: Int {
        switch self {
        case let .order(order):
            return order.tasksCount
        case let .euOrder(euOrder):
            return euOrder.tasksCount
        case .internalCommunication:
            return 0
        }
    }
}
