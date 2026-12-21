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
import CoreLocation
import eRpResources
import eRpStyleKit
import Foundation
import MapKit
import SwiftUI

/// The courier's position, full screen and interactive.
struct CourierMapView: View {
    @Bindable var store: StoreOf<CourierMapDomain>

    static var isTestingEnvironment: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    var body: some View {
        NavigationStack {
            CourierMapContent(store: store)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            store.send(.closeButtonTapped)
                        } label: {
                            Text(L10n.alertBtnClose)
                        }
                    }
                }
        }
        .alert($store.scope(
            state: \.destination?.alert?.alert,
            action: \.destination.alert
        ))
        .task {
            await store.send(.task).finish()
        }
    }
}

/// The map itself.
///
/// Split out from ``CourierMapView`` because the screen's body stopped type-checking once the
/// permission alert was added on top of it.
private struct CourierMapContent: View {
    let store: StoreOf<CourierMapDomain>

    var body: some View {
        if CourierMapView.isTestingEnvironment {
            // Dummy Map for snapshot tests
            Rectangle().fill(Color.gray)
                .ignoresSafeArea(edges: .bottom)
        } else {
            Map(initialPosition: .region(region)) {
                Annotation(
                    L10n.ordDetailsDeliveryCourierAnnotation.text,
                    coordinate: store.courierCoordinate
                ) {
                    Image(asset: Asset.Communication.DeliveryStatus.courierIcon)
                        .font(.subheadline)
                        .foregroundColor(Colors.secondary900)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Colors.secondary100))
                }

                if store.userLocation != nil {
                    UserAnnotation()
                }
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private var region: MKCoordinateRegion {
        let courier = store.courierCoordinate
        guard let user = store.userLocation?.coordinate else {
            return MKCoordinateRegion(
                center: courier,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            )
        }

        let center = CLLocationCoordinate2D(
            latitude: (courier.latitude + user.latitude) / 2,
            longitude: (courier.longitude + user.longitude) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: abs(courier.latitude - user.latitude) * 2.5 + 0.005,
            longitudeDelta: abs(courier.longitude - user.longitude) * 2.5 + 0.005
        )
        return MKCoordinateRegion(center: center, span: span)
    }
}

#Preview {
    CourierMapView(store: CourierMapDomain.Dummies.store)
}
