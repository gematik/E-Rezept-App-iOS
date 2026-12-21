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

// swiftlint:disable type_body_length

import ComposableArchitecture
import CoreLocation
import Dependencies
import eRpKit
import eRpResources
import eRpStyleKit
import FeatureHelpers
import Foundation
import MapKit
import SwiftUI

/// The delivery status of an order.
struct DeliveryStatusTile: View {
    let payload: Payload?
    let action: (TileAction) -> Void

    struct Payload: PayloadProtocol, Equatable {
        let deliveryIcon: Icon
        let timestamp: Date
        let titleText: String
        let caption: String?
        let note: String?
        /// The expected arrival window.
        let eta: ETA?
        /// The courier's last known position, shown on a map.
        let position: Position?
        /// The shipping provider's tracking page.
        let trackingURL: URL?
        /// Shown when a disruption carries neither a note nor a tracking link.
        let contact: Contact?
        let chips: [String]

        enum Icon: Equatable {
            case courier
            case shipment
            case completed
        }

        struct ETA: Equatable {
            let start: Date
            let end: Date
        }

        struct Position: Equatable {
            let latitude: Double
            let longitude: Double
        }

        struct Contact: Equatable {
            /// Today's opening state, derived from the pharmacy's hours of operation.
            let openingState: PharmacyOpenHoursCalculator.TodaysOpeningState
            /// Only offered when the pharmacy published the corresponding channel.
            let canCall: Bool
            let canMail: Bool
        }

        var title: String? {
            titleText
        }

        var text: AttributedString? {
            nil
        }

        var icon: TileIcon {
            switch deliveryIcon {
            case .courier: return .asset(Asset.Communication.DeliveryStatus.courierIcon)
            case .shipment: return .asset(Asset.Communication.DeliveryStatus.shipmentIcon)
            case .completed: return .systemName(SFSymbolName.checkmark)
            }
        }

        var iconColor: Color {
            Colors.secondary900
        }

        var iconBackgroundColor: Color {
            Colors.secondary100
        }
    }

    var body: some View {
        if let payload {
            Content(payload: payload, action: action)
        }
    }

    struct Content: View {
        let payload: Payload
        let action: (TileAction) -> Void

        var body: some View {
            CommunicationTile(payload: payload, action: action) {
                if let caption = payload.caption {
                    Text(caption)
                        .font(Font.caption)
                        .foregroundColor(Colors.systemLabelSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let eta = payload.eta {
                    ArrivalView(eta: eta)
                }

                if let position = payload.position {
                    CourierMapView(position: position, action: action)
                }

                if let trackingURL = payload.trackingURL {
                    Divider()
                    TrackingView(url: trackingURL, action: action)
                }

                if let note = payload.note {
                    Divider()
                    PharmacyNoteView(note: note)
                }

                if let contact = payload.contact {
                    ContactView(contact: contact, action: action)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    struct ArrivalView: View {
        let eta: Payload.ETA

        @Dependency(\.uiDateFormatter) var uiDateFormatter

        var body: some View {
            VStack(spacing: 0) {
                Text(L10n.ordDetailsDeliveryArrivalTitle)
                    .font(Font.caption)

                Text(arrival)
                    .font(Font.body.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            .foregroundColor(Colors.secondary900)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 40)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Colors.secondary100)
            )
        }

        private var arrival: String {
            let day = uiDateFormatter.relativeDate(from: eta.start)
            let startTime = uiDateFormatter.formattedTime(from: eta.start)
            let endTime = uiDateFormatter.formattedTime(from: eta.end)
            return L10n.ordDetailsDeliveryArrivalWindow(day, startTime, endTime).text
        }
    }

    struct CourierMapView: View {
        let position: Payload.Position
        let action: (TileAction) -> Void

        static var isTestingEnvironment: Bool = ProcessInfo.processInfo
            .environment["XCTestConfigurationFilePath"] != nil

        var body: some View {
            Group {
                if Self.isTestingEnvironment {
                    // Dummy Map for snapshot tests
                    Rectangle().fill(Color.gray)
                } else {
                    Map(initialPosition: .region(region)) {
                        Annotation(L10n.ordDetailsDeliveryCourierAnnotation.text, coordinate: coordinate) {
                            Image(asset: Asset.Communication.DeliveryStatus.courierIcon).font(.subheadline)
                                .foregroundColor(Colors.secondary900)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Colors.secondary100))
                        }
                    }
                }
            }
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .allowsHitTesting(false)
            .accessibility(hidden: true)
            .overlay {
                Button {
                    action(.showCourierMap(latitude: position.latitude, longitude: position.longitude))
                } label: {
                    Color.clear.contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.ordDetailsDeliveryCourierAnnotation)
            }
        }

        private var coordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: position.latitude, longitude: position.longitude)
        }

        private var region: MKCoordinateRegion {
            MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            )
        }
    }

