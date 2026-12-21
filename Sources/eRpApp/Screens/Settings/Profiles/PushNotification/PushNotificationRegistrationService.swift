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

import AsyncHelpers
import CodedError
import Combine
import Dependencies
import DependenciesMacros
import DeviceKit
import FHIRClient
import Foundation
import HTTPClient
import PushNotificationCrypto
import Sharing

/// Orchestrates the FdV-Instanz push-notification registration against the E-Rezept Fachdienst.
///
/// Mirrors `ConsentService`: resolves the per-profile session, ensures the user is authenticated,
/// then performs the registration / channel-configuration calls. The crypto orchestration (iss
/// generation, key-chain initialisation) and APNs registration are implemented here; the raw
/// Fachdienst HTTP calls are delegated to `PushNotificationFachdienstClient` (the transport seam).
/// [REQ:gemF_PushNotification:A_27172#1] Implements the "FdV-Instanz registrieren" use case
@DependencyClient
struct PushNotificationRegistrationService {
    /// Requests APNs authorization, registers the device and registers the pusher for the profile.
    var register: @Sendable (_ profileId: UUID) async throws -> RegistrationResult
    /// Registers the pusher and, on success, subscribes to every Fachdienst channel in one operation.
    /// Reusable entry point for "enable push + all notifications". Returns
    /// `.registeredAndSubscribed` on full success, `.registered` if only the subscribe step
    /// failed. [REQ:gemF_PushNotification:A_27172#4]
    var registerAndSubscribeAllChannels: @Sendable (_ profileId: UUID) async throws -> RegistrationResult
    /// Registers the pusher and, on success, subscribes exactly the given channels. Used to renew a
    /// pusher when the user re-enables a channel after (de-)registration. Returns `.registeredAndSubscribed`
    /// on full success, `.registered` if only the subscribe step failed. [REQ:gemF_PushNotification:A_27172#5]
    var registerAndSubscribeChannels: @Sendable (_ profileId: UUID, _ channelIds: [String]) async throws
        -> RegistrationResult
    /// Deregisters the pusher for the profile (POST /pushers/v1/set with kind = null).
    /// [REQ:gemF_PushNotification:A_27184#3] Lets the user disable push notifications / revoke consent
    var deregister: @Sendable (_ profileId: UUID) async throws -> Void
    /// Best-effort Fachdienst pusher deletion (when still authenticatable), then always purges the
    /// local key material and registration record. Never throws — must not block profile deletion.
    /// [REQ:gemF_PushNotification:A_27184#6] Deregistration triggered by profile deletion
    var deregisterAndPurgeOnProfileDeletion: @Sendable (_ profileId: UUID) async -> Void = { _ in }
    /// Deletes an arbitrary registered pusher by pushkey/appId, e.g. from the registered-devices list
    /// (not necessarily this device's own). If the deleted pusher turns out to be this device's own
    /// registration, also purges local crypto key material and the local registration record — same
    /// cleanup as `deregister`. [REQ:gemF_PushNotification:A_27665#1]
    var deletePusher: @Sendable (_ profileId: UUID, _ pushkey: String, _ appId: String) async throws -> Void
    /// Subscribes or unsubscribes a group of channels for the profile's pusher, applying the same
    /// state to every `channelId`. A user-facing toggle maps to one or more Fachdienst channels.
    /// [REQ:gemF_PushNotification:A_28210,A_27666] Lets the user manage channel configuration
    var configureChannel: @Sendable (_ profileId: UUID, _ channelIds: [String], _ enabled: Bool) async throws -> Void
    /// Loads the current channel subscription states for the profile's pusher (GET /channels/{pushkey}).
    var loadChannels: @Sendable (_ profileId: UUID) async throws -> [ChannelState]
    /// Lists all pushers registered at the Fachdienst for the profile's authenticated user (GET /pushers/v1).
    /// [REQ:gemF_PushNotification:A_27664#3] Lets the user view their registered pushers/devices
    var listPushers: @Sendable (_ profileId: UUID) async throws -> [PusherInfo]
    /// The pushkey this profile registered locally — used to mark the current device in the pusher list.
    var registeredPushkey: @Sendable (_ profileId: UUID) -> String? = { _ in nil }
    /// Whether the push-consent alert has already been presented to this user (once-per-user gating).
    /// [REQ:gemF_PushNotification:A_27182#2]
    var hasPresentedConsentAlert: @Sendable (_ profileId: UUID) -> Bool = { _ in false }
    /// Records that the push-consent alert has been presented to this user.
    var markConsentAlertPresented: @Sendable (_ profileId: UUID) -> Void = { _ in }
    /// Checks, when a local registration (consent) exists for the profile, whether the push-provider-
    /// assigned pushkey has changed since it was cached. If so, deletes the old pushkey at the
    /// Fachdienst (best-effort) and re-runs "FdV-Instanz registrieren" with the new one, preserving the
    /// profile's previously-subscribed channels. No-op (`nil`) when there's no local registration, OS
    /// authorization was revoked, the user isn't currently authenticated, or the pushkey is unchanged.
    /// [REQ:gemF_PushNotification:A_27171#1]
    var reconcilePushkeyIfNeeded: @Sendable (_ profileId: UUID) async throws -> RegistrationResult?
    /// Runs `reconcilePushkeyIfNeeded` for every profile that has a local registration. Intended to be
    /// called once per app start.
    var reconcileAllPushkeysIfNeeded: @Sendable () async -> Void = {}
}

