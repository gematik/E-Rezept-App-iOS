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

// swiftlint:disable file_length

import ComposableArchitecture
import Dependencies
import eRpResources
import eRpStyleKit
import FeatureHelpers
import SwiftUI

public struct MessageThreadListView: View {
    @Bindable var store: StoreOf<MessageThreadListDomain>
    @Dependency(\.uiDateFormatter) var uiDateFormatter

    public init(store: StoreOf<MessageThreadListDomain>) {
        self.store = store
    }

    public var body: some View {
        ScrollView(.vertical) {
            if store.showsList {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let profileName = store.profileName {
                        Text(L10n.msgTxtProfileSubtitle(profileName))
                            .font(.subheadline)
                            .foregroundColor(Colors.systemLabelSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                            .padding(.bottom, 8)
                    }

                    SearchBar(
                        searchText: $store.searchText.sending(\.setSearchText),
                        prompt: L10n.msgTxtSearchPrompt.text
                    ) {}
                        .padding(.horizontal)
                        .padding(.bottom, 8)

                    if store.isSelecting {
                        SelectAllHeader(
                            allSelected: store.allSelected,
                            totalCount: store.communicationMessage.count
                        ) {
                            store.send(.toggleSelectAll)
                        }
                    } else {
                        HStack {
                            Toggle(isOn: Binding(
                                get: { store.hideCompleted },
                                set: { _ in store.send(.toggleHideCompleted) }
                            )) {}
                                .labelsHidden()
                                .fixedSize()
                                .toggleStyle(.switch)
                                .tint(Colors.primary500)

                            Text(L10n.msgBtnHideCompleted)
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }

                    if store.filteredMessages.isEmpty, !store.isLoading {
                        if store.isSearching {
                            Text(L10n.msgTxtSearchNoResults)
                                .font(.subheadline)
                                .foregroundColor(Colors.systemLabelSecondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding()
                        } else {
                            NoMessagesView(
                                image: store.profile?.image.viewModelPicture,
                                userImageData: store.profile?.userImageData,
                                color: store.profile?.color.viewModelColor,
                                connection: store.connectionStatus
                            ) {
                                store.send(.refresh)
                            }
                            .padding(.top, 32)
                        }
                    }

                    ForEach(store.filteredMessages) { message in
                        Button {
                            if store.isSelecting {
                                store.send(.toggleSelection(message.id))
                            } else {
                                store.send(.didSelect(message.id))
                            }
                        } label: {
                            MessageCellView(
                                message: message,
                                uiDateFormatter: uiDateFormatter,
                                isInSelectionMode: store.isSelecting,
                                isSelected: store.selectedMessageIds.contains(message.id)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .redacted(reason: store.isLoading ? .placeholder : .init())
                .accessibilityElement(children: .contain)
                .accessibility(identifier: A11y.orders.list.ordTxtList)
            } else {
                VStack {
                    Spacer()

                    NoMessagesView(
                        image: store.profile?.image.viewModelPicture,
                        userImageData: store.profile?.userImageData,
                        color: store.profile?.color.viewModelColor,
                        connection: store.connectionStatus
                    ) {
                        store.send(.refresh)
                    }

                    Spacer()
                }
                .frame(maxHeight: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if store.isSelecting {
                SelectionToolbar(hasPendingChanges: store.hasPendingChanges) {
                    store.send(.markSelectedCompleted)
                }
            }
        }
        .navigationBarTitle(L10n.msgTxtTitle, displayMode: .automatic)
        .accessibility(identifier: A11y.orders.list.msgTxtTitle)
        .alert($store.scope(
            state: \.destination?.alert?.alert,
            action: \.destination.alert
        ))
        .refreshable {
            await store.send(.refresh).finish()
        }
        .task {
            await store.send(.task).finish()
        }
        .toolbar {
            if store.showsList {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.send(.toggleSelectMode)
                    } label: {
                        if store.isSelecting {
                            Text(L10n.msgBtnCancelSelection)
                        } else {
                            HStack {
                                Text(L10n.msgBtnSelect)
                                    .padding(.leading, 4)
                                Image(systemName: SFSymbolName.handTap)
                            }
                        }
                    }
                }
            }
        }
    }
}

extension MessageThreadListView {
    struct MessageCellView: View {
        let message: CommunicationMessage
        let uiDateFormatter: UIDateFormatter
        var isInSelectionMode = false
        var isSelected = false

        private var selectionColor: Color {
            isSelected ? Colors.primary600 : Colors.systemLabelSecondary
        }

        var body: some View {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 8) {
                    if isInSelectionMode {
                        Image(systemName: isSelected ? SFSymbolName.checkmarkCircleFill : SFSymbolName.circle)
                            .font(.title3)
                            .foregroundColor(selectionColor)
                            .accessibility(hidden: true)
                    }

                    HStack(alignment: .top, spacing: 8) {
                        MessageThumbnailView(message: message)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(message.title)
                                .font(.body.weight(.semibold))
                                .foregroundColor(Colors.systemLabel)
                                .lineLimit(1)

                            Text(message.latestMessage)
                                .font(.subheadline)
                                .foregroundColor(Colors.systemLabel)
                                .lineLimit(1)

                            MessageChipView(message: message)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 8) {
                            Text(uiDateFormatter.relativeDate(message.lastUpdated) ?? "")
                                .font(.caption2)
                                .foregroundColor(Colors.systemLabelSecondary)

                            HStack(spacing: 0) {
                                if message.hasUnreadMessages {
                                    MessageStatusView(
                                        title: L10n.ordListStatusNew.text,
                                        foregroundColor: Colors.primary900,
                                        backgroundColor: Colors.primary100
                                    )
                                }

                                if !isInSelectionMode {
                                    Image(systemName: SFSymbolName.chevronForward)
                                        .font(.body.weight(.semibold))
                                        .foregroundColor(Colors.systemLabelSecondary)
                                        .frame(width: 22, height: 22)
                                }
                            }
                        }
                    }
                }
                .padding(16)

                Divider()
                    .padding(.leading, 56)
            }
            .contentShape(Rectangle())
        }
    }

    struct MessageThumbnailView: View {
        let message: CommunicationMessage

        var body: some View {
            switch message {
            case .order, .euOrder:
                ZStack {
                    Circle()
                        .fill(Colors.secondary100)
                        .frame(width: 32, height: 32)
                    Image(asset: Asset.Communication.ThreadList.pharmacyCross)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Colors.secondary600)
                }
            case .internalCommunication:
                ZStack {
                    Circle()
                        .fill(Colors.primary100)
                        .frame(width: 32, height: 32)
                    Image(asset: Asset.Communication.ThreadList.eRpPills)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Colors.primary600)
                }
            }
        }
    }

    struct MessageChipView: View {
        let message: CommunicationMessage

        var body: some View {
            switch message {
            case .internalCommunication:
                Text(chipText)
                    .font(.caption)
                    .foregroundColor(Colors.systemLabelSecondary)
            case let .order(order):
                OrderStatusChip(status: order.chipStatus, text: order.chipText)
            case let .euOrder(euOrder):
                OrderStatusChip(status: euOrder.chipStatus, text: euOrder.chipText)
            }
        }

        private var chipText: String {
            switch message {
            case let .internalCommunication(comm):
                return comm.messages.first.map { message in
                    if message.version == "0.0.0" {
                        return L10n.internMsgWelcomeChip.text
                    }
                    return L10n.internMsgChangeLogChip(message.version).text
                } ?? ""
            case .order, .euOrder:
                let entries = message.timelineEntries
                guard let firstEntry = entries.first else { return "" }
                var parts: [String] = []
                parts.append(firstEntry.text3)
                let count = message.tasksCount
                if count > 0 {
                    parts.append(L10n.ordListStatusCount(count).text)
                }
                return parts.joined(separator: " • ")
            }
        }

        private var chipBackgroundColor: Color {
            if message.hasUnreadMessages {
                return Colors.primary100
            }
            return Colors.systemBackgroundSecondary
        }

        private var chipTextColor: Color {
            if message.hasUnreadMessages {
                return Colors.primary900
            }
            return Colors.systemLabel
        }
    }

    struct OrderStatusChip: View {
        let status: OrderChipStatus
        let text: String

        var body: some View {
            HStack(spacing: 4) {
                if status.isCompleted {
                    Image(systemName: SFSymbolName.checkmark)
                        .font(.system(size: 10, weight: .semibold))
                }

                Text(text)
                    .font(.system(size: 12))
            }
            .foregroundColor(status.foregroundColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(status.backgroundColor)
            .cornerRadius(16)
        }
    }

    struct SelectAllHeader: View {
        let allSelected: Bool
        let totalCount: Int
        let onToggleSelectAll: () -> Void

        var body: some View {
            HStack(spacing: 0) {
                Button(action: onToggleSelectAll) {
                    Image(systemName: allSelected ? SFSymbolName.checkmarkCircleFill : SFSymbolName.circle)
                        .font(.title3)
                        .foregroundColor(allSelected ? Colors.primary600 : Colors.systemLabelSecondary)
                        .frame(width: 22, height: 28)
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    Button(action: onToggleSelectAll) {
                        Text(L10n.msgBtnSelectAll)
                            .font(.caption.weight(.medium))
                            .foregroundColor(Colors.systemLabelSecondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    Text(L10n.msgTxtTotalD(totalCount))
                        .font(.caption.weight(.medium))
                        .foregroundColor(Colors.systemLabelSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .padding(.leading, 16)
        }
    }

    struct SelectionToolbar: View {
        let hasPendingChanges: Bool
        let onMarkCompleted: () -> Void

        var body: some View {
            VStack(spacing: 4) {
                Button(action: onMarkCompleted) {
                    Text(L10n.msgBtnMarkCompleted)
                }
                .buttonStyle(.primary(isEnabled: hasPendingChanges))
                .disabled(!hasPendingChanges)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
            .background(Colors.systemBackground.ignoresSafeArea())
            .overlay(alignment: .top) { Divider() }
        }
    }

    struct NoMessagesView: View {
        let image: ProfilePicture?
        let userImageData: Data?
        let color: ProfileColor?
        let connection: ProfileConnectionStatus?
        let onRefresh: () -> Void

        /// Logged in means there is something to sync; logged out means the button has to send the
        /// user through the card wall first.
        private var isConnected: Bool {
            connection == .connected
        }

        var body: some View {
            VStack(spacing: 16) {
                ProfilePictureView(
                    image: image,
                    userImageData: userImageData,
                    color: color,
                    connection: connection,
                    style: .large
                ) {}

                VStack(spacing: 4) {
                    Text(L10n.msgTxtEmptyListTitle)
                        .font(.headline.weight(.bold))
                        .foregroundColor(Colors.systemLabel)
                        .multilineTextAlignment(.center)

                    Text(isConnected ? L10n.msgTxtEmptyListMessage : L10n.msgTxtEmptyListMessageDisconnected)
                        .font(.subheadline)
                        .foregroundColor(Colors.systemLabelSecondary)
                        .multilineTextAlignment(.center)
                }

                if isConnected {
                    Button(action: onRefresh) {
                        Label {
                            Text(L10n.msgBtnRefresh)
                        } icon: {
                            Image(systemName: SFSymbolName.refresh)
                        }
                    }
                    .buttonStyle(.secondarySmall)
                    .accessibility(identifier: A11y.mainScreen.erxBtnRefresh)
                } else {
                    Button(action: onRefresh) {
                        Text(L10n.msgBtnLogin)
                    }
                    .buttonStyle(.primarySmall)
                    .accessibility(identifier: A11y.mainScreen.erxBtnLogin)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
            .accessibility(identifier: A11y.orders.list.ordTxtEmptyList)
        }
    }
}

#Preview("List") {
    NavigationStack {
        MessageThreadListView(store: MessageThreadListDomain.Dummies.storeFor(
            MessageThreadListDomain.State(communicationMessage: Shared(value: [
                CommunicationMessage.order(Order.Dummies.orderCommunications1),
                CommunicationMessage.internalCommunication(InternalCommunication(
                    messages: [
                        InternalCommunication.Message(
                            id: "welcome-1",
                            timestamp: Date(),
                            text: "Willkommen bei der E-Rezept App!",
                            version: "0.0.0",
                            isRead: false
                        ),
                    ]
                )),
                CommunicationMessage.order(Order.Dummies.orderCommunications2),
            ]))
        ))
    }
}

#Preview("Empty") {
    NavigationStack {
        MessageThreadListView(
            store: Store(initialState: MessageThreadListDomain.State()) {
                MessageThreadListDomain()
            } withDependencies: {
                $0.communicationsRepository = .testValue
                $0.internalCommunicationClient = .testValue
            }
        )
    }
}