    struct TrackingView: View {
        let url: URL
        let action: (TileAction) -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.ordDetailsDeliveryTrackingHint)
                    .font(Font.caption)
                    .foregroundColor(Colors.systemLabelSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    action(.openLink(url))
                } label: {
                    HStack(spacing: 4) {
                        Text(L10n.ordDetailsDeliveryTrackingButton)
                            .font(Font.subheadline)
                        Image(systemName: SFSymbolName.chevronForward)
                            .font(Font.subheadline.weight(.semibold))
                    }
                    .foregroundColor(Colors.primary700)
                }
                .padding(.vertical, 4)
            }
        }
    }

    struct PharmacyNoteView: View {
        let note: String

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.ordDetailsDeliveryPharmacyNoteTitle)
                    .font(Font.caption)
                    .foregroundColor(Colors.systemLabelSecondary)

                Text(note)
                    .font(Font.body)
                    .foregroundColor(Colors.systemLabel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    struct ContactView: View {
        let contact: Payload.Contact
        let action: (TileAction) -> Void

        var body: some View {
            VStack(spacing: 16) {
                Text(L10n.ordDetailsDeliveryContactHint)
                    .font(Font.caption)
                    .foregroundColor(Colors.systemLabelSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)

                openingState
                    .font(Font.caption)
                    .foregroundColor(Colors.systemLabelSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)

                HStack(spacing: 16) {
                    if contact.canCall {
                        Button {
                            action(.callPharmacy)
                        } label: {
                            Label {
                                Text(L10n.ordDetailsDeliveryContactCall)
                            } icon: {
                                Image(systemName: SFSymbolName.phone)
                            }
                        }
                        .buttonStyle(.picture())
                    }

                    if contact.canMail {
                        Button {
                            action(.mailPharmacy)
                        } label: {
                            Label {
                                Text(L10n.ordDetailsDeliveryContactMail)
                            } icon: {
                                Image(systemName: SFSymbolName.envelope)
                            }
                        }
                        .buttonStyle(.picture())
                    }
                }
            }
        }

        private var openingState: Text {
            let isOpen = contact.openingState.isOpen
            let state = isOpen
                ? L10n.ordDetailsDeliveryPharmacyOpen.text
                : L10n.ordDetailsDeliveryPharmacyClosed.text
            let color = contact.openingState.foregroundColor

            var sentence = AttributedString(L10n.ordDetailsDeliveryPharmacyStatus(state).text)
            if let range = sentence.range(of: state) {
                sentence[range].font = Font.caption.weight(.bold)
                sentence[range].foregroundColor = color
            }
            return Text(sentence)
        }
    }
}

// swiftlint:enable type_body_length

