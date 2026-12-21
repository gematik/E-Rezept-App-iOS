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

// swiftlint:disable file_length type_body_length

import ComposableArchitecture
import CoreLocation
import Dependencies
import eRpKit
import eRpResources
import ErxTaskRepository
import FeatureHelpers
import Foundation
import MapKit
import Pharmacy
import Settings

/// The domain of the message detail view.
@Reducer
public struct MessageThreadDomain {
    /// public initializer
    public init() {}

    /// Destinations presented on top of the message detail view.
    @Reducer
    public enum Destination {
        /// An alert, e.g. when a URL or the mail app cannot be opened.
        @ReducerCaseEphemeral
        // sourcery: AnalyticsScreen = alert
        case alert(ErpAlertState<Alert>)

        // sourcery: AnalyticsScreen = orders_detail_courierMap
        /// The courier's position, full screen.
        case courierMap(CourierMapDomain)

        /// The actions that can be triggered from an alert on the message detail view.
        public enum Alert: Equatable {
            /// The user chose to report the failure by mail.
            case openMail(message: String)
        }
    }

    /// The state of the message detail view.
    @ObservableState
    public struct State: Equatable {
        public init(message: CommunicationMessage) {
            communication = message
            // `timelineEntries` is sorted newest-first (used elsewhere for order list previews), but
            // the thread renders chat-style with the newest message at the bottom, so reverse it here.
            messages = message.timelineEntries.reversed().map {
                .init(
                    id: $0.id,
                    message: $0
                )
            }
            erxTasks = IdentifiedArray(
                uniqueElements: message.order?.erxTasks.sorted() ?? message.euOrder?.erxTasks.sorted() ?? []
            )
        }

        var inputText: String = ""
        public var communication: CommunicationMessage
        var erxTasks: IdentifiedArrayOf<ErxTask>

        /// `true` while a message is being sent, disabling the input bar to prevent double-sends.
        var isSending = false
        /// The URL presented in the in-app browser sheet, if any.
        var openUrlSheetUrl: URL?
        @Presents public var destination: Destination.State?
        @Shared(.selectedProfileId) var profileId

        var messages: [Message] = Order.Dummies.orderCommunications1.timelineEntries.reversed().map {
            .init(id: $0.id, message: $0)
        }

        /// Only pharmacy orders can be replied to: EU orders have no pharmacy/task context to send
        /// a message to.
        var showsMessageInput: Bool {
            communication.order != nil
        }

        /// The input bar is only enabled once a pharmacy and at least one task have been loaded, since
        /// both are required to actually send the message.
        var canSendMessage: Bool {
            guard let order = communication.order else { return false }
            return order.pharmacy != nil && !erxTasks.isEmpty
        }

        struct Message: Identifiable, Equatable {
            let id: String
            /// `nil` for messages composed locally (optimistically appended before the server has
            /// confirmed/echoed them back as a `TimelineEntry`).
            let message: TimelineEntry?
            private let outgoingContent: String?
            private let outgoingTimestamp: Date?

            init(id: String, message: TimelineEntry) {
                self.id = id
                self.message = message
                outgoingContent = nil
                outgoingTimestamp = nil
            }

            init(id: String, outgoingText: String, timestamp: Date) {
                self.id = id
                message = nil
                outgoingContent = outgoingText
                outgoingTimestamp = timestamp
            }

            var content: String {
                outgoingContent ?? message?.text3 ?? ""
            }

            var timestamp: Date? {
                if let outgoingTimestamp {
                    return outgoingTimestamp
                }
                @Dependency(\.fhirDateFormatter) var fhirDateFormatter

                return message.flatMap { fhirDateFormatter.date(from: $0.lastUpdated) }
            }
        }

        /// Replaces `communication`/`erxTasks` with a freshly re-synced snapshot, while keeping any
        /// locally composed messages that the server has not echoed back yet (`message == nil`), so
        /// a just-sent reply doesn't briefly disappear while its confirmation is still in flight.
        mutating func applyRefreshed(_ refreshedCommunication: CommunicationMessage) {
            let refreshedMessages = refreshedCommunication.timelineEntries.reversed().map {
                Message(id: $0.id, message: $0)
            }
            let refreshedIds = Set(refreshedMessages.map(\.id))
            let pendingOptimisticMessages = messages.filter { $0.message == nil && !refreshedIds.contains($0.id) }

            communication = refreshedCommunication
            erxTasks = IdentifiedArray(
                uniqueElements: refreshedCommunication.order?.erxTasks.sorted() ??
                    refreshedCommunication.euOrder?.erxTasks.sorted() ?? []
            )
            messages = refreshedMessages + pendingOptimisticMessages
        }
    }

