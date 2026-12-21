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

import CodedError
import Combine
import CombineSchedulers
import ComposableArchitecture
@testable import eRpFeatures
import eRpKit
import eRpResources
import FeatureHelpers
import IDP
import Nimble
import Synchronization
import XCTest

@MainActor
final class PrescriptionDetailDomainTests: XCTestCase {
    let testScheduler = DispatchQueue.immediate
    let uiDateFormatter = UIDateFormatter(fhirDateFormatter: FHIRDateFormatter.shared)
    let mockMatrixCodeGenerator = MockErxMatrixCodeGenerator()

    typealias TestStore = TestStoreOf<PrescriptionDetailDomain>

    func testStore(
        _ state: PrescriptionDetailDomain.State? = nil,
        withDependencies prepareDependencies: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStore {
        let schedulers = Schedulers(uiScheduler: testScheduler.eraseToAnyScheduler())
        let userSessionContainer = UsersSessionContainerMock()
        userSessionContainer.userSession = MockUserSession()

        return TestStore(initialState: state ?? Self.Fixtures.prescriptionDetailDomainInitialState) {
            PrescriptionDetailDomain()
        } withDependencies: { dependencies in
            dependencies.changeableUserSessionContainer = userSessionContainer
            dependencies.schedulers = schedulers
            dependencies.fhirDateFormatter = FHIRDateFormatter.shared
            dependencies.uiDateFormatter = uiDateFormatter
            dependencies.erxMatrixCodeGenerator = mockMatrixCodeGenerator
            prepareDependencies(&dependencies)
        }
    }

    /// Tests the case when delete was hit but in the alert 'No' was chosen.
    func testCancelDeleteWithAlert() async {
        let store = testStore()

        // when
        await store.send(.delete) { sut in
            // then
            sut.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteAlertState)
        }
        await store.send(.destination(.dismiss)) { sut in
            // then
            sut.destination = nil
        }
    }

