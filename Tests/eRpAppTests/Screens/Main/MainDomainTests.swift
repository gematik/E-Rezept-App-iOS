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
import ConcurrencyExtras
import ConsentService
@testable import eRpFeatures
import eRpKit
import ErxTaskRepository
import FeatureCardWall
import FeatureHelpers
@testable import IDP
import Nimble
import UIKit
import XCTest

@MainActor
final class MainDomainTests: XCTestCase {
    typealias TestStore = TestStoreOf<MainDomain>

    let testScheduler = DispatchQueue.immediate
    var mockUserSessionContainer: UsersSessionContainerMock!
    var mockRouter: RoutingMock!
    var mockUserSession: MockUserSession!
    var mockDeviceSecurityManager: MockDeviceSecurityManager!
    var mockPrescriptionRepository: PrescriptionRepositoryMock!
    var mockProfileDataWiper: ProfileSecureDataWiperMock!
    var mockProfileDataStore: ProfileDataStoreMock!
    var mockUserSessionProvider: UserSessionProviderMock!
    var mockLoginHandler: LoginHandlerMock!

    override func setUp() {
        super.setUp()

        mockUserSessionContainer = UsersSessionContainerMock()
        mockRouter = RoutingMock()
        mockUserSession = MockUserSession()
        mockDeviceSecurityManager = MockDeviceSecurityManager()
        mockPrescriptionRepository = PrescriptionRepositoryMock()
        mockProfileDataWiper = ProfileSecureDataWiperMock()
        mockProfileDataStore = ProfileDataStoreMock()
        mockUserSessionProvider = UserSessionProviderMock()
        mockLoginHandler = LoginHandlerMock()
        mockUserSession.idpSessionLoginHandler = mockLoginHandler
        mockUserSessionProvider.userSessionForUuidUUIDUserSessionReturnValue = mockUserSession
        // Default every test to an authenticated session; individual tests override to simulate
        // the not-authenticated / cancelled-login cases.
        mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
            Just(.success(true)).eraseToAnyPublisher()
    }

    func testStore() -> TestStore {
        testStore(for: MainDomain.Dummies.state)
    }

    func testStore(for state: MainDomain.State) -> TestStore {
        TestStore(initialState: state) {
            MainDomain()
        } withDependencies: { dependencies in
            dependencies.userSession = mockUserSession
            dependencies.changeableUserSessionContainer = mockUserSessionContainer
            dependencies.schedulers = Schedulers(uiScheduler: testScheduler.eraseToAnyScheduler())
            dependencies.fhirDateFormatter = FHIRDateFormatter.testValue
            dependencies.deviceSecurityManager = mockDeviceSecurityManager
            dependencies.router = mockRouter
            dependencies.prescriptionRepository = mockPrescriptionRepository
            dependencies.serviceLocator = ServiceLocator()
            dependencies.profileSecureDataWiper = mockProfileDataWiper
            dependencies.profileDataStore = mockProfileDataStore
            dependencies.userSessionProvider = mockUserSessionProvider
            dependencies.apnsRegistrationService.isAuthorizationDenied = { false }
        }
    }

    func testTurnOffDemoMode() async {
        // given
        let sut = testStore()

        await sut.send(.turnOffDemoMode)
        expect(self.mockRouter.routeToEndpointEndpointVoidCalled).to(beTrue())
    }

    func testShowScanner() async {
        // given
        let sut = testStore()

        await sut.send(.showScannerView) {
            $0.destination = .scanner(ScannerDomain.State())
        }
    }

    func testLoadingADeviceSecurityWarning() async {
        let sut = testStore()

        let expectedWarning = DeviceSecurityWarningType.jailbreakDetected
        mockDeviceSecurityManager.underlyingShowSystemSecurityWarning = Just(expectedWarning).eraseToAnyPublisher()

        let deviceSecurityState = DeviceSecurityDomain.State(warningType: expectedWarning)
        await sut.send(.loadDeviceSecurityView)
        await sut.receive(.response(.loadDeviceSecurityViewReceived(deviceSecurityState))) {
            $0.destination = .deviceSecurity(deviceSecurityState)
        }
    }

    func testLoadingNoneDeviceSecurityWarning() async {
        let sut = testStore()

        mockDeviceSecurityManager.underlyingShowSystemSecurityWarning = Just(DeviceSecurityWarningType.none)
            .eraseToAnyPublisher()

        await sut.send(.loadDeviceSecurityView)
        await sut.receive(.response(.loadDeviceSecurityViewReceived(nil)))
    }