    /// The actions that can be performed in the message detail view.
    public enum Action: BindableAction, Equatable {
        case task
        case sendButtonTapped
        /// The timeline became visible, so its entries are marked as read.
        case didDisplayTimelineEntries
        case showCourierMap(latitude: Double, longitude: Double)

        case openMapApp
        case openPhoneApp
        case openMailApp
        case openUrl(url: URL?)
        case openMail(message: String)
        case showOpenUrlSheet(url: URL?)
        case resetNavigation

        /// Pull-to-refresh was triggered; the hosting domain performs the remote sync since a
        /// single thread has no dedicated remote endpoint of its own.
        case refresh
        /// The hosting domain re-synced remote data and found this thread's up-to-date `CommunicationMessage`.
        case refreshed(CommunicationMessage)
        /// The hosting domain could not refresh because the user is not logged in.
        case showLoginRequiredAlert

        case binding(BindingAction<State>)
        case delegate(Delegate)
        case destination(PresentationAction<Destination.Action>)
        case response(Response)

        case timelineAction(Timeline)

        /// Responses from services and helpers.
        public enum Response: Equatable {
            case showAlert(ErpAlertState<Destination.Alert>)
            /// The optimistically appended message was sent successfully.
            case communicationSent
            /// Sending the message with the given (optimistically appended) id failed; it is removed
            /// again and an error alert is shown.
            case communicationSendFailed(messageId: String)
        }

        public enum Timeline: Equatable {
            case loadAndShowPharmacy
            case openPrescription(taskId: String)

            case openMail(message: String)
            case showPickupCode(dmcCode: String?, hrCode: String?)
            case openUrl(url: URL)

            case showEuAccessCode
            case showRevokeSheet

            case showChargeItem(chargeItem: ErxChargeItem)

            case openPhoneAppWith(url: URL)
        }

        /// Requests to the hosting domain for screens this module cannot present itself.
        public enum Delegate: Equatable {
            case chargeItemSelected(ErxChargeItem)
            case taskSelected(ErxTask)
            case pharmacySelected(PharmacyLocation)
            /// Show the pickup code screen (`PickupCodeDomain` lives in eRpApp).
            case pickupCodeSelected(pharmacyName: String?, hrCode: String?, dmcCode: String?)
            /// Show the EU access code screen (`CodeDomain` lives in FeatureEURedeem).
            case euAccessCodeSelected(euAccessCode: EuAccessCode, countryCode: String)
            /// Ask for confirmation before revoking the EU access code.
            case euRevokeRequested
            /// Pull-to-refresh was triggered. Handled by the hosting domain, which either re-syncs
            /// from remote or shows a login-required alert when the user is not logged in.
            case refreshRequested
        }
    }

    var deviceInfo = DeviceInformations()

    @Dependency(\.erxTaskRepository) var erxTaskRepository: ErxTaskRepository
    @Dependency(\.communicationsRepository) var communicationsRepository: CommunicationsRepository
    @Dependency(\.openURLHandler) var openUrlHandler
    @Dependency(\.pharmacyRepository) var pharmacyRepository
    @Dependency(\.dateProvider) var date: () -> Date
    @Dependency(\.currentAppVersion) var version: AppVersion
    @Dependency(\.uuid) var uuid