    /// Tests the case when delete was hit and in the alert 'Yes' was chosen.
    func testDeleteWithAlertSuccess() async {
        let store = testStore()
        store.dependencies.erxTaskRepository.deleteTask = { _, _ in }
        // when
        await store.send(.delete) { sut in
            // then
            sut.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteAlertState)
        }
        await store.send(.destination(.presented(.alert(.confirmedDelete)))) { sut in
            // then
            sut.isDeleting = true
            sut.destination = nil
        }
        await store.receive(.response(.taskDeletedReceived(Result.success(true)))) { state in
            // then
            state.isDeleting = false
            state.destination = nil
        }
        await store.receive(.delegate(.close))
    }

    /// Tests the case when delete was hit and deletion has failed when not being logged in
    func testDeleteWhenNotLoggedIn() async {
        let store = testStore()
        let expectedError = ErxRepositoryError
            .remote(.fhirClient(.http(.init(httpClientError: .authentication(IDPError.tokenUnavailable),
                                            operationOutcome: nil))))
        store.dependencies.erxTaskRepository.deleteTask = { _, _ in
            throw expectedError
        }
        // when
        await store.send(.delete) { sut in
            // then
            sut.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteAlertState)
        }
        await store.send(.destination(.presented(.alert(.confirmedDelete)))) { sut in
            // then
            sut.destination = nil
            sut.isDeleting = true
        }
        await store.receive(.response(.taskDeletedReceived(Result.failure(expectedError)))) { state in
            // then
            state.destination = .alert(PrescriptionDetailDomain.Alerts.missingTokenAlertState())
            state.isDeleting = false
        }
        await store.send(.destination(.dismiss)) { state in
            state.destination = nil
        }

        await store.send(.delegate(.close))
    }

    /// Tests the case when delete was hit and deletion has failed with other errors.
    func testDeleteWithOtherErrorMessage() async {
        let store = testStore()
        let expectedError = ErxRepositoryError.local(.notImplemented)
        store.dependencies.erxTaskRepository.deleteTask = { _, _ in
            throw expectedError
        }
        // when
        await store.send(.delete) { sut in
            // then
            sut.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteAlertState)
        }
        await store.send(.destination(.presented(.alert(.confirmedDelete)))) { sut in
            // then
            sut.isDeleting = true
            sut.destination = nil
        }
        await store.receive(.response(.taskDeletedReceived(
            Result.failure(ErxRepositoryError.local(.notImplemented))
        ))) { state in
            // then
            state.isDeleting = false
            state.destination = .alert(
                PrescriptionDetailDomain.Alerts.deleteFailedAlertState(
                    error: ErxRepositoryError.local(.notImplemented),
                    localizedError: ErxRepositoryError.local(.notImplemented).localizedDescriptionWithErrorList
                )
            )
        }
        await store.send(.setNavigation(tag: nil)) { state in
            state.destination = nil
        }
        await store.send(.delegate(.close))
    }

    func testDeletingPrescriptionInProgress() async {
        await withDependencies {
            $0.date = DateGenerator { Date() }
            $0.erxTaskRepository.deleteTask = { _, _ in }
        } operation: {
            let prescription = Prescription(
                erxTask: ErxTask.Fixtures.erxTaskInProgressAndValid,
                date: TestDate.defaultReferenceDate
            )
            let sut = testStore(.init(
                prescription: prescription,
                isArchived: true
            ))

            await sut.send(.delete) {
                $0.destination = .alert(ErpAlertState(
                    title: L10n.dtlBtnDeleteDisabledNote,
                    actions: {
                        ButtonState(role: .cancel, action: .dismiss) {
                            .init(L10n.alertBtnOk)
                        }
                    }
                ))
            }
        }
    }

    func testDeletingPrescriptionWithDirectAssignment() async {
        let prescription = Prescription(
            erxTask: ErxTask.Fixtures.erxTaskDirectAssigned
        )
        let sut = testStore(.init(
            prescription: prescription,
            isArchived: true
        ))

        await withDependencies {
            $0.erxTaskRepository.deleteTask = { _, _ in }
        } operation: {
            await sut.send(.delete) {
                $0.destination = .alert(ErpAlertState(
                    title: L10n.prscDeleteNoteDirectAssignment,
                    actions: {
                        ButtonState(role: .cancel, action: .dismiss) {
                            .init(L10n.alertBtnOk)
                        }
                    }
                ))
            }
        }
    }

    func testCancelDeletingPrescriptionAndChargeItemPKV() async {
        let prescription = Prescription(
            erxTask: ErxTask.Fixtures.erxTaskOnlyPKV
        )
        let store = testStore(.init(
            prescription: prescription,
            isArchived: true
        ))
        await store.send(.delete) { sut in
            sut.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteAlertState)
        }
        await store.send(.destination(.presented(.alert(.confirmedDelete)))) {
            $0.destination = nil
        }
        await store.receive(.showConfirmDeleteChargeItemAlert) {
            $0.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteWithChargeItemAlertState)
        }
        await store.send(.destination(.dismiss)) { sut in
            sut.destination = nil
        }
    }

    func testDeletingPrescriptionPKV() async {
        let prescription = Prescription(
            erxTask: ErxTask.Fixtures.erxTaskOnlyPKV
        )
        let store = testStore(.init(
            prescription: prescription,
            isArchived: true
        ))
        store.dependencies.erxTaskRepository.deleteTask = { _, _ in }
        store.dependencies.erxTaskRepository.deleteChargeItems = { _, _ in }
        store.dependencies.erxTaskRepository.loadRemoteChargeItems = { _ in
            [ErxChargeItem.Fixtures.chargeItemWithTaskOnlyPKV.sparseChargeItem]
        }
        await store.send(.delete) {
            $0.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteAlertState)
        }
        await store.send(.destination(.presented(.alert(.confirmedDelete)))) {
            $0.destination = nil
        }
        await store.receive(.showConfirmDeleteChargeItemAlert) {
            $0.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteWithChargeItemAlertState)
        }
        await store.send(.destination(.presented(.alert(.confirmedDeleteWithChargeItem)))) {
            $0.isDeleting = true
            $0.destination = nil
        }
        await store.receive(.response(.taskDeletedReceived(Result.success(true))))
        await store.receive(.response(.chargeItemDeletedReceived(.success(true)))) {
            $0.isDeleting = false
        }
        await store.receive(.delegate(.close))
    }

    func testDeletingChargeItemWithErrorMessage() async {
        let prescription = Prescription(
            erxTask: ErxTask.Fixtures.erxTaskOnlyPKV
        )
        let expectedError = ErxRepositoryError.local(.notImplemented)
        let store = testStore(.init(
            prescription: prescription,
            isArchived: true
        ))
        store.dependencies.erxTaskRepository.deleteTask = { _, _ in }
        store.dependencies.erxTaskRepository.deleteChargeItems = { _, _ in
            throw expectedError
        }
        store.dependencies.erxTaskRepository.loadRemoteChargeItems = { _ in
            [ErxChargeItem.Fixtures.chargeItemWithTaskOnlyPKV.sparseChargeItem]
        }
        await store.send(.delete) { sut in
            sut.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteAlertState)
        }
        await store.send(.destination(.presented(.alert(.confirmedDelete)))) { sut in
            sut.destination = nil
        }
        await store.receive(.showConfirmDeleteChargeItemAlert) {
            $0.destination = .alert(PrescriptionDetailDomain.Alerts.confirmDeleteWithChargeItemAlertState)
        }
        await store.send(.destination(.presented(.alert(.confirmedDeleteWithChargeItem)))) {
            $0.isDeleting = true
            $0.destination = nil
        }
        await store.receive(.response(.taskDeletedReceived(Result.success(true))))
        await store.receive(.response(.chargeItemDeletedReceived(
            Result.failure(ErxRepositoryError.local(.notImplemented))
        ))) { state in
            state.isDeleting = false
            state.destination = .alert(
                PrescriptionDetailDomain.Alerts.deleteFailedAlertState(
                    error: ErxRepositoryError.local(.notImplemented),
                    localizedError: ErxRepositoryError.local(.notImplemented).localizedDescriptionWithErrorList
                )
            )
        }
    }

    /// Test redeem low-detail prescriptions.
    func testManualRedeemScannedTaskWithoutCommunicationsOrAvsTransactions() async {
        let dateToday = Date()
        var erxTask = ErxTask.Fixtures.scannedTask
        let store = testStore(
            .init(
                prescription: Prescription(erxTask: erxTask),
                isArchived: false
            )
        )
        let expectedRedeemDate = FHIRDateFormatter.shared.stringWithLongUTCTimeZone(from: dateToday)
        let prescription = Prescription(erxTask: erxTask, date: dateToday)
        erxTask.update(with: expectedRedeemDate)
        let expectedPrescription = Prescription(
            erxTask: erxTask,
            date: dateToday
        )
        store.dependencies.dateProvider = { dateToday }
        store.dependencies.erxTaskRepository.saveTask = { _, _ in }
        // when
        await store.send(.toggleRedeemPrescription) { sut in
            // then
            sut.prescription = expectedPrescription
            sut.isArchived = true
        }
        await store.receive(.response(.redeemedOnSavedReceived(true)))
        await store.send(.toggleRedeemPrescription) { sut in
            // then
            sut.prescription = prescription
            sut.isArchived = false
        }
        await store.receive(.response(.redeemedOnSavedReceived(true)))
    }

    func testManualRedeemScannedTaskWithAVSTransaction() async {
        let dateToday = Date()
        // given a scanned tasks that has been redeemed (via avs) before
        let erxTask = ErxTask.Fixtures.scannedTaskWithAVSTransaction
        let store = testStore(
            .init(
                prescription: Prescription(erxTask: erxTask),
                isArchived: true
            )
        ) { dependencies in
            dependencies.dateProvider = { dateToday }
            dependencies.erxTaskRepository.saveTask = { _, _ in }
        }

        // when trying to toggle the state manually
        await store.send(.toggleRedeemPrescription)
        // then no state change should be allowed
    }

    func testManualRedeemARemoteTask() async {
        let dateToday = Date()
        // given a tasks that has been loaded from fachdienst
        let store = testStore { dependencies in
            dependencies.dateProvider = { dateToday }
            dependencies.erxTaskRepository.saveTask = { _, _ in }
        }

        // when trying to toggle the state manually
        await store.send(.toggleRedeemPrescription)
        // then no state change should be allowed
    }

    func testShowDirectAssignmentInfo() async {
        let sut = testStore()

        await sut.send(.setNavigation(tag: .directAssignmentInfo)) {
            $0.destination = .directAssignmentInfo(.init())
        }
    }

    func testShowEmergencyServiceFeeInfo() async {
        let sut = testStore()

        await sut.send(.setNavigation(tag: .emergencyServiceFeeInfo)) {
            $0.destination = .emergencyServiceFeeInfo(.init())
        }
    }

    func testShowCoPaymentInfo() async throws {
        let erxTaskWithSubjectToChargeStatus = ErxTask.Fixtures.erxTask3
        let sut = testStore(
            .init(
                prescription: Prescription(
                    erxTask: erxTaskWithSubjectToChargeStatus
                ),
                isArchived: false
            )
        )
        let expectedCoPaymentState = try CoPaymentDomain.State(
            status: XCTUnwrap(erxTaskWithSubjectToChargeStatus.medicationRequest.coPaymentStatus)
        )

        await sut.send(.setNavigation(tag: .coPaymentInfo)) {
            $0.destination = .coPaymentInfo(expectedCoPaymentState)
        }
    }

    func testNotShowingCoPaymentInfo() async {
        let taskWithoutCoPaymentInfo = ErxTask.Fixtures.erxTask12
        let sut = testStore(
            .init(
                prescription: Prescription(erxTask: taskWithoutCoPaymentInfo),
                isArchived: false
            )
        )

        // then no state change expected
        await sut.send(.setNavigation(tag: .coPaymentInfo))
    }

    func testShowCoPaymentInfoState_noCharge() async throws {
        let erxTaskWithNoSubjectToChargeStatus = ErxTask.Fixtures.erxTask2
        let sut = testStore(
            .init(
                prescription: Prescription(
                    erxTask: erxTaskWithNoSubjectToChargeStatus
                ),
                isArchived: false
            )
        )
        let expectedCoPaymentState = try CoPaymentDomain.State(
            status: XCTUnwrap(erxTaskWithNoSubjectToChargeStatus.medicationRequest.coPaymentStatus)
        )

        await sut.send(.setNavigation(tag: .coPaymentInfo)) {
            $0.destination = .coPaymentInfo(expectedCoPaymentState)
        }
    }

    @available(iOS 18.0, *)
    func testOpenUrlGesundBundle() async {
        let openedURL = Mutex<URL?>(nil)
        let sut = testStore { dependencies in
            dependencies.openURLHandler.canOpenURL = { _ in true }
            dependencies.openURLHandler.open = { url in
                openedURL.withLock { $0 = url }
                return true
            }
        }

        expect(openedURL.withLock { $0 }).to(beNil())
        await sut.send(.openUrlGesundBundDe)
        expect(openedURL.withLock { $0 }).to(equal(URL(string: "https://gesund.bund.de")))
    }

    func testShowPrescriptionValidityInfo() async {
        let sut = testStore()
        let expectedValidityInfo = PrescriptionValidityDomain.State(
            acceptBeginDisplayDate: uiDateFormatter.date(sut.state.prescription.authoredOn),
            acceptEndDisplayDate: uiDateFormatter.date(
                sut.state.prescription.acceptedUntil,
                advancedBy: -60 * 60 * 24
            ),
            expiresBeginDisplayDate: uiDateFormatter.date(sut.state.prescription.acceptedUntil),
            expiresEndDisplayDate: uiDateFormatter.date(sut.state.prescription.expiresOn, advancedBy: -60 * 60 * 24),
            isMVO: false
        )

        await sut.send(.setNavigation(tag: .prescriptionValidityInfo)) {
            $0.destination = .prescriptionValidityInfo(expectedValidityInfo)
        }
    }

    func testShowErrorInfo() async {
        let sut = testStore()

        await sut.send(.setNavigation(tag: .errorInfo)) {
            $0.destination = .errorInfo(.init())
        }
    }

    func testShowSubstitutionInfo() async {
        let sut = testStore()

        await sut.send(.setNavigation(tag: .substitutionInfo)) {
            $0.destination = .substitutionInfo(.init(substitutionAllowed: true))
        }
    }

    func testShowScannedPrescriptionInfo() async {
        let sut = testStore()

        await sut.send(.setNavigation(tag: .scannedPrescriptionInfo)) {
            $0.destination = .scannedPrescriptionInfo(.init())
        }
    }

    func testLoadingImageAndShowShareSheet() async throws {
        let sut = testStore()
        let expectedUrl =
            try XCTUnwrap(URL( // swiftlint:disable:next line_length
                string: "https://erezept.gematik.de/prescription#%5B%222390f983-1e67-11b2-8555-63bf44e44fb8%7Ce46ab30636811adaa210a719021701895f5787cab2c65420ffd02b3df25f6e24%7CSaflorbl%C3%BCten-Extrakt%20Pulver%20Peroral%22%5D"
            ))
        let expectedImage = mockMatrixCodeGenerator.uiImage
        let expectedLoadingState: LoadingState<UIImage, PrescriptionDetailDomain.LoadingImageError> =
            .value(expectedImage)

        let expectedShareState = ShareSheetDomain.State(
            string: L10n.dmcTxtShareMessage("Saflorblüten-Extrakt Pulver Peroral").text,
            url: expectedUrl,
            dataMatrixCodeImage: ImageGenerator.testValue.addCaption(UIImage(), "", "")
        )
        await sut.send(.loadMatrixCodeImage(screenSize: CGSize(width: 100.0, height: 100.0))) {
            $0.loadingState = .loading(nil)
        }

        await sut.receive(.response(.matrixCodeImageReceived(expectedLoadingState))) {
            $0.loadingState = expectedLoadingState
            $0.destination = .sharePrescription(expectedShareState)
        }
    }

    func testLoadingImageAndShowShareSheetWithError() async throws {
        let sut = testStore()
        let expectedUrl =
            try XCTUnwrap(URL( // swiftlint:disable:next line_length
                string: "https://erezept.gematik.de/prescription#%5B%222390f983-1e67-11b2-8555-63bf44e44fb8%7Ce46ab30636811adaa210a719021701895f5787cab2c65420ffd02b3df25f6e24%7CSaflorbl%C3%BCten-Extrakt%20Pulver%20Peroral%22%5D"
            ))
        let expectedImage = mockMatrixCodeGenerator.uiImage
        let expectedLoadingState: LoadingState<UIImage, PrescriptionDetailDomain.LoadingImageError> =
            .value(expectedImage)

        let expectedShareState = ShareSheetDomain.State(
            string: L10n.dmcTxtShareMessage("Saflorblüten-Extrakt Pulver Peroral").text,
            url: expectedUrl,
            dataMatrixCodeImage: ImageGenerator.testValue.addCaption(UIImage(), "", "")
        )
        await sut.send(.loadMatrixCodeImage(screenSize: CGSize(width: 100.0, height: 100.0))) {
            $0.loadingState = .loading(nil)
        }

        await sut.receive(.response(.matrixCodeImageReceived(expectedLoadingState))) {
            $0.loadingState = expectedLoadingState
            $0.destination = .sharePrescription(expectedShareState)
        }

        let expectedError = ShareSheetDomain.Error.shareFailure("038.01")
        await sut
            .send(.destination(.presented(.sharePrescription(.delegate(ShareSheetDomain.Action.Delegate
                    .close(expectedError)))))) {
                $0.destination = nil
            }

        await sut.receive(.showAlert(expectedError)) {
            $0.destination = .alert(.init(for: expectedError, title: L10n.dmcAlertTitle))
        }
    }

    func testShowTechnicalInformations() async {
        let sut = testStore()
        let expectedState = TechnicalInformationsDomain.State(
            taskId: sut.state.prescription.erxTask.identifier,
            accessCode: sut.state.prescription.erxTask.accessCode
        )

        await sut.send(.setNavigation(tag: .technicalInformations)) {
            $0.destination = .technicalInformations(expectedState)
        }
    }

    func testShowPatient() async throws {
        let sut = testStore()
        let expectedState = try PatientDomain.State(
            patient: XCTUnwrap(sut.state.prescription.patient)
        )

        await sut.send(.setNavigation(tag: .patient)) {
            $0.destination = .patient(expectedState)
        }
    }

    func testShowPractitioner() async throws {
        let sut = testStore()
        let expectedState = try PractitionerDomain.State(
            practitioner: XCTUnwrap(sut.state.prescription.practitioner)
        )

        await sut.send(.setNavigation(tag: .practitioner)) {
            $0.destination = .practitioner(expectedState)
        }
    }

    func testShowOrganization() async throws {
        let sut = testStore()
        let expectedState = try OrganizationDomain.State(
            organization: XCTUnwrap(sut.state.prescription.organization)
        )

        await sut.send(.setNavigation(tag: .organization)) {
            $0.destination = .organization(expectedState)
        }
    }

    func testShowAccidentInfo() async throws {
        let sut = testStore()
        let expectedState = try AccidentInfoDomain.State(
            accidentInfo: XCTUnwrap(sut.state.prescription.medicationRequest.accidentInfo)
        )

        await sut.send(.setNavigation(tag: .accidentInfo)) {
            $0.destination = .accidentInfo(expectedState)
        }
    }

    func testShowMedication_when_not_dispensed() async throws {
        let sut = testStore()
        let expectedState = try MedicationDomain.State(
            subscribed: XCTUnwrap(sut.state.prescription.medication)
        )

        await sut.send(.setNavigation(tag: .medication)) {
            $0.destination = .medication(expectedState)
        }
    }

    func testShowMedicationOverview_when_dispensed() async throws {
        let redeemedPrescription = Prescription(
            erxTask: ErxTask.Fixtures.erxTaskRedeemed
        )
        let sut = testStore(.init(prescription: redeemedPrescription, isArchived: true))
        let expectedState = try MedicationOverviewDomain.State(
            subscribed: XCTUnwrap(redeemedPrescription.medication),
            dispensed: redeemedPrescription.medicationDispenses
        )

        await sut.send(.setNavigation(tag: .medication)) {
            $0.destination = .medicationOverview(expectedState)
        }
    }

    func testUpdateMedicationName() async {
        let authoredOn = TestDate.createFormattedDate(.today)
        let expiresOn = TestDate.createFormattedDate(.ninetyTwoDaysAhead)
        let acceptedUntil = TestDate.createFormattedDate(.tomorrow)
        let expectedErxTask = Self.Fixtures.erxTaskFixtureWith(
            erxMedication: ErxMedication(
                name: "Hustenbonbons",
                pzn: "06876512",
                amount: ErxMedication.Ratio(
                    numerator: ErxMedication.Quantity(value: "10", unit: "St.")
                ),
                dosageForm: "PUL",
                normSizeCode: "N1",
                batch: .init(
                    lotNumber: "TOTO-5236-VL",
                    expiresOn: "12.12.2024"
                ),
                packaging: "Box",
                manufacturingInstructions: "Anleitung beiliegend",
                ingredients: []
            ),
            authoredOn: authoredOn,
            expiresOn: expiresOn,
            acceptedUntil: acceptedUntil
        )

        let sut = testStore(
            PrescriptionDetailDomain.State(
                prescription: Prescription(
                    erxTask: Self.Fixtures.erxTaskFixtureWith(
                        erxMedication: Self.Fixtures.medicationFixture,
                        authoredOn: authoredOn,
                        expiresOn: expiresOn,
                        acceptedUntil: acceptedUntil
                    )
                ),
                isArchived: false
            )
        )
        let validName = "Hustenbonbons"
        sut.dependencies.erxTaskRepository.saveTask = { _, _ in }

        await sut.send(.pencilButtonTapped) { state in
            state.focus = .medicationName
        }

        await sut.send(.setName(validName)) { state in
            state.prescription = Prescription(
                erxTask: expectedErxTask
            )
        }

        await sut.receive(.response(.changeNameReceived(.success(expectedErxTask))))

        // Set name again but now the repo returns an error
        let error = ErxRepositoryError.remote(.notImplemented)
        sut.dependencies.erxTaskRepository.saveTask = { _, _ in
            throw error
        }
        await sut.send(.setName("Hustenbonbonssss")) { state in
            state.prescription = Prescription(
                erxTask: Self.Fixtures.erxTaskFixtureWith(
                    erxMedication: ErxMedication(
                        name: "Hustenbonbonssss",
                        pzn: "06876512",
                        amount: ErxMedication.Ratio(
                            numerator: ErxMedication.Quantity(value: "10", unit: "St.")
                        ),
                        dosageForm: "PUL",
                        normSizeCode: "N1",
                        batch: .init(
                            lotNumber: "TOTO-5236-VL",
                            expiresOn: "12.12.2024"
                        ),
                        packaging: "Box",
                        manufacturingInstructions: "Anleitung beiliegend",
                        ingredients: []
                    ),
                    authoredOn: authoredOn,
                    expiresOn: expiresOn,
                    acceptedUntil: acceptedUntil
                )
            )
        }

        await sut.receive(.response(.changeNameReceived(Result.failure(error)))) { state in
            state.destination = .alert(PrescriptionDetailDomain.Alerts.changeNameReceivedAlertState(error: error))
        }
    }

    func testUpdateMedicationNameEmptyFailure() async {
        let sut = testStore()
        let invalidName = " "

        await sut.send(.setName(invalidName))
    }

    func testMedicationReminderButtonTapped_medicationReminderParser() async {
        // given
        let medicationSchedule = Self.Fixtures.medicationSchedule
        let sut = testStore(
            withDependencies: { dependencies in
                dependencies.medicationReminderParser = MedicationReminderParser(parse: { _ in
                    medicationSchedule
                })
            }
        )

        // then
        await sut.send(.setNavigation(tag: .medicationReminder)) {
            $0.destination = .medicationReminder(.init(medicationSchedule: medicationSchedule))
        }
    }

    func testMedicationReminderButtonTapped_existingMedicationReminder() async {
        // given
        let medicationSchedule = Self.Fixtures.medicationSchedule
        let sut = testStore(
            .init(prescription: .init(
                erxTask: .init(
                    identifier: "identifier",
                    status: .ready,
                    flowType: .pharmacyOnly,
                    medicationSchedule: medicationSchedule
                )
            ),
            isArchived: false)
        )

        // then
        await sut.send(.setNavigation(tag: .medicationReminder)) {
            $0.destination = .medicationReminder(.init(medicationSchedule: medicationSchedule))
        }
    }

    func testMedicationReminderState_readsOffWhenNotificationsDisabled() {
        // An active medication schedule, so the row reads "on" only while notifications are authorized.
        var state = PrescriptionDetailDomain.State(
            prescription: .init(erxTask: .init(
                identifier: "identifier",
                status: .ready,
                flowType: .pharmacyOnly,
                medicationSchedule: Self.Fixtures.medicationSchedule // isActive == true
            )),
            isArchived: false
        )

        state.notificationsDisabled = false
        expect(state.medicationReminderState) == L10n.prscDtlTxtMedicationReminderOn.text

        state.notificationsDisabled = true
        expect(state.medicationReminderState) == L10n.prscDtlTxtMedicationReminderOff.text
    }
}