    func testOSDeprecationNoticeAutoPresentedWhenNoDeviceSecurityWarningAndDue() async {
        let sut = testStore()

        mockDeviceSecurityManager.underlyingShowSystemSecurityWarning = Just(DeviceSecurityWarningType.none)
            .eraseToAnyPublisher()
        sut.dependencies.osDeprecationManager.shouldPresentNoticeAutomatically = { true }
        sut.dependencies.osDeprecationManager.currentOSVersion = { "17" }
        let markNoticeShownCallCount = LockIsolated(0)
        sut.dependencies.osDeprecationManager.markNoticeShown = {
            markNoticeShownCallCount.withValue { $0 += 1 }
        }

        await sut.send(.loadDeviceSecurityView)
        await sut.receive(.response(.loadDeviceSecurityViewReceived(nil))) {
            $0.destination = .osDeprecation(OSDeprecationDomain.State(version: "17"))
        }
        expect(markNoticeShownCallCount.value).to(equal(1))
    }

    func testOSDeprecationNoticeNotPresentedWhenNotDue() async {
        let sut = testStore()

        mockDeviceSecurityManager.underlyingShowSystemSecurityWarning = Just(DeviceSecurityWarningType.none)
            .eraseToAnyPublisher()
        sut.dependencies.osDeprecationManager.shouldPresentNoticeAutomatically = { false }

        await sut.send(.loadDeviceSecurityView)
        await sut.receive(.response(.loadDeviceSecurityViewReceived(nil)))
    }

    func testOSDeprecationNoticeSkippedWhenDeviceSecurityWarningPresent() async {
        let sut = testStore()

        let expectedWarning = DeviceSecurityWarningType.jailbreakDetected
        mockDeviceSecurityManager.underlyingShowSystemSecurityWarning = Just(expectedWarning).eraseToAnyPublisher()
        sut.dependencies.osDeprecationManager.shouldPresentNoticeAutomatically = { true }
        let markNoticeShownCallCount = LockIsolated(0)
        sut.dependencies.osDeprecationManager.markNoticeShown = {
            markNoticeShownCallCount.withValue { $0 += 1 }
        }

        let deviceSecurityState = DeviceSecurityDomain.State(warningType: expectedWarning)
        await sut.send(.loadDeviceSecurityView)
        await sut.receive(.response(.loadDeviceSecurityViewReceived(deviceSecurityState))) {
            $0.destination = .deviceSecurity(deviceSecurityState)
        }
        expect(markNoticeShownCallCount.value).to(equal(0))
    }

    func testOSDeprecationBannerTappedShowsModal() async {
        let sut = testStore()
        sut.dependencies.osDeprecationManager.currentOSVersion = { "17" }

        await sut.send(.osDeprecationBannerTapped) {
            $0.destination = .osDeprecation(OSDeprecationDomain.State(version: "17"))
        }
    }

    func testWhenLoadingProfileWithError() async {
        // given
        let sut = testStore()
        let error = UserProfileServiceError.localStoreError(.notImplemented)

        // when
        await sut.send(.horizontalProfileSelection(action: .response(.loadReceived(.failure(error))))) { sut in
            // then
            sut.destination = .alert(
                .init(for: error, actions: {
                    ButtonState(role: .cancel, action: .dismiss) {
                        TextState("Okay")
                    }
                })
            )
        }
    }

    func testWelcomeDrawerRoute() async {
        await withDependencies { dependencies in
            dependencies.drawerEvaluation = DrawerEvaluation.liveValue
        } operation: {
            // given
            let sut = testStore(for: .init(prescriptionListState: .init(),
                                           horizontalProfileSelectionState: .init()))
            mockProfileDataStore
                .updateProfileIdUUIDMutatingEscapingInoutProfileVoidAnyPublisherBoolLocalStoreErrorReturnValue =
                Just(true)
                    .setFailureType(to: LocalStoreError.self)
                    .eraseToAnyPublisher()
            // no drawer was shown yet
            mockUserSession.profileReturnValue = Just(Self.Fixtures.newProfile)
                .setFailureType(to: LocalStoreError.self).eraseToAnyPublisher()

            // when
            await sut.send(.showDrawer)

            // then
            await sut.receive(.response(.showDrawer(.welcomeDrawer))) { state in
                state.destination = .welcomeDrawer
            }

            // when
            await sut.send(.showDrawer)
            // then
            expect(self.mockProfileDataStore
                .updateProfileIdUUIDMutatingEscapingInoutProfileVoidAnyPublisherBoolLocalStoreErrorCalled) == true
            expect(self.mockProfileDataStore
                .updateProfileIdUUIDMutatingEscapingInoutProfileVoidAnyPublisherBoolLocalStoreErrorCallsCount) == 1
        }
    }