    /// The reducer that handles the actions and updates the state of the message detail view.
    public var body: some Reducer<State, Action> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .task:
                return .send(.didDisplayTimelineEntries)
            case let .showCourierMap(latitude, longitude):
                state.destination = .courierMap(
                    .init(courierLatitude: latitude, courierLongitude: longitude)
                )
                return .none
            case .destination(.presented(.courierMap(.delegate(.close)))):
                state.destination = nil
                return .none
            case let .timelineAction(timelineAction):
                switch timelineAction {
                case .loadAndShowPharmacy:
                    guard let pharmacy = state.communication.order?.pharmacy else { return .none }
                    return .run { [pharmacy = pharmacy] send in
                        do {
                            _ = try await pharmacyRepository.updateFromRemote(pharmacy.telematikID)
                            await send(.delegate(.pharmacySelected(pharmacy)))
                        } catch {}
                    }
                case let .openMail(message):
                    return .send(.openMail(message: message))
                case let .showPickupCode(dmcCode, hrCode):
                    return .send(.delegate(.pickupCodeSelected(
                        pharmacyName: state.communication.order?.pharmacy?.name,
                        hrCode: hrCode,
                        dmcCode: dmcCode
                    )))
                case let .openUrl(url):
                    return .send(.openUrl(url: url))
                case let .openPhoneAppWith(url: url):
                    return .run { _ in
                        _ = await openUrlHandler.open(url)
                    }
                case .showEuAccessCode:
                    guard let euAccessCode = state.communication.euOrder?.euAccessCode,
                          let countryCode = euAccessCode.countryCode else {
                        return .none
                    }
                    return .send(.delegate(.euAccessCodeSelected(
                        euAccessCode: euAccessCode,
                        countryCode: countryCode
                    )))
                case .showRevokeSheet:
                    return .send(.delegate(.euRevokeRequested))
                case let .showChargeItem(chargeItem):
                    return .send(.delegate(.chargeItemSelected(chargeItem)))
                case let .openPrescription(taskId):
                    guard let task = state.erxTasks.first(where: { $0.identifier == taskId }) else { return .none }
                    return .send(.delegate(.taskSelected(task)))
                }
            case .sendButtonTapped:
                let text = state.inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, state.canSendMessage, let order = state.communication.order else {
                    return .none
                }
                let messageId = uuid().uuidString
                state.messages.append(.init(id: messageId, outgoingText: text, timestamp: date()))
                state.inputText = ""
                state.isSending = true
                return .run { send in
                    do {
                        try await communicationsRepository.sendCommunication(order, text)
                        await send(.response(.communicationSent))
                    } catch {
                        await send(.response(.communicationSendFailed(messageId: messageId)))
                    }
                }
            case .didDisplayTimelineEntries:
                switch state.communication {
                case let .euOrder(euOrder):
                    return .run { [euComms = euOrder.communications.elements] _ in
                        try await setReadState(for: euComms)
                    }
                case let .order(order):
                    return .run { [comms = order.communications.elements, chargeItems = order.chargeItems.elements] _ in
                        try await setReadState(for: comms)
                        try await setReadState(for: chargeItems)
                    }
                case .internalCommunication:
                    // Internal messages have their own thread screen; nothing to mark read here.
                    return .none
                }
            case let .openUrl(url):
                return .run { send in
                    guard let url else { return }

                    if await !openUrlHandler.open(url) {
                        await send(.response(.showAlert(Self.openUrlAlertState(for: url))))
                    }
                }
            case let .openMail(message),
                 let .destination(.presented(.alert(.openMail(message)))):
                state.destination = nil
                return .run { [deviceInfo = deviceInfo] send in
                    guard let url = Self.createEmailUrl(
                        to: L10n.ordDetailTxtEmailSupport.text,
                        subject: L10n.ordDetailTxtMailSubject.text,
                        body: Self.eMailBody(
                            with: message,
                            date: date(),
                            deviceInfo: deviceInfo,
                            version: version.productVersion.description
                        )
                    ) else {
                        await send(.response(.showAlert(Self.openMailAlertState)))
                        return
                    }
                    if await !openUrlHandler.open(url) {
                        await send(.response(.showAlert(Self.openMailAlertState)))
                    }
                }
            case let .showOpenUrlSheet(url):
                state.openUrlSheetUrl = url
                return .none
            case .openMapApp:
                guard let pharmacy = state.communication.order?.pharmacy,
                      let longitude = pharmacy.position?.longitude?.doubleValue,
                      let latitude = pharmacy.position?.latitude?.doubleValue else {
                    return .none
                }
                let coordinate = CLLocationCoordinate2DMake(latitude, longitude)