extension PushNotificationRegistrationService {
    /// All Fachdienst push channel ids. Static for now (rather than discovered via `GET /channels`).
    /// Keep in sync with `PushNotificationChannelsDomain.ChannelID.pushNotificationServiceChannelIds` — the
    /// `testAllChannelIds_matchesUIChannelGrouping` test guards against drift.
    static let allChannelIds: [String] = [
        "erp.task.activate",
        "erp.communication.new",
        "erp.task.accept",
        "erp.task.close",
        "erp.task.dispense",
        "erp.task.reject",
        "erp.task.abort",
        "erp.chargeitem.create",
        "erp.chargeitem.update",
        "erp.task.vertreter",
        "erp.eu.prescription.close",
        "erp.eu.prescription.get",
        "erp.eu.prescription.redeem",
    ]

    /// The `String` raw value is not used in production; it exists so the type gets its `Codable`
    /// conformance from the stdlib's `RawRepresentable` extensions, which keeps UI-test scenario JSON
    /// readable (`"registered"` instead of the synthesised `{"registered":{}}`).
    enum RegistrationResult: String, Equatable {
        /// Pusher registered. From `registerAndSubscribeAllChannels` this also means the channel
        /// subscription step did **not** complete (see `registeredAndSubscribed`).
        case registered
        /// Pusher registered **and** all Fachdienst channels were subscribed in the same operation.
        case registeredAndSubscribed
        case notAuthenticated
        case permissionDenied
    }
}

@CodedError("702")
enum PushNotificationRegistrationError: Error, Equatable {
    @ErrorCode("01")
    case missingPushGatewayURL
    @ErrorCode("02")
    case missingAppId
    @ErrorCode("03")
    case notRegistered
}

// MARK: - Live orchestration