    func testWelcomeDrawerNotPresentedWhileRouteSet() async {
        await withDependencies { dependencies in
            dependencies.drawerEvaluation = DrawerEvaluation.liveValue
        } operation: {
            // given
            let sut = testStore(for: .init(
                destination: .deviceSecurity(DeviceSecurityDomain.State(warningType: .devicePinMissing)),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            // no drawer was shown yet
            mockUserSession.profileReturnValue = Just(Self.Fixtures.newProfile)
                .setFailureType(to: LocalStoreError.self).eraseToAnyPublisher()

            // when
            await sut.send(.showDrawer)
            // then no further action
        }
    }

    func testConsentDrawerRoute_consentHasNotBeenGranted() async {
        await withDependencies { dependencies in
            dependencies.drawerEvaluation = DrawerEvaluation.liveValue
        } operation: {
            // given
            let sut = testStore(for: .init(
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            mockProfileDataStore
                .updateProfileIdUUIDMutatingEscapingInoutProfileVoidAnyPublisherBoolLocalStoreErrorReturnValue =
                Just(true)
                    .setFailureType(to: LocalStoreError.self)
                    .eraseToAnyPublisher()

            // when profile has already seen both drawers before
            mockUserSession
                .profileReturnValue = Just(Self.Fixtures
                    .privateProfileWithHidden(welcomeDrawer: true, consentDrawer: true))
                .setFailureType(to: LocalStoreError.self).eraseToAnyPublisher()
            sut.dependencies.consentService.checkForConsent = { _, _ in .notGranted }
            await sut.send(.showDrawer)

            // then nothing happens
            await sut.receive(.response(.showDrawer(.none)))
            expect(self.mockProfileDataStore
                .updateProfileIdUUIDMutatingEscapingInoutProfileVoidAnyPublisherBoolLocalStoreErrorCalled) == false

            // when profile hasn't seen the drawer before
            mockUserSession.profileReturnValue = Just(Self.Fixtures.privateProfile)
                .setFailureType(to: LocalStoreError.self)
                .eraseToAnyPublisher()
            sut.dependencies.consentService.checkForConsent = { _, _ in .notGranted }
            await sut.send(.showDrawer)

            // then
            await sut.receive(.response(.showDrawer(.consentDrawer))) { state in
                state.destination = .grantChargeItemConsentDrawer
            }

            expect(self.mockProfileDataStore
                .updateProfileIdUUIDMutatingEscapingInoutProfileVoidAnyPublisherBoolLocalStoreErrorCalled) == true
            expect(self.mockProfileDataStore
                .updateProfileIdUUIDMutatingEscapingInoutProfileVoidAnyPublisherBoolLocalStoreErrorCallsCount) == 1
        }
    }

    func testConsentDrawerRoute_consentHasAlreadyBeenGranted() async {
        await withDependencies { dependencies in
            dependencies.drawerEvaluation = DrawerEvaluation.liveValue
        } operation: {
            // given
            let sut = testStore(for: .init(
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            // welcome drawer was shown
            mockUserSession.profileReturnValue = Just(Self.Fixtures.privateProfileWithHidden(welcomeDrawer: true))
                .setFailureType(to: LocalStoreError.self)
                .eraseToAnyPublisher()

            // when
            sut.dependencies.consentService.checkForConsent = { _, _ in .granted }
            await sut.send(.showDrawer)

            // then
            await sut.receive(.response(.showDrawer(.none)))
        }
    }

    func testShowingLoginNecessaryAlertAfterIDPErrorServerResponse() async {
        let sut = testStore(for: .init(
            prescriptionListState: .init(),
            horizontalProfileSelectionState: .init()
        ))
        let expectedError = LoginHandlerError.idpError(.serverError(IDPError.ServerResponse(
            error: "2041",
            errorText: "access_denied",
            timestamp: Int(Date().timeIntervalSince1970),
            uuid: "error-id-as-uuid",
            code: "2041"
        )))
        mockPrescriptionRepository
            .forcedLoadRemoteForLocaleStringForProfileIdUUIDAnyPublisherPrescriptionRepositoryLoadRemoteResultPrescriptionRepositoryErrorReturnValue =
            Fail(error: PrescriptionRepositoryError.loginHandler(expectedError))
                .eraseToAnyPublisher()

        await sut.send(.refreshPrescription)
        await sut.receive(.prescriptionList(action: .refresh)) {
            $0.prescriptionListState.loadingState = .loading(nil)
        }
        await sut.receive(.prescriptionList(action: .response(.errorReceived(expectedError)))) {
            $0.prescriptionListState.loadingState = .idle
            $0.destination = .alert(MainDomain.AlertStates.loginNecessaryAlert(for: expectedError))
        }
    }

    func testShowingDevicePairingInvalidAlert() async {
        let sut = testStore(for: .init(
            prescriptionListState: .init(),
            horizontalProfileSelectionState: .init()
        ))
        let expectedError = LoginHandlerError.idpError(.serverError(IDPError.ServerResponse(
            error: "2000",
            errorText: "access_denied",
            timestamp: Int(Date().timeIntervalSince1970),
            uuid: "error-id-as-uuid",
            code: "2000"
        )))
        mockPrescriptionRepository
            .forcedLoadRemoteForLocaleStringForProfileIdUUIDAnyPublisherPrescriptionRepositoryLoadRemoteResultPrescriptionRepositoryErrorReturnValue =
            Fail(error: PrescriptionRepositoryError.loginHandler(expectedError))
                .eraseToAnyPublisher()
        mockProfileDataWiper.wipeSecureDataOfProfileIdUUIDAnyPublisherVoidNeverReturnValue = Just(())
            .eraseToAnyPublisher()

        await withDependencies {
            $0.drawerEvaluation.showDrawerEvaluationOnRefresh = { .none }
        } operation: {
            await sut.send(.refreshPrescription)
            await sut.receive(.prescriptionList(action: .refresh)) {
                $0.prescriptionListState.loadingState = .loading(nil)
            }
            await sut.receive(.prescriptionList(action: .response(.errorReceived(expectedError)))) {
                $0.prescriptionListState.loadingState = .idle
                $0.destination = .alert(MainDomain.AlertStates.devicePairingInvalid())
            }
        }

        expect(self.mockProfileDataWiper.wipeSecureDataOfProfileIdUUIDAnyPublisherVoidNeverCalled).to(beTrue())
    }

    func testInvalidateAccessTokenGetsCalledWhenShowingCardWall() async {
        let sut = testStore(for: .init(
            prescriptionListState: .init(),
            horizontalProfileSelectionState: .init()
        ))

        expect(self.mockUserSession.mockIDPSession.invalidateAccessToken_Called).to(beFalse())
        await sut.send(.startCardWall) {
            $0.destination = .cardWall(.init(isNFCReady: true, profileId: self.mockUserSession.profileId))
        }
        expect(self.mockUserSession.mockIDPSession.invalidateAccessToken_Called).to(beTrue())
    }

    func testGrantChargeItemConsentActivate_happyPath() async {
        // given
        let sut = testStore(
            for: .init(
                destination: .grantChargeItemConsentDrawer,
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            )
        )
        sut.dependencies.consentService.grantConsent = { _, _ in .success }

        // when
        await sut.send(.grantChargeItemsConsentActivate) { state in
            state.destination = nil
        }

        // then
        await sut.receive(.response(.grantChargeItemsConsentActivate(.success))) { state in
            state.destination = .toast(MainDomain.ToastStates.grantConsentSuccess)
        }
    }

    func testGrantChargeItemActivationToastDismissal() async {
        // given
        let sut = testStore(
            for: .init(
                destination: .toast(MainDomain.ToastStates.grantConsentSuccess),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            )
        )

        // when
        await sut.send(.destination(.presented(.toast(.routeToChargeItemsList)))) { state in
            // then
            state.destination = nil
        }
    }

    func testGrantChargeItemConsentActivate_error() async {
        // given
        let sut = testStore(
            for: .init(
                destination: .grantChargeItemConsentDrawer,
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            )
        )
        let error = ConsentService.Error.unexpectedGrantConsentResponse
        sut.dependencies.consentService
            .grantConsent = { _, _ in ConsentService.GrantResult.error(error)
            }

        // when
        await sut.send(.grantChargeItemsConsentActivate) { state in
            state.destination = nil
        }

        // then
        await sut
            .receive(.response(.grantChargeItemsConsentActivate(.error(.unexpectedGrantConsentResponse)))) { state in
                state.destination = .alert(MainDomain.AlertStates.grantConsentErrorFor(error: error))
            }
    }

    func testGrantChargeItemConsentDismiss() async {
        // given
        let sut = testStore(
            for: .init(
                destination: .grantChargeItemConsentDrawer,
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            )
        )

        let profile: Profile = .init(name: "Profile Name")
        mockUserSession.profileReturnValue = Just(profile).setFailureType(to: LocalStoreError.self)
            .eraseToAnyPublisher()

        // when
        await sut.send(.grantChargeItemsConsentDismiss) { state in
            state.destination = nil
        }
    }

    func testForcedUpdateAlertNoUpdate() async {
        // given
        let sut = testStore(
            for: .init(
                destination: .none,
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            )
        )
        sut.dependencies.updateChecker.isUpdateAvailable = {
            false
        }

        // when
        await sut.send(.checkForForcedUpdates)

        await sut.receive(.response(.showUpdateAlertResponse(false)), timeout: .zero) { state in
            state.updateChecked = true
        }
    }

    func testForcedUpdateAlertUpdateAvailable() async {
        // given
        let sut = testStore(
            for: .init(
                destination: .none,
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            )
        )
        sut.dependencies.updateChecker.isUpdateAvailable = {
            true
        }

        // when
        await sut.send(.checkForForcedUpdates)

        await sut.receive(.response(.showUpdateAlertResponse(true)), timeout: .zero) { state in
            state.updateChecked = true
            state.destination = .alert(MainDomain.AlertStates.forcedUpdateAlert())
        }
    }

    func testForcedUpdateAlertUpdateAvailableButNavigationInProgress() async {
        // given
        let sut = testStore(
            for: .init(
                destination: .cardWall(.init(isNFCReady: true, profileId: UUID())),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            )
        )
        sut.dependencies.updateChecker.isUpdateAvailable = {
            true
        }

        // when
        await sut.send(.checkForForcedUpdates)

        await sut.receive(.response(.showUpdateAlertResponse(true)), timeout: .zero) { state in
            state.updateChecked = true
        }
    }

    // MARK: - A_27171 pushkey rotation hooks

    func testTask_firesForcedUpdateCheckAndPushkeyReconciliation() async {
        let reconcileAllCalled = LockIsolated(false)
        let sut = withDependencies {
            $0.pushNotificationRegistrationService.reconcileAllPushkeysIfNeeded = {
                reconcileAllCalled.setValue(true)
            }
            // `.task` also probes push onboarding; report it as already asked so this (exhaustive)
            // test only sees the two effects it is about.
            $0.pushNotificationRegistrationService.hasPresentedConsentAlert = { _ in true }
        } operation: {
            testStore()
        }
        sut.dependencies.updateChecker.isUpdateAvailable = {
            false
        }

        await sut.send(.task)
        await sut.receive(.checkForForcedUpdates)
        await sut.receive(.reconcilePushNotificationRegistrations)
        await sut.receive(.response(.showUpdateAlertResponse(false)), timeout: .zero) { state in
            state.updateChecked = true
        }
        await sut.finish()

        expect(reconcileAllCalled.value) == true
    }

    func testReconcilePushNotificationRegistrations_triggersReconcileAllPushkeysIfNeeded() async {
        let reconcileAllCalled = LockIsolated(false)
        let sut = withDependencies {
            $0.pushNotificationRegistrationService.reconcileAllPushkeysIfNeeded = {
                reconcileAllCalled.setValue(true)
            }
        } operation: {
            testStore()
        }

        await sut.send(.reconcilePushNotificationRegistrations)
        await sut.finish()

        expect(reconcileAllCalled.value) == true
    }

    func testPrescriptionListLoadSucceeded_triggersActiveProfileReconcile() async {
        let capturedProfileId = LockIsolated<UUID?>(nil)
        let sut = withDependencies {
            $0.pushNotificationRegistrationService.reconcilePushkeyIfNeeded = { profileId in
                capturedProfileId.setValue(profileId)
                return nil
            }
        } operation: {
            testStore()
        }

        await sut.send(.prescriptionList(action: .response(.loadRemotePrescriptionsAndSaveReceived(.value([]))))) {
            $0.prescriptionListState.loadingState = .value([])
        }
        await sut.finish()

        expect(capturedProfileId.value) == mockUserSession.profileId
    }

    // MARK: - Push-notification onboarding after first successful CardWall login

    private func stubSilentLoadRemoteNotAuthenticated() {
        mockPrescriptionRepository
            .silentLoadRemoteForLocaleStringForProfileIdUUIDAnyPublisherPrescriptionRepositoryLoadRemoteResultPrescriptionRepositoryErrorReturnValue =
            Just(PrescriptionRepositoryLoadRemoteResult.notAuthenticated)
                .setFailureType(to: PrescriptionRepositoryError.self)
                .eraseToAnyPublisher()
    }

    /// `.loadRemotePrescriptionsAndSave` merely accessing `environment` also resolves `drawerEvaluation`
    /// even when unused, and `pushNotificationRegistrationService` has no safe out-of-the-box test
    /// default either — both must be stubbed in the ambient scope *before* the TestStore is constructed
    /// (mutating `sut.dependencies` afterwards does not reliably take effect for either).
    private func withPushOnboardingTestDefaults<R>(
        hasPresentedConsentAlert: @escaping @Sendable (UUID) -> Bool = { _ in false },
        markConsentAlertPresented: @escaping @Sendable (UUID) -> Void = { _ in },
        _ operation: () async -> R
    ) async -> R {
        await withDependencies {
            $0.drawerEvaluation.showDrawerEvaluation = { .none }
            $0.drawerEvaluation.showDrawerEvaluationOnRefresh = { .none }
            $0.pushNotificationRegistrationService.hasPresentedConsentAlert = hasPresentedConsentAlert
            $0.pushNotificationRegistrationService.markConsentAlertPresented = markConsentAlertPresented
        } operation: {
            await operation()
        }
    }

    func testCardWallDismiss_loginSucceeded_firstTime_presentsConsentAlert() async {
        let markedProfileId = LockIsolated<UUID?>(nil)
        await withPushOnboardingTestDefaults(markConsentAlertPresented: { markedProfileId.setValue($0) }) {
            stubSilentLoadRemoteNotAuthenticated()
            let profileId = mockUserSession.profileId
            let sut = testStore(for: .init(
                destination: .cardWall(.init(isNFCReady: true, profileId: profileId)),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            sut.exhaustivity = .off(showSkippedAssertions: false)
            mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
                Just(.success(true)).eraseToAnyPublisher()

            await sut.send(.destination(.dismiss))
            await sut.receive(.response(.cardWallAuthenticationChecked(profileId: profileId, isAuthenticated: true)))
            await sut.receive(
                .response(.presentPushNotificationOnboarding(profileId: profileId, authorizationDenied: false))
            ) {
                $0.destination = .alert(MainDomain.AlertStates.pushNotificationConsentAlert)
            }
            await sut.finish()
            expect(markedProfileId.value) == profileId
        }
    }

    func testCardWallDismiss_loginSucceeded_authorizationDenied_presentsSettingsAlert() async {
        let markedProfileId = LockIsolated<UUID?>(nil)
        await withPushOnboardingTestDefaults(markConsentAlertPresented: { markedProfileId.setValue($0) }) {
            stubSilentLoadRemoteNotAuthenticated()
            let profileId = mockUserSession.profileId
            let sut = testStore(for: .init(
                destination: .cardWall(.init(isNFCReady: true, profileId: profileId)),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            sut.exhaustivity = .off(showSkippedAssertions: false)
            sut.dependencies.apnsRegistrationService.isAuthorizationDenied = { true }
            mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
                Just(.success(true)).eraseToAnyPublisher()

            await sut.send(.destination(.dismiss))
            await sut.receive(.response(.cardWallAuthenticationChecked(profileId: profileId, isAuthenticated: true)))
            await sut.receive(
                .response(.presentPushNotificationOnboarding(profileId: profileId, authorizationDenied: true))
            ) {
                $0.destination = .alert(MainDomain.AlertStates.pushNotificationSettingsAlert)
            }
            await sut.finish()
            // OS permission denied: only the settings-redirect was shown, not the real consent question —
            // must not be marked as "presented" so the real question still gets asked once fixed.
            expect(markedProfileId.value).to(beNil())
        }
    }

    func testCardWallDismiss_loginCancelled_doesNotPresentAlert() async {
        let markedProfileId = LockIsolated<UUID?>(nil)
        await withPushOnboardingTestDefaults(markConsentAlertPresented: { markedProfileId.setValue($0) }) {
            stubSilentLoadRemoteNotAuthenticated()
            let profileId = mockUserSession.profileId
            let sut = testStore(for: .init(
                destination: .cardWall(.init(isNFCReady: true, profileId: profileId)),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            sut.exhaustivity = .off(showSkippedAssertions: false)
            mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
                Just(.success(false)).eraseToAnyPublisher()

            await sut.send(.destination(.dismiss))
            await sut.receive(.response(.cardWallAuthenticationChecked(profileId: profileId, isAuthenticated: false)))
            await sut.finish()
            // Not authenticated: the shared "already asked" flag must not be touched.
            expect(markedProfileId.value).to(beNil())
        }
    }

    func testCardWallDismiss_alreadyAskedForProfile_doesNotAskAgain() async {
        // Shares the same "asked once" flag as the Settings-screen consent prompt — simulate that it
        // was already presented (there or here, doesn't matter which).
        await withPushOnboardingTestDefaults(hasPresentedConsentAlert: { _ in true }) {
            stubSilentLoadRemoteNotAuthenticated()
            let profileId = mockUserSession.profileId
            let sut = testStore(for: .init(
                destination: .cardWall(.init(isNFCReady: true, profileId: profileId)),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            sut.exhaustivity = .off(showSkippedAssertions: false)

            await sut.send(.destination(.dismiss))
            await sut.finish()
            // No `.cardWallAuthenticationChecked` is received: the profile was already asked, so the
            // async isAuthenticated() probe is skipped entirely.
            expect(self.mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverCalled) == false
        }
    }

    func testExtAuthPendingHide_loginSucceeded_firstTime_presentsConsentAlert() async {
        await withPushOnboardingTestDefaults {
            stubSilentLoadRemoteNotAuthenticated()
            let profileId = mockUserSession.profileId
            let sut = testStore(for: .init(
                destination: .cardWall(.init(isNFCReady: true, profileId: profileId)),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            sut.exhaustivity = .off(showSkippedAssertions: false)
            mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
                Just(.success(true)).eraseToAnyPublisher()

            await sut.send(.extAuthPending(action: .hide))
            await sut.receive(.response(.cardWallAuthenticationChecked(profileId: profileId, isAuthenticated: true)))
            await sut.receive(
                .response(.presentPushNotificationOnboarding(profileId: profileId, authorizationDenied: false))
            ) {
                $0.destination = .alert(MainDomain.AlertStates.pushNotificationConsentAlert)
            }
            await sut.finish()
        }
    }

    func testCardWallDelegateClose_extAuthHandoff_doesNotProbeOrPresentAlert() async {
        await withPushOnboardingTestDefaults {
            stubSilentLoadRemoteNotAuthenticated()
            let profileId = mockUserSession.profileId
            let sut = testStore(for: .init(
                destination: .cardWall(.init(isNFCReady: true, profileId: profileId)),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))
            sut.exhaustivity = .off(showSkippedAssertions: false)

            // `.cardWall(.delegate(.close))` is only sent for the external-authenticator hand-off
            // (opening Safari), never a completed login — this must not trigger an authentication
            // probe or alert.
            await sut.send(.destination(.presented(.cardWall(.delegate(.close)))))
            await sut.finish()
            expect(self.mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverCalled) == false
        }
    }

    // MARK: - Push onboarding on app open (already authenticated at launch)

    func testTask_authenticated_firstTime_presentsConsentAlert() async {
        let markedProfileId = LockIsolated<UUID?>(nil)
        let reconcileAllCalled = LockIsolated(false)
        await withPushOnboardingTestDefaults(markConsentAlertPresented: { markedProfileId.setValue($0) }) {
            let profileId = mockUserSession.profileId
            let sut = withDependencies {
                $0.pushNotificationRegistrationService.reconcileAllPushkeysIfNeeded = {
                    reconcileAllCalled.setValue(true)
                }
            } operation: {
                testStore()
            }
            sut.dependencies.updateChecker.isUpdateAvailable = { false }
            mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
                Just(.success(true)).eraseToAnyPublisher()

            await sut.send(.task)
            // The two pre-existing `.task` effects, unaffected by the push onboarding probe.
            await sut.receive(.checkForForcedUpdates)
            await sut.receive(.reconcilePushNotificationRegistrations)
            await sut.receive(.response(.showUpdateAlertResponse(false))) { state in
                state.updateChecked = true
            }
            // The profile was authenticated before the app was even started, so the probe reports
            // `true` without any card wall involvement.
            await sut.receive(.response(.cardWallAuthenticationChecked(profileId: profileId, isAuthenticated: true)))
            await sut.receive(
                .response(.presentPushNotificationOnboarding(profileId: profileId, authorizationDenied: false))
            ) { state in
                state.destination = .alert(MainDomain.AlertStates.pushNotificationConsentAlert)
            }
            await sut.finish()

            expect(markedProfileId.value) == profileId
            expect(reconcileAllCalled.value) == true
        }
    }

    func testTask_alreadyPresented_doesNotPresentAlert() async {
        let markConsentAlertPresentedCalled = LockIsolated(false)
        let reconcileAllCalled = LockIsolated(false)
        await withPushOnboardingTestDefaults(
            hasPresentedConsentAlert: { _ in true },
            markConsentAlertPresented: { _ in markConsentAlertPresentedCalled.setValue(true) }
        ) {
            let sut = withDependencies {
                $0.pushNotificationRegistrationService.reconcileAllPushkeysIfNeeded = {
                    reconcileAllCalled.setValue(true)
                }
            } operation: {
                testStore()
            }
            sut.dependencies.updateChecker.isUpdateAvailable = { false }

            await sut.send(.task)
            await sut.receive(.checkForForcedUpdates)
            await sut.receive(.reconcilePushNotificationRegistrations)
            await sut.receive(.response(.showUpdateAlertResponse(false))) { state in
                state.updateChecked = true
            }
            // Nothing else: `checkFirstLoginPushOnboarding` returns `.none` for a profile that was
            // already asked, so no authentication probe is even started.
            await sut.finish()

            expect(self.mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverCalled) == false
            expect(markConsentAlertPresentedCalled.value) == false
            expect(reconcileAllCalled.value) == true
        }
    }

    func testTask_notAuthenticated_doesNotPresentAlert() async {
        let markConsentAlertPresentedCalled = LockIsolated(false)
        await withPushOnboardingTestDefaults(
            markConsentAlertPresented: { _ in markConsentAlertPresentedCalled.setValue(true) }
        ) {
            let profileId = mockUserSession.profileId
            let sut = withDependencies {
                $0.pushNotificationRegistrationService.reconcileAllPushkeysIfNeeded = {}
            } operation: {
                testStore()
            }
            sut.dependencies.updateChecker.isUpdateAvailable = { false }
            mockLoginHandler.isAuthenticatedAnyPublisherResultBoolLoginHandlerErrorNeverReturnValue =
                Just(.success(false)).eraseToAnyPublisher()

            await sut.send(.task)
            await sut.receive(.checkForForcedUpdates)
            await sut.receive(.reconcilePushNotificationRegistrations)
            await sut.receive(.response(.showUpdateAlertResponse(false))) { state in
                state.updateChecked = true
            }
            // The probe runs but reports "not logged in", which ends the chain: no
            // `presentPushNotificationOnboarding`, no alert, nothing marked as asked.
            await sut.receive(.response(.cardWallAuthenticationChecked(profileId: profileId, isAuthenticated: false)))
            await sut.finish()

            expect(markConsentAlertPresentedCalled.value) == false
        }
    }

    func testPushNotificationConfirmEnable_registersAndSubscribesAllChannels() async {
        let profileId = mockUserSession.profileId
        let calledProfileId = LockIsolated<UUID?>(nil)

        await withDependencies {
            $0.pushNotificationRegistrationService.registerAndSubscribeAllChannels = { id in
                calledProfileId.setValue(id)
                return .registeredAndSubscribed
            }
        } operation: {
            let sut = testStore(for: .init(
                destination: .alert(MainDomain.AlertStates.pushNotificationConsentAlert),
                prescriptionListState: .init(),
                horizontalProfileSelectionState: .init()
            ))

            await sut.send(.destination(.presented(.alert(.pushNotificationConfirmEnable)))) {
                $0.destination = nil
            }
        }
        expect(calledProfileId.value) == profileId
    }

    func testPushNotificationDecline_dismissesAlert() async {
        let sut = testStore(for: .init(
            destination: .alert(MainDomain.AlertStates.pushNotificationConsentAlert),
            prescriptionListState: .init(),
            horizontalProfileSelectionState: .init()
        ))

        await sut.send(.destination(.presented(.alert(.pushNotificationDecline)))) {
            $0.destination = nil
        }
    }

    func testPushNotificationOpenSettings_opensSystemSettingsURL() async {
        let openedURL = LockIsolated<URL?>(nil)
        let sut = testStore(for: .init(
            destination: .alert(MainDomain.AlertStates.pushNotificationSettingsAlert),
            prescriptionListState: .init(),
            horizontalProfileSelectionState: .init()
        ))

        sut.dependencies.openURLHandler.open = { url in
            openedURL.setValue(url)
            return true
        }

        await sut.send(.destination(.presented(.alert(.pushNotificationOpenSettings)))) {
            $0.destination = nil
        }
        expect(openedURL.value?.absoluteString) == UIApplication.openSettingsURLString
    }
}

extension MainDomainTests {
    enum Fixtures {
        static let newProfile: Profile = .init(name: "SomeName", insuranceType: .unknown)

        static let privateProfile: Profile = .init(name: "SomeName", insuranceType: .pKV)

        static func privateProfileWithHidden(welcomeDrawer: Bool = false, consentDrawer: Bool = false) -> Profile {
            .init(
                name: "SomeName",
                insuranceType: .pKV,
                hideWelcomeDrawerOnMainView: welcomeDrawer,
                hidePkvConsentDrawerOnMainView: consentDrawer
            )
        }
    }
}
