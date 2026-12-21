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
import eRpStyleKit
import FeatureCardWall
import FeatureCommunication
import FeatureEURedeem
import SwiftUI

struct CommunicationModuleView: View {
    @Bindable var store: StoreOf<CommunicationModuleDomain>

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            MessageThreadListView(store: store.scope(state: \.list, action: \.list))
        } destination: { store in
            switch store.case {
            case let .threadDetail(threadDetailStore):
                MessageThreadView(store: threadDetailStore)
            case let .internalMessageDetail(internalMessageDetailStore):
                InternalMessageThreadView(store: internalMessageDetailStore)
            case let .prescriptionDetail(prescriptionDetailStore):
                PrescriptionDetailView(store: prescriptionDetailStore)
            case let .chargeItemDetail(chargeItemStore):
                ChargeItemView(store: chargeItemStore)
            case let .pharmacyDetail(pharmacyDetailStore):
                PharmacyDetailView(store: pharmacyDetailStore)
            case let .pickupCode(pickupCodeStore):
                PickupCodeView(store: pickupCodeStore)
            case let .euAccessCode(euAccessCodeStore):
                CodeView(store: euAccessCodeStore)
            }
        }
        .sheet(isPresented: Binding(
            get: { store.destination == .euRevoke },
            set: {
                if !$0 {
                    store.send(.destination(.dismiss))
                }
            }
        )) {
            EuRevokeView(
                isDeleted: store.isEuAccessCodeDeleted,
                onClose: { store.send(.destination(.dismiss)) },
                onRevoke: { store.send(.euRevokePermission) }
            )
        }
        .fullScreenCover(
            item: $store.scope(state: \.destination?.cardWall, action: \.destination.cardWall)
        ) { store in
            CardWallIntroductionView(store: store)
        }
        .tint(Colors.primary700)
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

#Preview("CommunicationModuleView") {
    CommunicationModuleView(
        store: StoreOf<CommunicationModuleDomain>(
            initialState: CommunicationModuleDomain.State()
        ) {
            CommunicationModuleDomain()
        }
    )
}