extension PushNotificationRegistrationService: DependencyKey {
    static var liveValue: PushNotificationRegistrationService {
        @Dependency(\.userSessionProvider) var userSessionProvider
        @Dependency(\.apnsRegistrationService) var apnsRegistrationService
        @Dependency(\.pushNotificationCrypto) var crypto
        @Dependency(\.pushNotificationClient) var pushNotificationClient
        @Dependency(\.uuid) var uuid
        @Dependency(\.userDataStore.appConfiguration) var appConfiguration

        @Sendable
        func isAuthenticated(_ profileId: UUID) async throws -> Bool {
            let loginHandler = userSessionProvider.userSession(for: profileId).idpSessionLoginHandler
            switch try await loginHandler.isAuthenticated().async() {
            case .success(true): return true
            default: return false
            }
        }

        @Sendable
        func obtainDeviceToken() async throws -> Data? {
            // [REQ:gemF_PushNotification:A_27173#2] Obtain the pushkey from the push provider (APNs)
            do {
                return try await apnsRegistrationService.requestAuthorizationAndRegister()
            } catch APNSRegistrationError.permissionDenied {
                return nil
            }
        }

        @Sendable
        func performRegister(_ profileId: UUID, pushkey: String) async throws -> RegistrationResult {
            guard try await isAuthenticated(profileId) else { return .notAuthenticated }

            // [REQ:gemF_PushNotification:A_27174#2] Generate iss + time_iss_created
            let (iss, timeISSCreated) = crypto.createInitialSharedSecret()
            let keyIdentifier = uuid().uuidString

            // [REQ:gemF_PushNotification:A_27168] app_id is the host bundle identifier
            guard let appId = Self.appId() else { throw PushNotificationRegistrationError.missingAppId }
            guard let gateway = appConfiguration.pushGateway else {
                throw PushNotificationRegistrationError.missingPushGatewayURL
            }
            // The push gateway `data.url` must carry the well-known `/push/v1/` path that the
            // Fachdienst extends (notify*). The config only holds the gateway host.
            let pushGatewayURL = Self.pushGatewayURL(for: gateway)

            // [REQ:gemF_PushNotification:A_27175] POST /pushers/v1/set at the Fachdienst
            // [REQ:gemF_PushNotification:A_27396] No personal/KVNR data in the registration payload
            let registration = await PusherRegistration(
                appId: appId,
                pushkey: pushkey,
                appDisplayName: Self.appDisplayName,
                deviceDisplayName: Self.deviceDisplayName(),
                lang: Self.preferredLanguage,
                pushGatewayURL: pushGatewayURL,
                initialSharedSecret: iss.hexEncodedString(),
                timeISSCreated: timeISSCreated,
                keyIdentifier: keyIdentifier
            )
            try await pushNotificationClient.setPusher(profileId, registration)

            // [REQ:gemF_PushNotification:A_27176#2,A_27177#2] Initial key derivation + persistence
            // [REQ:gemF_PushNotification:A_27375#2] iss itself is not persisted - dropped after derivation
            try crypto.initializeKeyGeneration(iss, timeISSCreated, keyIdentifier)

            @Shared(.pushNotificationRegistrations) var registrations
            // Registering mints a fresh keyIdentifier, so a previous generation's keys are dead weight in
            // the keychain. Drop them before replacing the record that points at them.
            if let previous = registrations[profileId.uuidString]?.keyIdentifier, previous != keyIdentifier {
                try? crypto.purgeKeyGenerations(previous)
            }
            $registrations.withLock { state in
                state[profileId.uuidString] = .init(keyIdentifier: keyIdentifier, pushkey: pushkey, channels: [])
            }
            return .registered
        }

        /// Checks authentication first (before touching APNs at all), then obtains a fresh device token
        /// and registers. Shared by `register`/`registerAndSubscribeAllChannels`/`registerAndSubscribeChannels`
        /// so an unauthenticated call never triggers an APNs authorization prompt/round trip.
        @Sendable
        func registerWithFreshToken(_ profileId: UUID) async throws -> RegistrationResult {
            guard try await isAuthenticated(profileId) else { return .notAuthenticated }
            guard let token = try await obtainDeviceToken() else { return .permissionDenied }
            return try await performRegister(profileId, pushkey: token.hexEncodedString())
        }

        /// Subscribes the given channels (enabled) for the profile's pusher and merges them into the local
        /// channel set (preserving order). Requires an existing registration.
        @Sendable
        func subscribeChannels(_ profileId: UUID, _ channelIds: [String]) async throws {
            @Shared(.pushNotificationRegistrations) var registrations
            guard let local = registrations[profileId.uuidString] else {
                throw PushNotificationRegistrationError.notRegistered
            }
            try await pushNotificationClient.setChannels(
                profileId,
                local.pushkey,
                channelIds.map { .init(channelId: $0, enabled: true) }
            )
            $registrations.withLock { state in
                let existing = state[profileId.uuidString]?.channels ?? []
                state[profileId.uuidString]?.channels = existing + channelIds.filter { !existing.contains($0) }
            }
        }

        /// [REQ:gemF_PushNotification:A_27171#4] Deletes the old pushkey (best-effort) and re-registers with
        /// the new one when the push-provider-assigned pushkey has changed, preserving the profile's
        /// previously-subscribed channels. `nil` when there's nothing to reconcile.
        @Sendable
        func reconcilePushkey(_ profileId: UUID) async throws -> RegistrationResult? {
            @Shared(.pushNotificationRegistrations) var registrations
            guard let local = registrations[profileId.uuidString] else { return nil }
            guard try await isAuthenticated(profileId) else { return nil }
            guard let token = try await obtainDeviceToken() else { return nil }
            let newPushkey = token.hexEncodedString()
            guard newPushkey != local.pushkey else { return nil }

            if let appId = Self.appId() {
                try? await pushNotificationClient.deletePusher(profileId, local.pushkey, appId)
            }
            try? crypto.purgeKeyGenerations(local.keyIdentifier)

            let previousChannels = local.channels
            let result = try await performRegister(profileId, pushkey: newPushkey)
            guard result == .registered, !previousChannels.isEmpty else { return result }
            do {
                try await subscribeChannels(profileId, previousChannels)
                return .registeredAndSubscribed
            } catch {
                return .registered
            }
        }

        /// Deletes the pusher identified by `pushkey`/`appId` at the Fachdienst. If `pushkey` matches
        /// this device's own locally-cached registration, also purges the crypto key material and the
        /// local registration record, so the app no longer believes it's registered.
        @Sendable
        func performDeletePusher(_ profileId: UUID, _ pushkey: String, _ appId: String) async throws {
            try await pushNotificationClient.deletePusher(profileId, pushkey, appId)
            @Shared(.pushNotificationRegistrations) var registrations
            guard let local = registrations[profileId.uuidString], local.pushkey == pushkey else { return }
            // [REQ:gemF_PushNotification:A_27184#4] The pusher is gone; drop the now-obsolete key material
            // and the locally persisted registration (pushkey/keyIdentifier/channels).
            try? crypto.purgeKeyGenerations(local.keyIdentifier)
            $registrations.withLock { $0[profileId.uuidString] = nil }
        }

        /// Drops the local registration record and its key material after the Fachdienst reported the
        /// pusher as gone. Same cleanup as `performDeletePusher`, minus the Fachdienst call — there is
        /// nothing left to delete there.
        @Sendable
        func purgeStaleRegistration(_ profileId: UUID) {
            @Shared(.pushNotificationRegistrations) var registrations
            if let local = registrations[profileId.uuidString] {
                try? crypto.purgeKeyGenerations(local.keyIdentifier)
            }
            $registrations.withLock { $0[profileId.uuidString] = nil }
        }
        return PushNotificationRegistrationService(
            register: { profileId in
                try await registerWithFreshToken(profileId)
            },
            registerAndSubscribeAllChannels: { profileId in
                // [REQ:gemF_PushNotification:A_27172#6] Register the pusher, then subscribe to all channels.
                let result = try await registerWithFreshToken(profileId)
                guard result == .registered else { return result }
                do {
                    try await subscribeChannels(profileId, Self.allChannelIds)
                    return .registeredAndSubscribed
                } catch {
                    // The pusher is registered; only the channel subscription failed. Report the partial
                    // success so the caller keeps "registered" state (the toggles just won't all be on).
                    return .registered
                }
            },
            registerAndSubscribeChannels: { profileId, channelIds in
                // Renew the pusher (set pusher), then subscribe exactly the requested channels.
                let result = try await registerWithFreshToken(profileId)
                guard result == .registered else { return result }
                do {
                    try await subscribeChannels(profileId, channelIds)
                    return .registeredAndSubscribed
                } catch {
                    return .registered
                }
            },
            deregister: { profileId in
                @Shared(.pushNotificationRegistrations) var registrations
                guard let local = registrations[profileId.uuidString] else { return }
                guard let appId = Self.appId() else { throw PushNotificationRegistrationError.missingAppId }
                try await performDeletePusher(profileId, local.pushkey, appId)
            },
            deregisterAndPurgeOnProfileDeletion: { profileId in
                @Shared(.pushNotificationRegistrations) var registrations
                guard let local = registrations[profileId.uuidString] else { return }
                // A failed Fachdienst call only leaves an orphaned pusher (removable from another device).
                if let appId = Self.appId(), await (try? isAuthenticated(profileId)) == true {
                    try? await pushNotificationClient.deletePusher(profileId, local.pushkey, appId)
                }
                try? crypto.purgeKeyGenerations(local.keyIdentifier)
                $registrations.withLock { $0[profileId.uuidString] = nil }
            },
            deletePusher: { profileId, pushkey, appId in
                try await performDeletePusher(profileId, pushkey, appId)
            },
            configureChannel: { profileId, channelIds, enabled in
                @Shared(.pushNotificationRegistrations) var registrations
                guard let local = registrations[profileId.uuidString] else {
                    throw PushNotificationRegistrationError.notRegistered
                }
                do {
                    try await pushNotificationClient.setChannels(
                        profileId,
                        local.pushkey,
                        channelIds.map { .init(channelId: $0, enabled: enabled) }
                    )
                } catch {
                    guard Self.isStaleRegistration(error) else { throw error }
                    purgeStaleRegistration(profileId)
                    throw PushNotificationRegistrationError.notRegistered
                }
                $registrations.withLock { state in
                    var channels = Set(state[profileId.uuidString]?.channels ?? [])
                    if enabled {
                        channels.formUnion(channelIds)
                    } else {
                        channels.subtract(channelIds)
                    }
                    state[profileId.uuidString]?.channels = Array(channels)
                }
            },
            loadChannels: { profileId in
                @Shared(.pushNotificationRegistrations) var registrations
                guard let local = registrations[profileId.uuidString] else {
                    throw PushNotificationRegistrationError.notRegistered
                }
                do {
                    return try await pushNotificationClient.getChannels(profileId, local.pushkey)
                } catch {
                    guard Self.isStaleRegistration(error) else { throw error }
                    purgeStaleRegistration(profileId)
                    throw PushNotificationRegistrationError.notRegistered
                }
            },
            listPushers: { profileId in
                try await pushNotificationClient.getPushers(profileId)
            },
            registeredPushkey: { profileId in
                @Shared(.pushNotificationRegistrations) var registrations
                return registrations[profileId.uuidString]?.pushkey
            },
            hasPresentedConsentAlert: { profileId in
                @Shared(.pushConsentAlertPresented) var presented
                return presented[profileId.uuidString] == true
            },
            markConsentAlertPresented: { profileId in
                @Shared(.pushConsentAlertPresented) var presented
                $presented.withLock { $0[profileId.uuidString] = true }
            },
            reconcilePushkeyIfNeeded: { profileId in
                try await reconcilePushkey(profileId)
            },
            reconcileAllPushkeysIfNeeded: {
                @Shared(.pushNotificationRegistrations) var registrations
                for key in registrations.keys {
                    guard let profileId = UUID(uuidString: key) else { continue }
                    _ = try? await reconcilePushkey(profileId)
                }
            }
        )
    }