extension DeliveryStatusTile.Payload {
    /// - Parameter pharmacy: the pharmacy handling the order, used for the contact section's
    ///   opening state and the channels it offers.
    init?(unique: ErxTask.Communication.Unique, pharmacy: PharmacyLocation? = nil, chips: [String] = []) {
        @Dependency(\.fhirDateFormatter) var fhirDateFormatter: FHIRDateFormatter

        guard let payload = unique.payload, let deliveryStatus = payload.deliveryStatus else {
            return nil
        }

        let note = payload.infoText?.isEmpty == false ? payload.infoText : nil
        let trackingURL = payload.url.flatMap(URL.init(string:))

        @Dependency(\.dateProvider) var date: () -> Date

        var contact: Contact?
        if deliveryStatus == .incident, note == nil, trackingURL == nil {
            let openingState = PharmacyOpenHoursCalculator().determineOpeningState(
                for: date(),
                hoursOfOperation: pharmacy?.hoursOfOperation ?? [],
                specialClosings: pharmacy?.specialClosingHours ?? [],
                emergencyServiceHours: pharmacy?.emergencyServiceHours ?? []
            )
            contact = .init(
                openingState: openingState,
                canCall: pharmacy?.telecom?.phone?.isEmpty == false,
                canMail: pharmacy?.telecom?.email?.isEmpty == false
            )
        }

        let courierPosition = payload.inTransportPosition.map {
            Position(latitude: $0.lat, longitude: $0.long)
        }
        let reportedETA = payload.inTransportETA.map {
            ETA(
                start: Date(timeIntervalSince1970: TimeInterval($0.from)),
                end: Date(timeIntervalSince1970: TimeInterval($0.to))
            )
        }

        self.init(
            deliveryIcon: deliveryStatus.icon(with: payload.supplyOptionsType),
            timestamp: fhirDateFormatter.date(from: unique.timestamp) ?? Date(),
            titleText: deliveryStatus.title,
            caption: deliveryStatus.caption,
            note: note,
            eta: reportedETA,
            position: courierPosition,
            trackingURL: trackingURL,
            contact: contact,
            chips: chips
        )
    }
}

extension ErxTask.Communication.Payload.DeliveryStatusType {
    /// The headline shown for this status.
    var title: String {
        switch self {
        case .preparedWaiting: return L10n.ordDetailsDeliveryTitlePreparing.text
        case .inTransport: return L10n.ordDetailsDeliveryTitleInTransport.text
        case .delivered: return L10n.ordDetailsDeliveryTitleDelivered.text
        case .incident: return L10n.ordDetailsDeliveryTitleIncident.text
        }
    }

    /// The fixed caption the design pairs with the headline, where there is one.
    var caption: String? {
        switch self {
        case .delivered: return L10n.ordDetailsDeliveryCaptionDelivered.text
        case .preparedWaiting, .inTransport, .incident: return nil
        }
    }

    /// A delivered order shows a checkmark rather than the transport it arrived by.
    func icon(with option: RedeemOption?) -> DeliveryStatusTile.Payload.Icon {
        guard self != .delivered else { return .completed }
        return option == .shipment ? .shipment : .courier
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 16) {
            DeliveryStatusTile(payload: .Dummies.courierPreparing) { _ in }
            DeliveryStatusTile(payload: .Dummies.shipmentPreparing) { _ in }
            DeliveryStatusTile(payload: .Dummies.inTransportWithMap) { _ in }
            DeliveryStatusTile(payload: .Dummies.inTransportWithTracking) { _ in }
            DeliveryStatusTile(payload: .Dummies.incidentWithMap) { _ in }
            DeliveryStatusTile(payload: .Dummies.incidentWithNote) { _ in }
            DeliveryStatusTile(payload: .Dummies.incidentWithTracking) { _ in }
            DeliveryStatusTile(payload: .Dummies.incidentWithContact) { _ in }
            DeliveryStatusTile(payload: .Dummies.delivered) { _ in }
        }
        .padding(.horizontal)
    }
    .background(Colors.systemBackgroundSecondary.ignoresSafeArea())
}