                let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
                mapItem.name = pharmacy.name
                mapItem.openInMaps(
                    launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving]
                )
                return .none
            case .openPhoneApp:
                guard let phone = state.communication.order?.pharmacy?.telecom?.phone,
                      let url = URL(phoneNumber: phone) else {
                    return .none
                }
                return .run { _ in
                    _ = await openUrlHandler.open(url)
                }
            case .openMailApp:
                guard let email = state.communication.order?.pharmacy?.telecom?.email,
                      let url = Self.createEmailUrl(to: email) else {
                    return .none
                }
                return .run { _ in
                    _ = await openUrlHandler.open(url)
                }
            case let .response(.showAlert(alertState)):
                state.destination = .alert(alertState)
                return .none
            case .response(.communicationSent):
                // The optimistic message stays; only clear the in-flight indicator. The server will
                // hand the confirmed communication back on the next refresh.
                state.isSending = false
                return .none
            case let .response(.communicationSendFailed(messageId)):
                state.isSending = false
                state.messages.removeAll { $0.id == messageId }
                state.destination = .alert(Self.sendMessageFailedAlertState)
                return .none
            case .resetNavigation:
                state.destination = nil
                return .none
            case .refresh:
                return .send(.delegate(.refreshRequested))
            case let .refreshed(message):
                state.applyRefreshed(message)
                return .none
            case .showLoginRequiredAlert:
                state.destination = .alert(Self.loginRequiredAlertState)
                return .none
            case .binding, .delegate, .destination:
                return .none
            }
        }
        .ifLet(\.$destination, action: \.destination)
    }
}

extension MessageThreadDomain {
    func setReadState(for communications: [ErxTask.Communication]) async throws {
        let readCommunications = communications.filter { !$0.isRead }
            .map { comm -> ErxTask.Communication in
                var readComm = comm
                readComm.isRead = true
                return readComm
            }
        guard !readCommunications.isEmpty else { return }
        try await erxTaskRepository.saveLocalCommunications(readCommunications, nil)
    }

    func setReadState(for chargeItems: [ErxChargeItem]) async throws {
        let readChargeItems = chargeItems.filter { !$0.isRead }
            .map { chargeItem -> ErxChargeItem in
                var readChargeItem = chargeItem
                readChargeItem.isRead = true
                return readChargeItem
            }
        guard !readChargeItems.isEmpty else { return }
        try await erxTaskRepository.saveChargeItems(readChargeItems.map(\.sparseChargeItem), nil)
    }

    func setReadState(for euCommunications: [EuCommunication]) async throws {
        let readEuCommunications = euCommunications.filter { !$0.isRead }
            .map { euCommunication -> EuCommunication in
                var readEuCommunication = euCommunication
                readEuCommunication.isRead = true
                return readEuCommunication
            }
        guard !readEuCommunications.isEmpty else { return }
        try await erxTaskRepository.saveEuCommunication(readEuCommunications, nil)
    }
}

extension MessageThreadDomain {
    /// Device information
    public struct DeviceInformations {
        let model: String
        let systemName: String
        let version: String

        /// initializer
        public init(
            model: String = UIDevice.current.model,
            systemName: String = UIDevice.current.systemName,
            version: String = UIDevice.current.systemVersion
        ) {
            self.model = model
            self.systemName = systemName
            self.version = version
        }

        var description: String {
            """
            Model: \(model),
            OS:\(systemName) \(version)
            """
        }
    }

    private static func eMailBody(
        with message: String,
        date: Date,
        deviceInfo: DeviceInformations,
        version: String
    ) -> String {
        """
        \(L10n.ordDetailTxtMailBody1.text)

        \(L10n.ordDetailTxtMailBody2.text)

        \(message)

        \(L10n.ordDetailTxtMailError.text)
        \(version)
        \(date.fhirFormattedString(with: .yearMonthDayTime))
        \(deviceInfo.description)
        """
    }

    private static func createEmailUrl(to email: String, subject: String? = nil, body: String? = nil) -> URL? {
        var urlString = URLComponents(string: "mailto:\(email)")
        var queryItems = [URLQueryItem]()

        if let subject {
            queryItems.append(URLQueryItem(name: "subject", value: subject))
        }

        if let body {
            queryItems.append(URLQueryItem(name: "body", value: body))
        }

        urlString?.queryItems = queryItems

        return urlString?.url
    }