    /// `true` when the error is the Fachdienst's "push registration not found" answer on
    /// `/channels/v1/{pushkey}` — the pusher was deleted from another device (A_27665) or dropped by the
    /// Fachdienst after the push gateway rejected the pushkey. Matched on the 404 alone: the Fachdienst
    /// currently returns `errorCode: malformedRequest` with it, while the API spec says `notFound`.
    static func isStaleRegistration(_ error: Swift.Error) -> Bool {
        guard let fhirError = error as? FHIRClient.Error,
              case let .http(fhirClientHttpError) = fhirError,
              case let .httpError(urlError) = fhirClientHttpError.httpClientError else { return false }
        return urlError.code.rawValue == HTTPStatusCode.notFound.rawValue
    }

    /// app_id used for the registration: the host bundle identifier (e.g. "de.gematik.erp4ios.eRezept.apns").
    static func appId() -> String? {
        "\(Bundle.main.bundleIdentifier ?? "dummy.app.identifier").apns"
    }

    /// Well-known path the push gateway `data.url` must carry; the Fachdienst extends it (notify*).
    /// Note: this is the push *gateway* path and is independent of the FD's `/pushers/v1` route
    /// versioning — the FD validates that `data.url` ends with `/push/v1/`.
    static let pushGatewayPath = "push/v1/"

