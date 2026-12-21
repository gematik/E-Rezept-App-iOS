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
import Dependencies
import eRpKit
import eRpResources
import eRpStyleKit
import FeatureHelpers
import Foundation
import SwiftUI
import UIKit

struct ReservationStatusTile: View {
    let payload: Payload
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let timestamp: Date
        let reservationStatus: ErxTask.Communication.Payload.ReadyForCollection
        let text: AttributedString?
        let chips: [String]

        var title: String? {
            reservationStatus.title.text
        }

        var icon: TileIcon {
            .systemName(reservationStatus.icon)
        }

        var iconColor: Color {
            reservationStatus.fgColor
        }

        var iconBackgroundColor: Color {
            reservationStatus.bgColor
        }
    }

    var body: some View {
        CommunicationTile(payload: payload, action: action) {
            Text(payload.reservationStatus.description)
                .font(.caption)
                .foregroundColor(Colors.systemLabelSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#Preview {
    NavigationStack {
        ScrollView {
            Group {
                ReservationStatusTile(
                    payload: .init(
                        unique: .init(
                            identifier: "1",
                            profile: .reply,
                            taskIds: [],
                            insuranceId: "insurance id",
                            telematikId: "123",
                            orderId: nil,
                            timestamp: "2021-05-29T10:59:37.098245933+00:00",
                            payloadJSON: """
                            {
                              "version": 3,
                              "transactionID": "ABCD-EFGH-IJKL-MNOP",
                              "communicationType": "reservationStatus",
                              "readyForCollection": "notAvailable"
                            }
                            """,
                            isRead: false
                        ),
                        formattedText: try? AttributedString(
                            markdown: "**Abholstatus:**\n\nIhre Bestellung ist derzeit nicht verfügbar." +
                                "Bitte kontaktieren Sie Ihre Apotheke für weitere Informationen."
                        ) ?? AttributedString()
                    )
                ) { _ in }
            }.padding(.horizontal)

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Colors.backgroundSecondary.ignoresSafeArea())
    }
}

extension ReservationStatusTile.Payload {
    init(unique: ErxTask.Communication.Unique, formattedText: AttributedString?, chips: [String] = []) {
        @Dependency(\.fhirDateFormatter) var fhirDateFormatter

        self.init(
            timestamp: fhirDateFormatter.date(from: unique.timestamp) ?? Date(),
            reservationStatus: unique.payload?.readyForCollection ?? .unknown,
            text: formattedText,
            chips: chips
        )
    }
}

extension ErxTask.Communication.Payload.ReadyForCollection {
    var title: StringAsset {
        switch self {
        case .immediately:
            return L10n.orderTxtReservationStatusImmediatelyTitle
        case .sameDay:
            return L10n.orderTxtReservationStatusSameDayTitle
        case .nextDay:
            return L10n.orderTxtReservationStatusNextDayTitle
        case .nextDayAM:
            return L10n.orderTxtReservationStatusNextDayAmtitle
        case .nextDayPM:
            return L10n.orderTxtReservationStatusNextDayPmtitle
        case .unknown:
            return L10n.orderTxtReservationStatusUnknownTitle
        case .notAvailable:
            return L10n.orderTxtReservationStatusNotAvailableTitle
        }
    }

    var description: StringAsset {
        switch self {
        case .immediately:
            return L10n.orderTxtReservationStatusImmediatelyDescription
        case .sameDay:
            return L10n.orderTxtReservationStatusSameDayDescription
        case .nextDay:
            return L10n.orderTxtReservationStatusNextDayDescription
        case .nextDayAM:
            return L10n.orderTxtReservationStatusNextDayAmdescription
        case .nextDayPM:
            return L10n.orderTxtReservationStatusNextDayPmdescription
        case .unknown:
            return L10n.orderTxtReservationStatusUnknownDescription
        case .notAvailable:
            return L10n.orderTxtReservationStatusNotAvailableDescription
        }
    }

    var icon: String {
        switch self {
        case .immediately,
             .sameDay,
             .nextDay,
             .nextDayAM,
             .nextDayPM:
            return SFSymbolName.figureWalk
        case .unknown:
            return SFSymbolName.hourglass
        case .notAvailable:
            return SFSymbolName.cross
        }
    }

    var bgColor: Color {
        switch self {
        case .immediately,
             .sameDay,
             .nextDay,
             .nextDayAM,
             .nextDayPM:
            return Colors.secondary100
        case .unknown:
            return Colors.yellow100
        case .notAvailable:
            return Colors.red100
        }
    }

    var fgColor: Color {
        switch self {
        case .immediately,
             .sameDay,
             .nextDay,
             .nextDayAM,
             .nextDayPM:
            return Colors.secondary900
        case .unknown:
            return Colors.yellow900
        case .notAvailable:
            return Colors.red900
        }
    }
}
