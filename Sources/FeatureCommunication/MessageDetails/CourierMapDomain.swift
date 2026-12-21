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
import ComposableCoreLocation
import CoreLocation
import eRpResources
import FeatureHelpers
import Foundation
import UIKit

/// The courier's position shown full screen.
///
/// Owns the location request so the user's position is only asked for once this screen appears,
/// rather than when the message thread loads.
@Reducer
public struct CourierMapDomain {
    /// public initializer
    public init() {}

    /// The state of the full screen courier map.
    @ObservableState
    public struct State: Equatable {
        let courierLatitude: Double
        let courierLongitude: Double
        /// Resolved after the map appears, so it starts out centred on the courier alone.
        var userLocation: Location?

        public init(
            courierLatitude: Double,
            courierLongitude: Double,
            userLocation: Location? = nil
        ) {
            self.courierLatitude = courierLatitude
            self.courierLongitude = courierLongitude
            self.userLocation = userLocation
        }

        @Presents public var destination: Destination.State?

        var courierCoordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: courierLatitude, longitude: courierLongitude)
        }
    }

    /// The destinations of the full screen courier map.
    @Reducer
    public enum Destination {
        /// The alert telling the user that location access is off.
        @ReducerCaseEphemeral
        // sourcery: AnalyticsScreen = alert
        case alert(ErpAlertState<Alert>)

        /// The actions that can be triggered from the permission alert.
        public enum Alert: Equatable {
            /// Sends the user to the app's settings page, where access can be granted.
            case openAppSpecificSettings
        }
    }

    /// The actions of the full screen courier map.
    public enum Action: Equatable {
        case task
        case requestLocation
        case showLocationPermissionAlert
        case userLocationReceived(Location?)
        case locationManager(LocationManager.Action)
        case closeButtonTapped

        case destination(PresentationAction<Destination.Action>)

        case delegate(Delegate)

        public enum Delegate: Equatable {
            case close
        }
    }

    @Dependency(\.locationManager) var locationManager: LocationManager
    @Dependency(\.openURLHandler) var openURLHandler

    /// The reducer of the full screen courier map.
    public var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .task:
                return .merge(
                    .send(.requestLocation),
                    .run { send in
                        await withTaskCancellation(id: CancelID.locationManager, cancelInFlight: true) {
                            for await action in await locationManager.delegate() {
                                await send(.locationManager(action), animation: .default)
                            }
                        }
                    }
                )
            case .requestLocation:
                return .run { send in
                    guard await locationManager.locationServicesEnabled() else {
                        await send(.showLocationPermissionAlert)
                        return
                    }

                    switch await locationManager.authorizationStatus() {
                    case .notDetermined:
                        // The answer arrives through the delegate, which either fetches the
                        // location or raises the alert.
                        await locationManager.requestWhenInUseAuthorization()
                    case .restricted, .denied:
                        await send(.showLocationPermissionAlert)
                    case .authorizedAlways, .authorizedWhenInUse:
                        await send(.userLocationReceived(locationManager.location()))
                    @unknown default:
                        break
                    }
                }
            case .showLocationPermissionAlert:
                state.userLocation = nil
                state.destination = .alert(Self.locationPermissionAlertState)
                return .none
            case .locationManager(.didChangeAuthorization(.authorizedAlways)),
                 .locationManager(.didChangeAuthorization(.authorizedWhenInUse)):
                return .run { send in
                    await send(.userLocationReceived(locationManager.location()))
                }
            case .locationManager(.didChangeAuthorization(.denied)),
                 .locationManager(.didChangeAuthorization(.restricted)):
                return .send(.showLocationPermissionAlert)
            case let .locationManager(.didUpdateLocations(locations)):
                state.userLocation = locations.first
                return .none
            case .locationManager:
                return .none
            case let .userLocationReceived(location):
                state.userLocation = location
                return .none
            case .destination(.presented(.alert(.openAppSpecificSettings))):
                return .run { _ in
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    _ = await openURLHandler.open(url)
                }
            case .closeButtonTapped:
                return .send(.delegate(.close))
            case .destination,
                 .delegate:
                return .none
            }
        }
        .ifLet(\.$destination, action: \.destination)
    }

    private enum CancelID: Int {
        case locationManager
    }
}

extension CourierMapDomain.Destination.State: Equatable {}
extension CourierMapDomain.Destination.Action: Equatable {}

extension CourierMapDomain {
    static var locationPermissionAlertState: ErpAlertState<Destination.Alert> = .init(
        title: L10n.msgTxtLocationAlertTitle,
        actions: {
            ButtonState(role: .cancel) {
                .init(L10n.alertBtnOk)
            }
            ButtonState(action: .openAppSpecificSettings) {
                .init(L10n.stgTxtTitle)
            }
        },
        message: L10n.msgTxtLocationAlertMessage
    )
}

extension CourierMapDomain {
    /// The dummies for the courier map, used by previews.
    public enum Dummies {
        /// A courier somewhere in Berlin.
        public static let state = State(courierLatitude: 52.520_008, courierLongitude: 13.404_954)

        /// A store around ``state``.
        public static let store = StoreOf<CourierMapDomain>(initialState: state) {
            CourierMapDomain()
        }
    }
}