    /// Builds the push gateway `data.url` from the configured gateway host, ensuring exactly one
    /// `/push/v1/` path segment with a trailing slash.
    static func pushGatewayURL(for gateway: URL) -> String {
        let base = gateway.absoluteString
        let trimmed = base.hasSuffix("/") ? String(base.dropLast()) : base
        return "\(trimmed)/\(pushGatewayPath)"
    }

    /// app_display_name for the pusher (the localized app name; not personal data).
    static var appDisplayName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "E-Rezept"
    }

    /// Preferred language for notifications (e.g. "de").
    static var preferredLanguage: String {
        Locale.current.language.languageCode?.identifier ?? "de"
    }

    /// device_display_name for the pusher. Uses the device's marketing name (e.g. "iPhone 15 Pro") via
    /// DeviceKit, so registered devices are distinguishable in the pushers list. This is model
    /// information, not personal data such as a user-assigned device name (A_27396). DeviceKit maintains
    /// the model → marketing-name mapping upstream and degrades gracefully for unknown/new devices.
    static func deviceDisplayName() async -> String {
        await MainActor.run { Device.current.safeDescription }
    }
}

// MARK: - Transport (Client-FD Push API, OpenAPI 1.2.0)

/// HTTP transport to the E-Rezept Fachdienst push endpoints (`/pushers/v1`, `/channels/v1/...`),
/// routed through the per-profile authenticated VAU channel via the cached erp `FHIRClient`.
@DependencyClient
struct PushNotificationClient {
    /// POST /pushers/v1/set — create/update the pusher registration.
    var setPusher: @Sendable (_ profileId: UUID, _ registration: PusherRegistration) async throws -> Void
    /// POST /pushers/v1/set with kind = null — delete the pusher registration.
    var deletePusher: @Sendable (_ profileId: UUID, _ pushkey: String, _ appId: String) async throws -> Void
    /// POST /channels/v1/{pushkey} — subscribe/unsubscribe channels.
    var setChannels: @Sendable (_ profileId: UUID, _ pushkey: String, _ channels: [ChannelSubscription]) async throws
        -> Void
    /// GET /channels/v1/{pushkey} — current channel subscription states for a device.
    var getChannels: @Sendable (_ profileId: UUID, _ pushkey: String) async throws -> [ChannelState]
    /// GET /pushers/v1 — all pushers registered for the authenticated user (A_27664).
    var getPushers: @Sendable (_ profileId: UUID) async throws -> [PusherInfo]
}