extension PrescriptionDetailDomainTests {
    enum Fixtures {
        static let medicationFixture = ErxMedication(
            name: "Saflorblüten-Extrakt Pulver Peroral",
            pzn: "06876512",
            amount: ErxMedication.Ratio(
                numerator: ErxMedication.Quantity(value: "10", unit: "St.")
            ),
            dosageForm: "PUL",
            normSizeCode: "N1",
            batch: .init(
                lotNumber: "TOTO-5236-VL",
                expiresOn: "12.12.2024"
            ),
            packaging: "Box",
            manufacturingInstructions: "Anleitung beiliegend",
            ingredients: []
        )

        static func erxTaskFixtureWith(
            erxMedication: ErxMedication,
            authoredOn: String?,
            expiresOn: String?,
            acceptedUntil: String?
        ) -> ErxTask {
            ErxTask(
                identifier: "2390f983-1e67-11b2-8555-63bf44e44fb8",
                status: .ready,
                flowType: .pharmacyOnly,
                accessCode: "e46ab30636811adaa210a719021701895f5787cab2c65420ffd02b3df25f6e24",
                fullUrl: nil,
                authoredOn: authoredOn,
                expiresOn: expiresOn,
                acceptedUntil: acceptedUntil,
                author: "Dr. Dr. med. Carsten van Storchhausen",
                medication: erxMedication,
                medicationRequest: .init(
                    substitutionAllowed: true,
                    hasEmergencyServiceFee: true,
                    accidentInfo: AccidentInfo(
                        type: .workAccident,
                        workPlaceIdentifier: "1234567890",
                        date: "9.4.2021"
                    ),
                    coPaymentStatus: .subjectToCharge
                ),
                patient: ErxPatient(
                    name: "Ludger Königsstein",
                    address: "Musterstr. 1 \n10623 Berlin",
                    birthDate: "22.6.1935",
                    phone: "555 1234567",
                    status: "Mitglied",
                    insurance: "AOK Rheinland/Hamburg",
                    insuranceId: "A123456789",
                    coverageType: .GKV
                ),
                practitioner: ErxPractitioner(
                    lanr: "123456789",
                    name: "Dr. Dr. med. Carsten van Storchhausen",
                    qualification: "Allgemeinarzt/Hausarzt",
                    email: "noreply@google.de",
                    address: "Hinter der Bahn 2\n12345 Berlin"
                ),
                organization: ErxOrganization(
                    identifier: "987654321",
                    name: "Praxis van Storchhausen",
                    phone: "555 76543321",
                    email: "noreply@praxisvonstorchhausen.de",
                    address: "Vor der Bahn 6\n54321 Berlin"
                )
            )
        }

