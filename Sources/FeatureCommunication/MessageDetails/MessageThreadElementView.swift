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
import SwiftUI

struct MessageThreadElementView: View {
    let store: StoreOf<MessageThreadDomain>
    let timelineEntry: TimelineEntry

    @Dependency(\.fhirDateFormatter) var fhirDateFormatter: FHIRDateFormatter

    var body: some View {
        switch timelineEntry {
        case let .dispReq(_, payload):
            DispenseRequestTile(
                payload: payload,
                action: handle
            )
        case let .sentMessage(_, payload):
            SentMessageBubbleView(payload: payload)
        case let .reply2(reply):
            switch reply {
            case let .text(_, payload):
                ReplyBubbleView(payload: payload)
            case let .link(_, payload):
                LinkTile(
                    payload: payload,
                    action: handle
                )
            case let .deliveryStatus(_, payload):
                DeliveryStatusTile(
                    payload: payload,
                    action: handle
                )
            case let .paymentInfo(_, payload):
                PaymentTile(payload: payload, action: handle)
            case let .pickupCodeDMC(_, payload):
                PickupTile(
                    payload: payload,
                    action: handle
                )
            case let .pickupCodeHR(_, payload):
                PickupTile(
                    payload: payload,
                    action: handle
                )
            case let .reservationStatus(_, payload):
                ReservationStatusTile(payload: payload, action: handle)
            }
        case let .chargeItem(_, payload):
            InvoiceTile(payload: payload, action: handle)
        case let .euEntry(_, payload):
            euView(payload: payload)
        }
    }

    @ViewBuilder private func euView(
        payload: TimelineEntry.EUEntry
    ) -> some View {
        switch payload {
        case let .createdAccessCode(payload),
             let .refreshedAccessCode(payload),
             let .deletedAccessCode(payload):
            EuAccessCodeTile(payload: payload, action: handle)
        case let .addedTask(payload):
            EuTaskAddTile(payload: payload, action: handle)
        case let .removedTask(payload):
            EuTaskRemoveTile(payload: payload, action: handle)
        case let .redeemedTask(payload):
            EuTaskRedeemedTile(payload: payload, action: handle)
        case let .unknown(payload):
            EuAccessCodeTile(payload: payload, action: handle)
        }
    }
}

extension MessageThreadElementView {
    // swiftlint:disable:next cyclomatic_complexity
    private func handle(_ action: TileAction) {
        switch action {
        case let .task(id):
            store.send(.timelineAction(.openPrescription(taskId: id)))
        case .pharmacy:
            store.send(.timelineAction(.loadAndShowPharmacy))
        case let .handleURL(url):
            handleInlineURL(url)
        case let .openLink(url):
            guard let url else { return }
            store.send(.timelineAction(.openUrl(url: url)))
        case let .showPickupCode(dmcCode, hrCode):
            store.send(.timelineAction(.showPickupCode(dmcCode: dmcCode, hrCode: hrCode)))
        case .showInvoice:
            handleShowInvoice()
        case .showEuAccessCode:
            store.send(.timelineAction(.showEuAccessCode))
        case .revokeEuAccessCode:
            store.send(.timelineAction(.showRevokeSheet))
        case .callPharmacy:
            store.send(.openPhoneApp)
        case .mailPharmacy:
            store.send(.openMailApp)
        case let .showCourierMap(latitude, longitude):
            store.send(.showCourierMap(latitude: latitude, longitude: longitude))
        }
    }

    private func handleInlineURL(_ url: URL) {
        if case .dispReq = timelineEntry {
            store.send(.timelineAction(.loadAndShowPharmacy))
        } else {
            store.send(.timelineAction(.openPhoneAppWith(url: url)))
        }
    }

    private func handleShowInvoice() {
        guard case let .chargeItem(chargeItem, _) = timelineEntry else { return }
        store.send(.timelineAction(.showChargeItem(chargeItem: chargeItem)))
    }
}

#Preview {
    NavigationStack {
        ScrollView {
            Group {
                ForEach(MessageThreadDomain.Dummies.allTimelineEntriesV3) { entry in
                    MessageThreadElementView(
                        store: MessageThreadDomain.Dummies.store,
                        timelineEntry: entry
                    )
                }
            }.padding(.horizontal)

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Colors.backgroundSecondary.ignoresSafeArea())
    }
}