extension PushNotificationClient: DependencyKey {
    static var liveValue: PushNotificationClient {
        @Dependency(\.fhirClientServiceFactory) var fhirClientServiceFactory

        @Sendable
        func post(_ profileId: UUID, path: String, body: some Encodable) async throws {
            let client = fhirClientServiceFactory.erpClientForProfile(profileId)
            let operation = try PushAPIOperation(path: path, body: Self.encode(body))
            try await client.execute(operation: operation).async()
        }

        @Sendable
        func get<Value: Decodable>(_ profileId: UUID, path: String) async throws -> Value {
            let client = fhirClientServiceFactory.erpClientForProfile(profileId)
            let operation = PushGetOperation<Value>(path: path)
            return try await client.execute(operation: operation).async()
        }

        return PushNotificationClient(
            setPusher: { profileId, registration in
                try await post(profileId, path: "pushers/v1/set", body: PusherWire(registration: registration))
            },
            deletePusher: { profileId, pushkey, appId in
                try await post(
                    profileId,
                    path: "pushers/v1/set",
                    body: PusherDeletionWire(appId: appId, pushkey: pushkey)
                )
            },
            setChannels: { profileId, pushkey, channels in
                let escaped = pushkey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pushkey
                try await post(profileId, path: "channels/v1/\(escaped)", body: ChannelsWire(channels: channels))
            },
            getChannels: { profileId, pushkey in
                let escaped = pushkey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pushkey
                let wire: ChannelsGetWire = try await get(profileId, path: "channels/v1/\(escaped)")
                return wire.channels.map { ChannelState(id: $0.id, status: $0.status) }
            },
            getPushers: { profileId in
                let wire: PushersGetWire = try await get(profileId, path: "pushers/v1")
                return wire.pushers.map {
                    PusherInfo(
                        appId: $0.appId ?? "",
                        pushkey: $0.pushkey ?? "",
                        appDisplayName: $0.appDisplayName ?? "",
                        deviceDisplayName: $0.deviceDisplayName ?? ""
                    )
                }
            }
        )
    }

    static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(value)
    }
}

/// Generic `FHIRClientOperation` for the JSON push API. Resolves against the erp client's `base`
/// server (inner VAU request URL); the response body is an empty object on success.
private struct PushAPIOperation: FHIRClientOperation {
    typealias Value = Void