        static let prescriptionDetailDomainStateFixture = PrescriptionDetailDomain.State(
            prescription: Prescription(
                erxTask: ErxTask(
                    identifier: "2390f983-1e67-11b2-8555-63bf44e44fb8",
                    status: .ready,
                    flowType: .pharmacyOnly,
                    accessCode: "e46ab30636811adaa210a719021701895f5787cab2c65420ffd02b3df25f6e24",
                    fullUrl: nil,
                    authoredOn: TestDate.createFormattedDate(.today),
                    expiresOn: TestDate.createFormattedDate(.ninetyTwoDaysAhead),
                    acceptedUntil: TestDate.createFormattedDate(.tomorrow),
                    author: "Dr. Dr. med. Carsten van Storchhausen",
                    medication: medicationFixture,
                    medicationRequest: .init(
                        substitutionAllowed: true,
                        hasEmergencyServiceFee: true,
                        accidentInfo: AccidentInfo(
                            type: .workAccident,
                            workPlaceIdentifier: "1234567890",
                            date: "9.4.2021"
                        ),
                        coPaymentStatus: .subjectToCharge
                    ),
                    patient: ErxPatient(
                        name: "Ludger Königsstein",
                        address: "Musterstr. 1 \n10623 Berlin",
                        birthDate: "22.6.1935",
                        phone: "555 1234567",
                        status: "Mitglied",
                        insurance: "AOK Rheinland/Hamburg",
                        insuranceId: "A123456789",
                        coverageType: .GKV
                    ),
                    practitioner: ErxPractitioner(
                        lanr: "123456789",
                        name: "Dr. Dr. med. Carsten van Storchhausen",
                        qualification: "Allgemeinarzt/Hausarzt",
                        email: "noreply@google.de",
                        address: "Hinter der Bahn 2\n12345 Berlin"
                    ),
                    organization: ErxOrganization(
                        identifier: "987654321",
                        name: "Praxis van Storchhausen",
                        phone: "555 76543321",
                        email: "noreply@praxisvonstorchhausen.de",
                        address: "Vor der Bahn 6\n54321 Berlin"
                    )
                )
            ),
            isArchived: false
        )