    static var sendMessageFailedAlertState: ErpAlertState<Destination.Alert> = .init(
        title: L10n.ordDetailTxtSendMessageErrorTitle,
        actions: {
            ButtonState(role: .cancel) {
                .init(L10n.alertBtnClose)
            }
        },
        message: L10n.ordDetailTxtSendMessageError
    )

    static var openMailAlertState: ErpAlertState<Destination.Alert> = .init(
        title: L10n.ordDetailTxtOpenMailErrorTitle,
        actions: {
            ButtonState(role: .cancel) {
                .init(L10n.alertBtnClose)
            }
        },
        message: L10n.ordDetailTxtOpenMailError
    )

    static var loginRequiredAlertState: ErpAlertState<Destination.Alert> = .init(
        title: L10n.ordDetailTxtRefreshLoginRequiredTitle,
        actions: {
            ButtonState(role: .cancel) {
                .init(L10n.alertBtnClose)
            }
        },
        message: L10n.ordDetailTxtRefreshLoginRequiredMessage
    )

    static func openUrlAlertState(for url: URL) -> ErpAlertState<Destination.Alert> {
        .init(
            title: L10n.ordDetailTxtErrorTitle,
            actions: {
                ButtonState(role: .cancel) {
                    .init(L10n.alertBtnClose)
                }
                ButtonState(action: .openMail(message: url.absoluteString)) {
                    .init(L10n.ordDetailBtnError)
                }
            },
            message: L10n.ordDetailTxtError
        )
    }
}

extension MessageThreadDomain.Destination.State: Equatable {}
extension MessageThreadDomain.Destination.Action: Equatable {}

extension MessageThreadDomain {
    enum Dummies {
        static var store: StoreOf<MessageThreadDomain> {
            Store(initialState: State(message: CommunicationMessage.order(Order.Dummies.orderCommunications1))) {
                MessageThreadDomain()
            }
        }

        // MARK: - Timeline entries

        static let prescribedTasks: [ErxTask] = [
            task(identifier: "213", medication: "Ibuprofen"),
            task(identifier: "123", medication: "Acnac 60mg Creme"),
        ]

        static let pharmacy = PharmacyLocation(
            id: "abcdef",
            telematikID: "abc",
            created: Date(),
            name: "Albrecht Apotheke",
            types: []
        )

        static let prescriptionChipTexts = [
            "Medikament 1",
            "Medikament 2",
            "Medikament 3",
            "Paracetamol 50 mi teinem wirklichanzangen NamenderübermehrereZeilengeht",
        ]

        static let dispenseRequestDelivery = TimelineEntry.dispReq(
            uniqueCommunication(
                identifier: "xyz",
                profile: .dispReq,
                tasks: prescribedTasks,
                payloadJSON: payload(supplyOptionsType: "delivery", infoText: onTheWayText, url: forestURL)
            ),
            .init(
                type: .delivery,
                timestamp: Date(),
                bodyText: AttributedString(onTheWayText),
                prescriptionChips: [
                    .init(name: "Ibuprofen", id: "213"),
                    .init(name: "Acnac 60mg Creme", id: "123"),
                ]
            )
        )