    let path: String
    let body: Data?

    var relativeUrlString: String? {
        path
    }

    var httpHeaders: [String: String] {
        var headers = ["Content-Type": "application/json", "Accept": "application/json"]
        // The VAU inner request is serialized manually (URLRequest+Serialize); Content-Length is not
        // derived automatically, so the FD's HTTP parser rejects the body unless we set it explicitly.
        if let dataLength = body?.count, dataLength > 0 {
            headers["Content-Length"] = String(dataLength)
        }
        return headers
    }

    var httpMethod: HTTPMethod {
        .post
    }

    var httpBody: Data? {
        body
    }

    func handle(response _: FHIRClient.Response) throws {}
}

/// Generic `FHIRClientOperation` for reading JSON from the push API. Resolves against the erp
/// client's `base` server (inner VAU request URL) and decodes the response body into `Value`.
private struct PushGetOperation<Value: Decodable>: FHIRClientOperation {
    let path: String

    var relativeUrlString: String? {
        path
    }

    var httpHeaders: [String: String] {
        ["Accept": "application/json"]
    }

    var httpMethod: HTTPMethod {
        .get
    }

    var httpBody: Data? {
        nil
    }

    func handle(response: FHIRClient.Response) throws -> Value {
        let decoder = JSONDecoder()
        // Symmetric with the encoder (`convertToSnakeCase`); needed for keys like `app_display_name`.
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Value.self, from: response.body)
    }
}

// MARK: - Models

/// Domain-level registration payload assembled by `PushNotificationRegistrationService`.
struct PusherRegistration: Equatable {
    let appId: String
    let pushkey: String
    let appDisplayName: String
    let deviceDisplayName: String
    let lang: String
    let pushGatewayURL: String
    let initialSharedSecret: String
    let timeISSCreated: String
    let keyIdentifier: String
}

struct ChannelSubscription: Equatable {
    let channelId: String
    let enabled: Bool
}

/// A pusher registered for the authenticated user, as returned by `GET /pushers/v1` (A_27664).
struct PusherInfo: Equatable {
    let appId: String
    let pushkey: String
    let appDisplayName: String
    let deviceDisplayName: String
}

/// Current subscription state of a channel as returned by `GET /push/v1/channels/{pushkey}`.
struct ChannelState: Equatable {
    let id: String
    let status: Status

    enum Status: String, Decodable, Equatable {
        case enabled
        case disabled
        case notSet = "not_set"
    }
}

// MARK: - Wire models (snake_case via JSONEncoder.keyEncodingStrategy = .convertToSnakeCase)

private struct PusherWire: Encodable {
    let lang: String
    let kind = "http"
    let appDisplayName: String
    let deviceDisplayName: String
    let appId: String
    let pushkey: String
    let data: DataWire
    let encryption: EncryptionWire
    let append = false

    init(registration: PusherRegistration) {
        lang = registration.lang
        appDisplayName = registration.appDisplayName
        deviceDisplayName = registration.deviceDisplayName
        appId = registration.appId
        pushkey = registration.pushkey
        data = DataWire(url: registration.pushGatewayURL)
        encryption = EncryptionWire(
            timeIssCreated: registration.timeISSCreated,
            iss: registration.initialSharedSecret,
            keyIdentifier: registration.keyIdentifier
        )
    }

    struct DataWire: Encodable {
        let url: String
    }

    struct EncryptionWire: Encodable {
        let method = "aes-hmac-sha256"
        let timeIssCreated: String
        let iss: String
        let keyIdentifier: String
    }
}

private struct PusherDeletionWire: Encodable {
    let appId: String
    let pushkey: String

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(appId, forKey: .appId)
        try container.encode(pushkey, forKey: .pushkey)
        // kind = null signals deletion of the pusher.
        try container.encodeNil(forKey: .kind)
    }

    enum CodingKeys: String, CodingKey {
        case appId
        case pushkey
        case kind
    }
}

private struct ChannelsWire: Encodable {
    let channels: [ChannelWire]

    init(channels: [ChannelSubscription]) {
        self.channels = channels.map { ChannelWire(id: $0.channelId, status: $0.enabled ? "enabled" : "disabled") }
    }