        static let prescriptionDetailDomainInitialState = PrescriptionDetailDomain.State(
            prescription: Prescription(
                erxTask: ErxTask(
                    identifier: "2390f983-1e67-11b2-8555-63bf44e44fb8",
                    status: .ready,
                    flowType: .pharmacyOnly,
                    accessCode: "e46ab30636811adaa210a719021701895f5787cab2c65420ffd02b3df25f6e24",
                    fullUrl: nil,
                    authoredOn: TestDate.createFormattedDate(.today),
                    expiresOn: TestDate.createFormattedDate(.ninetyTwoDaysAhead),
                    acceptedUntil: TestDate.createFormattedDate(.tomorrow),
                    author: "Dr. Dr. med. Carsten van Storchhausen",
                    medication: ErxMedication(
                        name: "Saflorblüten-Extrakt Pulver Peroral",
                        pzn: "06876512",
                        amount: ErxMedication.Ratio(
                            numerator: ErxMedication.Quantity(value: "10", unit: "St.")
                        ),
                        dosageForm: "PUL",
                        normSizeCode: "N1",
                        batch: .init(
                            lotNumber: "TOTO-5236-VL",
                            expiresOn: "12.12.2024"
                        ),
                        packaging: "Box",
                        manufacturingInstructions: "Anleitung beiliegend",
                        ingredients: []
                    ),
                    medicationRequest: .init(
                        substitutionAllowed: true,
                        hasEmergencyServiceFee: true,
                        accidentInfo: AccidentInfo(
                            type: .workAccident,
                            workPlaceIdentifier: "1234567890",
                            date: "9.4.2021"
                        ),
                        coPaymentStatus: .subjectToCharge
                    ),
                    patient: ErxPatient(
                        name: "Ludger Königsstein",
                        address: "Musterstr. 1 \n10623 Berlin",
                        birthDate: "22.6.1935",
                        phone: "555 1234567",
                        status: "Mitglied",
                        insurance: "AOK Rheinland/Hamburg",
                        insuranceId: "A123456789",
                        coverageType: .GKV
                    ),
                    practitioner: ErxPractitioner(
                        lanr: "123456789",
                        name: "Dr. Dr. med. Carsten van Storchhausen",
                        qualification: "Allgemeinarzt/Hausarzt",
                        email: "noreply@google.de",
                        address: "Hinter der Bahn 2\n12345 Berlin"
                    ),
                    organization: ErxOrganization(
                        identifier: "987654321",
                        name: "Praxis van Storchhausen",
                        phone: "555 76543321",
                        email: "noreply@praxisvonstorchhausen.de",
                        address: "Vor der Bahn 6\n54321 Berlin"
                    )
                )
            ),
            isArchived: false
        )

        static let medicationSchedule = MedicationSchedule(
            id: UUID(0),
            start: Date(),
            end: Date().addingTimeInterval(60 * 60 * 24 * 7),
            title: "dummy",
            dosageInstructions: "schedule",
            taskId: "1234.5678.9012",
            isActive: true,
            entries: [
                .init(
                    id: UUID(1),
                    title: "1",
                    hourComponent: 8,
                    minuteComponent: 0,
                    dosageForm: "Dosage",
                    amount: "2"
                ),
            ]
        )
    }
}
