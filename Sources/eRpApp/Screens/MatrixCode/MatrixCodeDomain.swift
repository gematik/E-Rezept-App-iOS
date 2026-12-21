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

import AsyncHelpers
import CodedError
import Combine
import ComposableArchitecture
import eRpKit
import eRpResources
import ErxTaskRepository
import FeatureEURedeem
import FeatureHelpers
import IdentifiedCollections
import SwiftUI

@Reducer
struct MatrixCodeDomain {
    typealias ImageLoadingState = LoadingState<
        IdentifiedArrayOf<MatrixCodeDomain.State.IdentifiedImage>,
        MatrixCodeDomain.LoadingImageError
    >

    @CodedError("023")
    enum LoadingImageError: Error, Equatable, LocalizedError {
        @ErrorCode("01")
        case matrixCodeGenerationFailed
    }

    enum MatrixCodeType: Equatable {
        case erxTask
        case erxChargeItem
    }

    @ObservableState
    struct State: Equatable {
        @Shared(.selectedProfileId) var profileId

        let type: MatrixCodeType
        var erxTasks: [ErxTask] = []
        var erxChargeItem: ErxChargeItem?
        var groupedLoadingState: ImageLoadingState = .idle
        var singleLoadingState: ImageLoadingState = .idle
        var displayMode: DisplayMode = .grouped
        var isMatrixCodeZoomed = false
        var groupedPage = 0
        var singlePage = 0
        @Presents var destination: Destination.State?

        var isEURedeemable: Bool {
            @Shared(.euRedeemPrescriptionsFeature) var euRedeemPrescriptionsFeature: Bool
            return euRedeemPrescriptionsFeature && erxTasks.contains(where: \.isEURedeemable)
        }

        var loadingState: ImageLoadingState {
            switch displayMode {
            case .grouped: groupedLoadingState
            case .single: singleLoadingState
            }
        }

        var page: Int {
            get {
                switch displayMode {
                case .grouped: groupedPage
                case .single: singlePage
                }
            }
            set {
                switch displayMode {
                case .grouped: groupedPage = newValue
                case .single: singlePage = newValue
                }
            }
        }

        /// Returns true if there are multiple erxTasks, enabling the display mode picker
        var showsDisplayModePicker: Bool {
            type == .erxTask && erxTasks.count > 1
        }

        struct IdentifiedImage: Equatable, Identifiable {
            let id: UUID
            let image: UIImage

            /// nil means not ErxTask related
            let chunk: [ErxTask]? // swiftlint:disable:this discouraged_optional_collection

            // swiftlint:disable:next discouraged_optional_collection
            init(identifier: UUID, image: UIImage, chunk: [ErxTask]?) {
                id = identifier
                self.image = image
                self.chunk = chunk
            }
        }
    }

    enum Action: Equatable {
        case pageChanged(Int)
        case displayModeChanged(DisplayMode)
        case shareButtonTapped
        case zoomButtonTapped
        case loadMatrixCodeImage(screenSize: CGSize)
        case resetNavigation
        case showAlert(ShareSheetDomain.Error)
        case response(Response)
        case delegate(Delegate)
        case destination(PresentationAction<Destination.Action>)

        enum Response: Equatable {
            case groupedMatrixCodeImageReceived(ImageLoadingState)
            case singleMatrixCodeImageReceived(ImageLoadingState)
            case redeemedOnSavedReceived(Bool)
        }

        enum Delegate: Equatable {
            case euRedeemButtonTapped
        }
    }

    @Reducer
    enum Destination {
        // sourcery: AnalyticsScreen = matrixCode_sharePrescription
        case sharePrescription(ShareSheetDomain)
        // sourcery: AnalyticsScreen = alert
        @ReducerCaseEphemeral
        case alert(ErpAlertState<Alert>)

        enum Alert: Equatable {}
    }

    @Dependency(\.schedulers) var schedulers: Schedulers
    // [REQ:gemSpec_eRp_FdV:A_20603] Usages of matrixCodeGenerator for code generation. UserProfile is neither part of
    // the screen nor the state.
    @Dependency(\.erxMatrixCodeGenerator) var erxMatrixCodeGenerator: ErxMatrixCodeGenerator
    @Dependency(\.erxTaskRepository) var erxTaskRepository: ErxTaskRepository
    @Dependency(\.fhirDateFormatter) var fhirDateFormatter: FHIRDateFormatter
    @Dependency(\.dismiss) var dismiss
    @Dependency(\.uuid) var uuid
    @Dependency(\.imageGenerator) var imageGenerator: ImageGenerator

