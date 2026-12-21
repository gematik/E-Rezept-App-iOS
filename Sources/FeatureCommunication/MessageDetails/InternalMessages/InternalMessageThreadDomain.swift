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
import eRpStyleKit
import FeatureHelpers
import Foundation
import SwiftUI

/// The domain of the internal message thread screen, which shows the app-generated messages
/// (the welcome note and the version change-log) and marks them as read once displayed.
///
/// Unlike `MessageThreadDomain` this has no input bar, no courier map, and no pharmacy/task
/// context: internal messages are read-only.
@Reducer
public struct InternalMessageThreadDomain {
    /// Initialize the internal message thread domain.
    public init() {}

    @ObservableState
    public struct State: Equatable {
        public init(communication: InternalCommunication) {
            self.communication = communication
        }

        let communication: InternalCommunication
        @Presents public var destination: Destination.State?
    }

    public enum Action: Equatable {
        /// The timeline became visible, so its entries are marked as read.
        case task
        /// A URL inside a message was tapped.
        case openUrl(url: URL)

        case delegate(Delegate)
        case destination(PresentationAction<Destination.Action>)
        case response(Response)

        public enum Response: Equatable {
            case showAlert(ErpAlertState<Destination.Alert>)
        }

        /// Requests to the hosting domain for writes this module cannot perform itself.
        public enum Delegate: Equatable {
            /// Mark internal messages as read (`userDataStore` is only registered in eRpApp).
            case messagesRead(ids: [String])
        }
    }

    /// Destinations presented on top of the internal message thread view.
    @Reducer
    public enum Destination {
        /// An alert, e.g. when a URL cannot be opened.
        @ReducerCaseEphemeral
        // sourcery: AnalyticsScreen = alert
        case alert(ErpAlertState<Alert>)

        public enum Alert: Equatable {}
    }

    @Dependency(\.openURLHandler) var openUrlHandler

    /// The reducer of the internal message thread domain.
    public var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .task:
                let unreadIds = state.communication.messages
                    .filter { !$0.isRead }
                    .map(\.id)
                guard !unreadIds.isEmpty else { return .none }
                return .send(.delegate(.messagesRead(ids: unreadIds)))
            case let .openUrl(url):
                return .run { send in
                    if await !openUrlHandler.open(url) {
                        await send(.response(.showAlert(Self.openUrlFailedAlertState)))
                    }
                }
            case let .response(.showAlert(alertState)):
                state.destination = .alert(alertState)
                return .none
            case .destination(.presented(.alert)):
                state.destination = nil
                return .none
            case .delegate, .destination:
                return .none
            }
        }
        .ifLet(\.$destination, action: \.destination)
    }
}

extension InternalMessageThreadDomain {
    static let openUrlFailedAlertState: ErpAlertState<Destination.Alert> = .init(
        title: L10n.ordDetailTxtErrorTitle,
        actions: {
            ButtonState(role: .cancel) {
                .init(L10n.alertBtnClose)
            }
        },
        message: L10n.ordDetailTxtError
    )
}

extension InternalMessageThreadDomain.Destination.State: Equatable {}
extension InternalMessageThreadDomain.Destination.Action: Equatable {}
