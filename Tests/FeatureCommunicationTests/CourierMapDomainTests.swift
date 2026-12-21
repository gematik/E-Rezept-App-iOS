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
import ComposableCoreLocation
import CoreLocation
@testable import FeatureCommunication
import Nimble
import XCTest

@MainActor
final class CourierMapDomainTests: XCTestCase {
    private typealias TestStore = TestStoreOf<CourierMapDomain>

    private let userLocation = Location(
        coordinate: CLLocationCoordinate2D(latitude: 52.520_008, longitude: 13.404_954)
    )

    /// The delegate stream the domain listens on, so authorization changes can be pushed in.
    private let locationManagerSubject = PassthroughSubject<LocationManager.Action, Never>()

    private func testStore(
        authorizationStatus: @escaping @Sendable () async -> CLAuthorizationStatus = { .notDetermined },
        locationServicesEnabled: @escaping @Sendable () async -> Bool = { true }
    ) -> TestStore {
        TestStore(initialState: CourierMapDomain.Dummies.state) {
            CourierMapDomain()
        } withDependencies: { [locationManagerSubject, userLocation] dependencies in
            dependencies.locationManager = .failing
            dependencies.locationManager.authorizationStatus = authorizationStatus
            dependencies.locationManager.locationServicesEnabled = locationServicesEnabled
            dependencies.locationManager.requestWhenInUseAuthorization = {}
            dependencies.locationManager.location = { userLocation }
            dependencies.locationManager.delegate = {
                AsyncStream { continuation in
                    let cancellable = locationManagerSubject.sink(
                        receiveCompletion: { _ in continuation.finish() },
                        receiveValue: { continuation.yield($0) }
                    )
                    continuation.onTermination = { _ in cancellable.cancel() }
                }
            }
        }
    }

    private func endLocationUpdates() {
        locationManagerSubject.send(completion: .finished)
    }

    func testNotDeterminedRequestsAuthorization() async {
        let store = testStore(authorizationStatus: { .notDetermined })

        await store.send(.task)
        await store.receive(.requestLocation)

        endLocationUpdates()
        await store.send(.closeButtonTapped)
        await store.receive(.delegate(.close))
        await store.finish()
    }

    func testDeniedAuthorizationShowsThePermissionAlert() async {
        let store = testStore(authorizationStatus: { .denied })

        await store.send(.task)
        await store.receive(.requestLocation)
        await store.receive(.showLocationPermissionAlert) {
            $0.destination = .alert(CourierMapDomain.locationPermissionAlertState)
        }

        endLocationUpdates()
        await store.send(.closeButtonTapped)
        await store.receive(.delegate(.close))
        await store.finish()
    }

    func testDisabledLocationServicesShowsThePermissionAlert() async {
        let store = testStore(authorizationStatus: { .authorizedWhenInUse }, locationServicesEnabled: { false })

        await store.send(.task)
        await store.receive(.requestLocation)
        await store.receive(.showLocationPermissionAlert) {
            $0.destination = .alert(CourierMapDomain.locationPermissionAlertState)
        }

        endLocationUpdates()
        await store.send(.closeButtonTapped)
        await store.receive(.delegate(.close))
        await store.finish()
    }

    func testAuthorizedResolvesTheUserLocation() async {
        let store = testStore(authorizationStatus: { .authorizedWhenInUse })

        await store.send(.task)
        await store.receive(.requestLocation)
        await store.receive(.userLocationReceived(userLocation)) {
            $0.userLocation = self.userLocation
        }

        endLocationUpdates()
        await store.send(.closeButtonTapped)
        await store.receive(.delegate(.close))
        await store.finish()
    }

    func testDenyingAtThePromptShowsThePermissionAlert() async {
        let store = testStore(authorizationStatus: { .notDetermined })

        await store.send(.task)
        await store.receive(.requestLocation)

        locationManagerSubject.send(.didChangeAuthorization(.denied))
        await store.receive(.locationManager(.didChangeAuthorization(.denied)))
        await store.receive(.showLocationPermissionAlert) {
            $0.destination = .alert(CourierMapDomain.locationPermissionAlertState)
        }

        endLocationUpdates()
        await store.send(.closeButtonTapped)
        await store.receive(.delegate(.close))
        await store.finish()
    }

    func testGrantingAtThePromptResolvesTheUserLocation() async {
        let store = testStore(authorizationStatus: { .notDetermined })

        await store.send(.task)
        await store.receive(.requestLocation)

        locationManagerSubject.send(.didChangeAuthorization(.authorizedWhenInUse))
        await store.receive(.locationManager(.didChangeAuthorization(.authorizedWhenInUse)))
        await store.receive(.userLocationReceived(userLocation)) {
            $0.userLocation = self.userLocation
        }

        endLocationUpdates()
        await store.send(.closeButtonTapped)
        await store.receive(.delegate(.close))
        await store.finish()
    }
}
