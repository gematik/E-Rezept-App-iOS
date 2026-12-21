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
import eRpResources
import eRpStyleKit
import SwiftUI

/// The order state shown in the status chip of a message list row.
///
/// The cases and their colours come from the message list design. `notAvailable` is the only
/// error state; `collected` and `delivered` are the terminal ones and render with a leading
/// checkmark.
enum OrderChipStatus: Equatable {
    /// Sent to the pharmacy, no reply yet ("Warte auf Antwort" in the design's state legend).
    case ordered
    case packing
    case readyForPickup
    case readyForPickupNextDay
    case inTransport
    case shipped
    case notAvailable
    case collected
    case delivered
    /// EU only: an access code was issued or refreshed.
    case accessCodeIssued
    /// EU only: a prescription was handed to the foreign pharmacy.
    case processing
    /// EU only terminal state.
    case redeemed

    var label: String {
        switch self {
        case .ordered: return "Bestellt"
        case .packing: return "Wird verpackt"
        case .readyForPickup: return "Abholbereit"
        case .readyForPickupNextDay: return "Morgen abholbereit"
        case .inTransport: return "Auf dem Weg"
        case .shipped: return "Versendet"
        case .notAvailable: return "Nicht lieferbar"
        case .collected: return "Abgeholt"
        case .delivered: return "Geliefert"
        case .accessCodeIssued: return "Code ausgestellt"
        case .processing: return "Wird bearbeitet"
        case .redeemed: return "Eingelöst"
        }
    }

    /// Terminal states render with a leading checkmark and in neutral colours.
    var isCompleted: Bool {
        switch self {
        case .collected, .delivered, .redeemed: return true
        default: return false
        }
    }

    var foregroundColor: Color {
        switch self {
        case .ordered: return Colors.primary900
        case .packing, .readyForPickup, .readyForPickupNextDay, .inTransport, .shipped,
             .accessCodeIssued, .processing:
            return Colors.secondary900
        case .notAvailable: return Colors.red900
        case .collected, .delivered, .redeemed: return Colors.systemLabelSecondary
        }
    }

    var backgroundColor: Color {
        switch self {
        case .ordered: return Colors.primary100
        case .packing, .readyForPickup, .readyForPickupNextDay, .inTransport, .shipped,
             .accessCodeIssued, .processing:
            return Colors.secondary100
        case .notAvailable: return Colors.red100
        case .collected, .delivered, .redeemed: return Colors.systemBackgroundSecondary
        }
    }
}

extension EuOrder {
    /// The state shown in the row's status chip, derived from the newest EU communication.
    ///
    /// `nil` for events the design does not cover (`deletedAccessCode`, `removedTask`), in which
    /// case the row keeps its timeline summary rather than inventing a label.
    var chipStatus: OrderChipStatus {
        let latest = communications.max { ($0.timestamp ?? .distantPast) < ($1.timestamp ?? .distantPast) }
        switch latest?.eventType {
        case .createdAccessCode, .refreshedAccessCode:
            return .accessCodeIssued
        case .redeemedTask:
            return .redeemed
        case .addedTask, .removedTask, .deletedAccessCode, .unknown, .none:
            return .processing
        }
    }

    /// The full chip text, e.g. `Code ausgestellt • 1 Rezept`.
    var chipText: String {
        var parts = [chipStatus.label]
        if tasksCount > 0 {
            parts.append(L10n.ordListStatusCount(tasksCount).text)
        }
        return parts.joined(separator: " • ")
    }
}

extension RedeemOption {
    /// How the redeem option is named in the status chip.
    var chipLabel: String {
        switch self {
        case .onPremise: return "Abholung"
        case .delivery: return "Bote"
        case .shipment: return "Versand"
        }
    }
}

extension Order {
    /// The redeem option the order was placed with.
    ///
    /// `supplyOptionsType` only exists on v1 payloads — the decoder hard-nils it for v3 — so this
    /// normally resolves via the dispense request the app itself sent. When even that is absent, a
    /// reservation status still implies an on-premise pickup.
    var redeemOption: RedeemOption? {
        let explicit = communications
            .sorted { $0.timestamp > $1.timestamp }
            .compactMap(\.payload?.supplyOptionsType)
            .first
        if let explicit {
            return explicit
        }
        return latestReply?.payload?.readyForCollection != nil ? .onPremise : nil
    }

    /// The newest pharmacy reply, which carries the current status.
    var latestReply: ErxTask.Communication? {
        communications
            .filter { $0.profile == .reply }
            .max { $0.timestamp < $1.timestamp }
    }

    /// The state shown in the row's status chip, derived from the newest pharmacy reply.
    var chipStatus: OrderChipStatus {
        let option = redeemOption

        // An invoice means the prescription was dispensed, which the reply payloads do not model
        // for on-premise pickup — there is no "collected" case in `ReadyForCollection`.
        if !chargeItems.isEmpty {
            return option == .onPremise ? .collected : .delivered
        }

        guard let payload = latestReply?.payload else {
            return .ordered
        }

        if let readyForCollection = payload.readyForCollection {
            switch readyForCollection {
            case .immediately, .sameDay:
                return .readyForPickup
            case .nextDay, .nextDayAM, .nextDayPM:
                return .readyForPickupNextDay
            case .notAvailable:
                return .notAvailable
            case .unknown:
                return .ordered
            }
        }

        if let deliveryStatus = payload.deliveryStatus {
            switch deliveryStatus {
            case .preparedWaiting:
                return .packing
            case .inTransport:
                return option == .shipment ? .shipped : .inTransport
            case .delivered:
                return option == .onPremise ? .collected : .delivered
            case .incident:
                return .notAvailable
            }
        }

        return .ordered
    }

    /// The full chip text, e.g. `Abholbereit • Abholung • 1 Rezept`.
    var chipText: String {
        var parts = [chipStatus.label]
        if let option = redeemOption {
            parts.append(option.chipLabel)
        }
        if tasksCount > 0 {
            parts.append(L10n.ordListStatusCount(tasksCount).text)
        }
        return parts.joined(separator: " • ")
    }
}