        static let dispenseRequestShipment = TimelineEntry.dispReq(
            uniqueCommunication(
                identifier: "xyz",
                profile: .dispReq,
                tasks: prescribedTasks,
                payloadJSON: payload(supplyOptionsType: "shipment", infoText: onTheWayText, url: forestURL)
            ),
            .init(
                type: .shipment,
                timestamp: Date(),
                bodyText: AttributedString(onTheWayText),
                prescriptionChips: [
                    .init(name: "Ibuprofen", id: "213"),
                    .init(name: "Acnac 60mg Creme", id: "123"),
                ]
            )
        )

//        static let replyOnPremiseWithPickupCode = TimelineEntry.reply(
//            uniqueCommunication(
//                identifier: "xyz",
//                profile: .dispReq,
//                taskIds: ["123456", "abcdef", "1a2b3c"],
//                payloadJSON: """
//                {"version": "1","supplyOptionsType": "onPremise",\
//                "info_text": "Bitte kommen Sie morgen zwischen 12 und 13 Uhr.",\
//                "pickUpCodeHR":"T01__R01","pickUpCodeDMC":"Test_01___Rezept_01___abcdefg12345"}
//                """
//            ),
//            chipTexts: ["Ibuprofen 600", "Acnatac 60mg Creme"]
//        )
//
//        static let replyDeliveryWithURL = TimelineEntry.reply(
//            uniqueCommunication(
//                identifier: "4",
//                profile: .reply,
//                taskIds: ["taskID"],
//                payloadJSON: payload(supplyOptionsType: "delivery", infoText: onTheWayText, url: forestURL)
//            ),
//            chipTexts: []
//        )
//
//        static let replyOnPremiseWithCodes = TimelineEntry.reply(
//            uniqueCommunication(
//                identifier: "3",
//                profile: .reply,
//                taskIds: ["taskID"],
//                payloadJSON: """
//                {"version":"1","supplyOptionsType":"onPremise",\
//                "info_text":"01 Info/Para + HRcode/Para + DMC/Para + URL/Para",\
//                "pickUpCodeHR":"T01__R01","pickUpCodeDMC":"Test_01___Rezept_01___abcdefg12345"}
//                """
//            ),
//            chipTexts: []
//        )
//
//        static let replyShipmentWithCodesAndURL = TimelineEntry.reply(
//            uniqueCommunication(
//                identifier: "2",
//                profile: .reply,
//                taskIds: ["taskID"],
//                payloadJSON: """
//                {"version":"1","supplyOptionsType":"shipment",\
//                "info_text":"10 Info/Para + HRcode/Para + DMC/Para + URL/Para",\
//                "pickUpCodeHR":"T10__R03","pickUpCodeDMC":"Test_10___Rezept_03___abcdefg12345",\
//                "url":"\(forestURL)"}
//                """
//            ),
//            chipTexts: []
//        )
//
//        static let replyWithUnparsablePayload = TimelineEntry.reply(
//            uniqueCommunication(
//                identifier: "2",
//                profile: .reply,
//                taskIds: ["taskID"],
//                payloadJSON: "not a json"
//            ),
//            chipTexts: []
//        )

        static let dispenseRequestWithoutPayload = TimelineEntry.dispReq(
            uniqueCommunication(
                identifier: "1",
                profile: .dispReq,
                taskIds: ["taskID"],
                timestamp: "2021-05-29T09:59:37.098245933+00:00",
                payloadJSON: ""
            ),
            .init(
                type: .delivery,
                timestamp: Date(),
                bodyText: AttributedString(""),
                prescriptionChips: [
                ]
            )
        )

        static let chargeItemWithMedicationRequest = TimelineEntry.chargeItem(
            ErxChargeItem(
                identifier: "charge_item_1",
                fhirData: Data(),
                taskId: "taskId",
                enteredDate: "2021-05-29T11:59:37.098245933+00:00",
                medicationRequest: ErxMedicationRequest(
                    authoredOn: "2021-05-29T10:59:37.098245933+00:00",
                    quantity: nil
                ),
                isRead: true
            ), .init(
                timestamp: Date(),
                bodyText: AttributedString("Invoice text"),
                state: .available(label: "Available"),
                chips: []
            )
        )

        static let chargeItemMinimal = TimelineEntry.chargeItem(
            ErxChargeItem(
                identifier: "charge_item_id", fhirData: Data()
            ),
            .init(
                timestamp: Date(),
                bodyText: AttributedString("Invoice text"),
                state: .available(label: "Available"),
                chips: []
            )
        )

        static let replyV3Text = TimelineEntry.reply2(
            .text(
                uniqueCommunication(
                    identifier: "a1",
                    profile: .reply,
                    taskIds: ["taskID"],
                    payloadJSON: """
                            {
                              "version": 3,
                              "text": "Vielen Dank für Ihre Bestellung!",
                              "transactionID": "ABCD-EFGH-IJKL-MNOP",
                              "communicationType": "text"
                            }
                    """
                ),
                .init(
                    timestamp: Date(),
                    title: "My pharmacy",
                    text: AttributedString("Vielen Dank für Ihre Bestellung!")
                )
            )
        )