    struct ChannelWire: Encodable {
        let id: String
        let status: String
    }
}

/// Decodes the `GET /push/v1/channels/{pushkey}` response body.
private struct ChannelsGetWire: Decodable {
    let channels: [ChannelWire]

    struct ChannelWire: Decodable {
        let id: String
        let status: ChannelState.Status
    }
}

/// Decodes the `GET /pushers/v1` response body. Fields are optional so a partial/extended payload still
/// decodes (keys arrive de-snake_cased via the operation's decoder).
private struct PushersGetWire: Decodable {
    let pushers: [PusherWireItem]

    struct PusherWireItem: Decodable {
        let appId: String?
        let pushkey: String?
        let appDisplayName: String?
        let deviceDisplayName: String?
    }
}

/// Locally persisted state for a profile's pusher registration.
struct PushNotificationRegistrationState: Equatable, Codable {
    var keyIdentifier: String
    var pushkey: String
    var channels: [String]
}

extension SharedReaderKey
    where Self == FileStorageKey<[String: PushNotificationRegistrationState]>.Default {
    /// Per-profile (keyed by profile UUID string) local push-registration state.
    static var pushNotificationRegistrations: Self {
        Self[.fileStorage(.pushNotificationRegistrationsURL), default: [:]]
    }
}

extension SharedReaderKey where Self == FileStorageKey<[String: Bool]>.Default {
    /// Per-profile (keyed by profile UUID string) flag: has the push-consent alert already been presented
    /// to this user? Used to show it only once, ever, per user. Kept in the (backup-included) Documents
    /// root — unlike the device-local registration — so the "already asked" decision survives a restore.
    static var pushConsentAlertPresented: Self {
        Self[.fileStorage(.pushConsentAlertPresentedURL), default: [:]]
    }
}

extension URL {
    /// Directory holding the local push-registration record. Excluded from iCloud/device backups: it
    /// only caches device-local state (the APNs pushkey, key identifier and channel cache), and a
    /// backed-up token would be stale once restored onto a different device. The exclusion is applied to
    /// the directory rather than the file so it survives the storage layer's atomic rewrites (write to a
    /// temp file + rename), which replace the file inode and would drop a file-level flag.
    private static var pushNotificationsDirectory: URL {
        let fileManager = FileManager.default
        var directory = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appending(path: "PushNotifications", directoryHint: .isDirectory)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        return directory
    }

    static var pushNotificationRegistrationsURL: Self {
        pushNotificationsDirectory.appending(path: "pushNotificationRegistrations.json")
    }

    static var pushConsentAlertPresentedURL: Self {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appending(path: "pushConsentAlertPresented.json")
    }
}

extension DependencyValues {
    var pushNotificationRegistrationService: PushNotificationRegistrationService {
        get { self[PushNotificationRegistrationService.self] }
        set { self[PushNotificationRegistrationService.self] = newValue }
    }

    var pushNotificationClient: PushNotificationClient {
        get { self[PushNotificationClient.self] }
        set { self[PushNotificationClient.self] = newValue }
    }
}

private extension Data { // swiftlint:disable:this no_extension_access_modifier
    func hexEncodedString() -> String {
        map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - SmartMock support (UI tests)

// `SmartMockStruct` generates a `MockAnswer<T>` field per closure of an annotated struct, and
// `MockAnswer` requires `T: Codable`. These conformances exist solely so this service can be driven
// from a UI-test scenario JSON (`TestScenarios.bundle/<Scenario>/PushNotificationRegistrationService.json`)
// — they are not the production wire format, which is handled by the `*Wire` models above.
//
// These two must stay in this file: Swift only synthesises `Codable` when the conformance is
// declared in the same file as the type. (`RegistrationResult` is exempt — it is `RawRepresentable`,
// so its conformance lives in `UITestScenarios/ScenarioLoader.swift` with the rest of the mock
// scaffolding.)
#if DEBUG
extension PusherInfo: Codable {}

extension ChannelState: Codable {}

/// `Status` already declares `Decodable`; `Codable` on the parent additionally needs `Encodable`,
/// which `RawRepresentable where RawValue == String` provides for free.
extension ChannelState.Status: Encodable {}
#endif

// swiftlint:enable file_length