    var body: some Reducer<State, Action> {
        Reduce(core)
            .ifLet(\.$destination, action: \.destination)
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private func core(state: inout State, action: Action) -> Effect<Action> {
        switch action {
        case let .pageChanged(index):
            state.page = index
            return .none
        case let .displayModeChanged(mode):
            state.displayMode = mode
            return .none
        case .shareButtonTapped:
            guard state.type == .erxTask,
                  let matrixCodes = state.loadingState.value,
                  matrixCodes.count > state.page else {
                return .none
            }
            let currentMatrixCode = matrixCodes[state.page]
            let medicationNames = currentMatrixCode.chunk?.compactMap { $0.medication?.displayName }
                .joined(separator: " & ") ?? L10n.dmcTxtNumberMedicationsD(currentMatrixCode.chunk?.count ?? 0).text
            state
                .destination = .sharePrescription(
                    ShareSheetDomain.State(
                        string: L10n.dmcTxtShareMessage(medicationNames).text,
                        url: currentMatrixCode.chunk?.shareUrl(),
                        dataMatrixCodeImage: imageGenerator.addCaption(
                            currentMatrixCode.image,
                            currentMatrixCode.chunk?.count == 1 ? L10n.dmcTxtCodeSingle.text : L10n
                                .dmcTxtCodeMultiple.text,
                            medicationNames
                        )
                    )
                )
            return .none
        case .zoomButtonTapped:
            state.isMatrixCodeZoomed.toggle()
            return .none
        case let .loadMatrixCodeImage(screenSize):
            switch state.type {
            case .erxTask:
                // Generate grouped images (up to 3 tasks per code)
                let chunkedTasks = stride(from: 0, to: state.erxTasks.count, by: 3).map { index in
                    state.erxTasks[index ..< min(index + 3, state.erxTasks.count)]
                }
                // Generate single images (1 task per code)
                let singleTasks = state.erxTasks.map { [$0] }

                return .concatenate(
                    .run { send in
                        var images: IdentifiedArrayOf<State.IdentifiedImage> = []
                        do {
                            for chunk in chunkedTasks {
                                try await images
                                    .append(erxMatrixCodeGenerator.publishedMatrixCode(
                                        for: Array(chunk),
                                        with: calcMatrixCodeSize(screenSize: screenSize)
                                    )
                                    .map {
                                        State.IdentifiedImage(identifier: uuid(), image: $0, chunk: Array(chunk))
                                    }
                                    .async())
                            }
                        } catch {
                            await send(.response(.groupedMatrixCodeImageReceived(.error(.matrixCodeGenerationFailed))))
                            return
                        }
                        await send(.response(.groupedMatrixCodeImageReceived(.value(images))))
                    },
                    .run { send in
                        var images: IdentifiedArrayOf<State.IdentifiedImage> = []
                        do {
                            for single in singleTasks {
                                try await images
                                    .append(erxMatrixCodeGenerator.publishedMatrixCode(
                                        for: single,
                                        with: calcMatrixCodeSize(screenSize: screenSize)
                                    )
                                    .map {
                                        State.IdentifiedImage(identifier: uuid(), image: $0, chunk: single)
                                    }
                                    .async())
                            }
                        } catch {
                            await send(.response(.singleMatrixCodeImageReceived(.error(.matrixCodeGenerationFailed))))
                            return
                        }
                        await send(.response(.singleMatrixCodeImageReceived(.value(images))))
                    }
                )
            case .erxChargeItem:
                guard let chargeItem = state.erxChargeItem
                else { return .none }

                return .publisher(
                    erxMatrixCodeGenerator.publishedMatrixCode(
                        for: chargeItem,
                        with: calcMatrixCodeSize(screenSize: screenSize)
                    )
                    .mapError { _ in
                        LoadingImageError.matrixCodeGenerationFailed
                    }
                    .map { [State.IdentifiedImage(identifier: uuid(), image: $0, chunk: nil)] }
                    .catchToLoadingStateEffect()
                    .map { .response(.groupedMatrixCodeImageReceived($0)) }
                    .receive(on: schedulers.main)
                    .eraseToAnyPublisher
                )
            }
        case let .response(.groupedMatrixCodeImageReceived(loadingState)):
            if let images = loadingState.value, !images.isEmpty {
                UIScreen.main.brightness = CGFloat(1.0)
            }
            state.groupedLoadingState = loadingState
            switch state.type {
            case .erxTask:
                // User story defines that scanned erxTasks should be automatically
                // redeemed when this screen was successfully shown.
                return redeemAndSaveErxTasks(erxTasks: state.erxTasks, profileId: state.profileId)
            case .erxChargeItem:
                return .none
            }
        case let .response(.singleMatrixCodeImageReceived(loadingState)):
            state.singleLoadingState = loadingState
            return .none
        case .response(.redeemedOnSavedReceived):
            return .none
        case let .destination(.presented(.sharePrescription(.delegate(.close(error))))):
            state.destination = nil
            if let shareError = error {
                return .run { send in
                    // Delay for closing share sheet
                    try await schedulers.main.sleep(for: 0.05)
                    await send(.showAlert(shareError))
                }
            }
            return .none
        case let .showAlert(error):
            state.destination = .alert(
                ErpAlertState(
                    for: error,
                    title: L10n.dmcAlertTitle
                ) {
                    ButtonState(role: .cancel) {
                        .init(L10n.alertBtnOk)
                    }
                }
            )
            return .none
        case .resetNavigation:
            state.destination = nil
            return .none
        case .destination, .delegate:
            return .none
        }
    }
}

extension MatrixCodeDomain {
    /// Will calculate the size for the matrix code based on current screen size
    func calcMatrixCodeSize(screenSize: CGSize) -> CGSize {
        let padding: CGFloat = 16
        let minScreenDimension = min(screenSize.width, screenSize.height)
        let pixelDimension = Int(minScreenDimension - 2 * padding)
        return CGSize(width: pixelDimension, height: pixelDimension)
    }