        static let replyV3Link = TimelineEntry.reply2(
            .link(
                uniqueCommunication(
                    identifier: "a2",
                    profile: .reply,
                    taskIds: ["taskID"],
                    payloadJSON: """
                    {
                      "version": 3,
                      "transactionID": "ABCD-EFGH-IJKL-MNOP",
                      "communicationType": "link",
                      "url": "https://example.com",
                      "text": "Hier finden sie Ihren Warenkorb."
                    }
                    """
                ), .init(
                    timestamp: Date(),
                    titleText: L10n.ordDetailSheetTitleShipment.text,
                    bodyText: AttributedString(L10n.ordDetailMsgsTxtUrl.text),
                    noteTitle: L10n.ordDetailShipmentLinkText.text,
                    note: "Hier finden sie Ihren Warenkorb.",
                    url: URL(string: "https://example.com")!,
                    chips: []
                )
            )
        )

        static let replyV3DeliveryStatus = TimelineEntry.reply2(
            .deliveryStatus(
                uniqueCommunication(
                    identifier: "a3",
                    profile: .reply,
                    taskIds: ["taskID"],
                    payloadJSON: """
                    {
                      "version": 3,
                      "text": "Ist losgeschickt!",
                      "transactionID": "ABCD-EFGH-IJKL-MNOP",
                      "communicationType": "deliveryStatus",
                      "deliveryStatus": "inTransport",
                      "inTransportPosition": {
                        "long": 13.387595793605172,
                        "lat": 52.522529939635795
                      },
                      "inTransportETA": {
                        "from": 1735736400,
                        "to": 1735741800
                      }
                    }
                    """
                ),
                .init(
                    deliveryIcon: .shipment,
                    timestamp: Date(),
                    titleText: "Ist losgeschickt!",
                    caption: nil,
                    note: nil,
                    eta: .init(
                        start: Date().addingTimeInterval(3600),
                        end: Date().addingTimeInterval(7200)
                    ),
                    position: .init(
                        latitude: 52.522529939635795,
                        longitude: 13.387595793605172
                    ),
                    trackingURL: nil,
                    contact: nil,
                    chips: []
                )
            )
        )

        static let replyV3PaymentInfo = TimelineEntry.reply2(
            .paymentInfo(
                uniqueCommunication(
                    identifier: "a4",
                    profile: .reply,
                    taskIds: ["taskID"],
                    payloadJSON: """
                    {
                      "version": 3,
                      "text": "Some Text to state your request",
                      "transactionID": "ABCD-EFGH-IJKL-MNOP",
                      "communicationType": "paymentInfo",
                      "totalAmount": 12530,
                      "paymentMethods": [
                        {
                          "method": "cash"
                        },
                        {
                          "method": "bankaccount",
                          "url": "https://my.payment.provider.de/pay/<payment_transaction_id>"
                        },
                        {
                          "method": "paypal",
                          "url": "https://paypal.me/<some_account>"
                        }
                      ]
                    }
                    """
                ),
                .init(
                    timestamp: Date(),
                    text: "Some Text to state your request",
                    totalAmount: 12530,
                    paymentMethods: [
                        .init(method: .cash, url: nil),
                        .init(method: .bankaccount, url: "https://my.payment.provider.de/pay/<payment_transaction_id>"),
                        .init(method: .paypal, url: "https://paypal.me/<some_account>"),
                    ],
                    chips: []
                )
            )
        )
        static let replyV3PickupDMC = TimelineEntry.reply2(
            .pickupCodeDMC(
                uniqueCommunication(
                    identifier: "a5",
                    profile: .reply,
                    taskIds: ["taskID"],
                    payloadJSON: """
                    {
                      "version": 3,
                      "text": "Some Text to state your request",
                      "transactionID": "ABCD-EFGH-IJKL-MNOP",
                      "communicationType": "pickupCodeDMC",
                      "pickupCodeDMC": "MACHINE_READABLE_CONTENT_OR_STRUCTURED_DATA"
                    }
                    """
                ),
                .init(
                    timestamp: Date(),
                    titleText: L10n.ordDetailSheetTitleOnPremise.text,
                    bodyText: nil,
                    dmcCode: "MACHINE_READABLE_CONTENT_OR_STRUCTURED_DATA",
                    hrCode: nil,
                    chips: []
                )
            )
        )

        static let replyV3PickupHR = TimelineEntry.reply2(
            .pickupCodeHR(
                uniqueCommunication(
                    identifier: "a6",
                    profile: .reply,
                    taskIds: ["taskID"],
                    payloadJSON: """
                    {
                      "version": 3,
                      "text": "Some Text to state your request",
                      "transactionID": "ABCD-EFGH-IJKL-MNOP",
                      "communicationType": "pickupCodeHR",
                      "pickupCodeHR": "0815"
                    }
                    """
                ),
                .init(
                    timestamp: Date(),
                    titleText: L10n.ordDetailSheetTitleOnPremise.text,
                    bodyText: nil,
                    dmcCode: nil,
                    hrCode: "0815",
                    chips: []
                )
            )
        )

        static let replyV3ReservationStatus = TimelineEntry.reply2(
            .reservationStatus(
                uniqueCommunication(
                    identifier: "a7",
                    profile: .reply,
                    taskIds: ["taskID"],
                    payloadJSON: """
                    {
                      "version": 3,
                      "transactionID": "ABCD-EFGH-IJKL-MNOP",
                      "communicationType": "reservationStatus",
                      "readyForCollection": "immediately"
                    }
                    """
                ),
                .init(
                    timestamp: Date(),
                    reservationStatus: .immediately,
                    text: nil,
                    chips: []
                )
            )
        )
        static let allTimelineEntriesV3: [TimelineEntry] = [
            replyV3ReservationStatus,
            replyV3PickupHR,
            replyV3PickupDMC,
            replyV3PaymentInfo,
            replyV3DeliveryStatus,
            replyV3Text,
            replyV3Link,
        ]

        static let allTimelineEntries: [TimelineEntry] = [
            //            dispenseRequestDelivery,
//            dispenseRequestShipment,
//            replyOnPremiseWithPickupCode,
//            chargeItemWithMedicationRequest,
//            internalCommunicationChangeLog,
//            replyDeliveryWithURL,
//            replyOnPremiseWithCodes,
//            replyShipmentWithCodesAndURL,
//            replyWithUnparsablePayload,
//            dispenseRequestWithoutPayload,
//            chargeItemMinimal,
        ]

        // MARK: - Builders

        private static let forestURL = "https://www.tree.fm/forest/33"

        private static let onTheWayText = """
        Your prescription is on the way. Make sure you are at home. \
        We will not come back and bring you more drugs! Just kidding ;)
        """

        private static func payload(supplyOptionsType: String, infoText: String, url: String) -> String {
            """
            {"version": "1","supplyOptionsType": "\(supplyOptionsType)",\
            "info_text": "\(infoText)","url":"\(url)"}
            """
        }

        private static func task(identifier: String, medication: String) -> ErxTask {
            ErxTask(
                identifier: identifier,
                status: .inProgress,
                flowType: .pharmacyOnly,
                source: .server,
                medication: ErxMedication(name: medication, profile: .pzn),
                medicationRequest: ErxMedicationRequest(quantity: nil),
                isEURedeemable: false,
                isSetEURedeemableByPatient: false
            )
        }

        private static func uniqueCommunication(
            identifier: String,
            profile: ErxTask.Communication.Profile,
            tasks: [ErxTask],
            timestamp: String = "2021-05-29T10:59:37.098245933+00:00",
            payloadJSON: String
        ) -> ErxTask.Communication.Unique {
            ErxTask.Communication.Unique(
                identifier: identifier,
                profile: profile,
                tasks: tasks,
                insuranceId: "1234",
                telematikId: "telematikID",
                orderId: nil,
                timestamp: timestamp,
                payloadJSON: payloadJSON,
                isRead: false
            )
        }

        private static func uniqueCommunication(
            identifier: String,
            profile: ErxTask.Communication.Profile,
            taskIds: [String],
            timestamp: String = "2021-05-29T10:59:37.098245933+00:00",
            payloadJSON: String
        ) -> ErxTask.Communication.Unique {
            ErxTask.Communication.Unique(
                identifier: identifier,
                profile: profile,
                taskIds: taskIds,
                insuranceId: "userID",
                telematikId: "telematikID",
                orderId: nil,
                timestamp: timestamp,
                payloadJSON: payloadJSON,
                isRead: false
            )
        }
    }
}

// swiftlint:enable file_length type_body_length