    func redeemAndSaveErxTasks(erxTasks: [ErxTask], profileId: UUID?)
        -> Effect<MatrixCodeDomain.Action> {
        let redeemedErxTasks = erxTasks
            .filter { $0.source == .scanner }
            .map { erxTask -> ErxTask in
                var copy = erxTask
                copy.redeemedOn = fhirDateFormatter.string(from: Date())
                return copy
            }

        return .run { [profileId] send in
            do {
                try await erxTaskRepository.saveTask(redeemedErxTasks, profileId)
                await send(.response(.redeemedOnSavedReceived(true)))
            } catch {
                await send(.response(.redeemedOnSavedReceived(false)))
            }
        }
    }
}

extension MatrixCodeDomain {
    enum Dummies {
        static let demoSessionContainer = DummyUserSessionContainer()
        static let erxTaskState = State(
            type: .erxTask,
            erxTasks: Prescription.Dummies.prescriptions.map(\.erxTask)
        )

        static let erxChargeItemState = State(
            type: .erxChargeItem,
            erxChargeItem: ErxChargeItem(identifier: "123", fhirData: Data("123".utf8), accessCode: "321")
        )

        static let store = Store(
            initialState: erxTaskState
        ) {
            MatrixCodeDomain()
        }

        static func storeFor(_ state: State) -> StoreOf<MatrixCodeDomain> {
            Store(
                initialState: state
            ) {
                MatrixCodeDomain()
            }
        }
    }
}

extension MatrixCodeDomain {
    enum DisplayMode: String, CaseIterable, Equatable {
        case grouped
        case single

        var text: String {
            switch self {
            case .grouped: L10n.dmcTxtDisplayModeGrouped.text
            case .single: L10n.dmcTxtDisplayModeSingle.text
            }
        }

        var accessibilityIdentifier: String {
            switch self {
            case .grouped: A11y.matrixCode.dmcBtnSegmentedControlGrouped
            case .single: A11y.matrixCode.dmcBtnSegmentedControlSingle
            }
        }
    }
}

extension MatrixCodeDomain.Destination.State: Equatable {}
extension MatrixCodeDomain.Destination.Action: Equatable {}
