// Generated using Sourcery — https://github.com/krzysztofzablocki/Sourcery
// DO NOT EDIT
/// Use sourcery to update this file.

import BfArM
import eRpKit
import eRpLocalStorage
import Foundation
import Pharmacy
import FHIRVZD
#if DEBUG


// MARK: - SmartMockBfArMSession -

extension BfArMSession: SmartMock {
    static func smartMock(wrapped: BfArMSession, mocks: Mocks?, isRecording: Bool = false) -> BfArMSession {
        Self.mocks = mocks ?? Self.mocks
        return BfArMSession(
            fetchBfArMInfo: {
                guard !isRecording else {
                    let result = try await wrapped.fetchBfArMInfo($0)
                    Self.mocks.fetchBfArMInfoRecordings?.record(result)
                    return result ?? nil 
                }
                if let first = Self.mocks.fetchBfArMInfoRecordings?.next() {
                    return first
                }
                return try await wrapped.fetchBfArMInfo($0) ?? nil 
            },
            fetchCachedImage: {
                guard !isRecording else {
                    let result = try await wrapped.fetchCachedImage($0)
                    Self.mocks.fetchCachedImageRecordings?.record(result)
                    return result ?? nil 
                }
                if let first = Self.mocks.fetchCachedImageRecordings?.next() {
                    return first
                }
                return try await wrapped.fetchCachedImage($0) ?? nil 
            }
        )
    }

    static var mocks: Mocks = Mocks()

    struct Mocks: VerifiableMock {
        var fetchBfArMInfoRecordings: MockAnswer<BfArMDiGaDetails?>? = .delegate
        var fetchCachedImageRecordings: MockAnswer<Data?>? = .delegate

        static var expectedKeys: Set<String> {
            [
                "fetchBfArMInfoRecordings",
                "fetchCachedImageRecordings",
            ]
        }
    }
    func recordedData() throws -> CodableMock {
        return try CodableMock(
            "BfArMSession",
            Self.mocks
        )
    }
}


// MARK: - SmartMockPharmacyRemoteDataStore -

extension PharmacyRemoteDataStore: SmartMock {
    static func smartMock(wrapped: PharmacyRemoteDataStore, mocks: Mocks?, isRecording: Bool = false) -> PharmacyRemoteDataStore {
        Self.mocks = mocks ?? Self.mocks
        return PharmacyRemoteDataStore(
            searchPharmacies: {
                guard !isRecording else {
                    let result = try await wrapped.searchPharmacies($0,$1,$2)
                    Self.mocks.searchPharmaciesRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.searchPharmaciesRecordings?.next() {
                    return first
                }
                return try await wrapped.searchPharmacies($0,$1,$2)
            },
            fetchPharmacy: {
                guard !isRecording else {
                    let result = try await wrapped.fetchPharmacy($0)
                    Self.mocks.fetchPharmacyRecordings?.record(result)
                    return result ?? nil 
                }
                if let first = Self.mocks.fetchPharmacyRecordings?.next() {
                    return first
                }
                return try await wrapped.fetchPharmacy($0) ?? nil 
            },
            fetchInsurance: {
                guard !isRecording else {
                    let result = try await wrapped.fetchInsurance($0)
                    Self.mocks.fetchInsuranceRecordings?.record(result)
                    return result ?? nil 
                }
                if let first = Self.mocks.fetchInsuranceRecordings?.next() {
                    return first
                }
                return try await wrapped.fetchInsurance($0) ?? nil 
            },
            fetchAllInsurances: {
                guard !isRecording else {
                    let result = try await wrapped.fetchAllInsurances()
                    Self.mocks.fetchAllInsurancesRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.fetchAllInsurancesRecordings?.next() {
                    return first
                }
                return try await wrapped.fetchAllInsurances()
            },
            fetchEuCountries: {
                guard !isRecording else {
                    let result = try await wrapped.fetchEuCountries()
                    Self.mocks.fetchEuCountriesRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.fetchEuCountriesRecordings?.next() {
                    return first
                }
                return try await wrapped.fetchEuCountries()
            }
        )
    }

    static var mocks: Mocks = Mocks()

    struct Mocks: VerifiableMock {
        var searchPharmaciesRecordings: MockAnswer<[PharmacyLocation]>? = .delegate
        var fetchPharmacyRecordings: MockAnswer<PharmacyLocation?>? = .delegate
        var fetchInsuranceRecordings: MockAnswer<Insurance?>? = .delegate
        var fetchAllInsurancesRecordings: MockAnswer<[Insurance]>? = .delegate
        var fetchEuCountriesRecordings: MockAnswer<[Country]>? = .delegate

        static var expectedKeys: Set<String> {
            [
                "searchPharmaciesRecordings",
                "fetchPharmacyRecordings",
                "fetchInsuranceRecordings",
                "fetchAllInsurancesRecordings",
                "fetchEuCountriesRecordings",
            ]
        }
    }
    func recordedData() throws -> CodableMock {
        return try CodableMock(
            "PharmacyRemoteDataStore",
            Self.mocks
        )
    }
}


// MARK: - SmartMockPushNotificationRegistrationService -

extension PushNotificationRegistrationService: SmartMock {
    static func smartMock(wrapped: PushNotificationRegistrationService, mocks: Mocks?, isRecording: Bool = false) -> PushNotificationRegistrationService {
        Self.mocks = mocks ?? Self.mocks
        return PushNotificationRegistrationService(
            register: {
                guard !isRecording else {
                    let result = try await wrapped.register($0)
                    Self.mocks.registerRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.registerRecordings?.next() {
                    return first
                }
                return try await wrapped.register($0)
            },
            registerAndSubscribeAllChannels: {
                guard !isRecording else {
                    let result = try await wrapped.registerAndSubscribeAllChannels($0)
                    Self.mocks.registerAndSubscribeAllChannelsRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.registerAndSubscribeAllChannelsRecordings?.next() {
                    return first
                }
                return try await wrapped.registerAndSubscribeAllChannels($0)
            },
            registerAndSubscribeChannels: {
                guard !isRecording else {
                    let result = try await wrapped.registerAndSubscribeChannels($0,$1)
                    Self.mocks.registerAndSubscribeChannelsRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.registerAndSubscribeChannelsRecordings?.next() {
                    return first
                }
                return try await wrapped.registerAndSubscribeChannels($0,$1)
            },
            deregister: {
                guard !isRecording else {
                    do {
                        try await wrapped.deregister($0)
                    } catch {
                        // record the throw as an outcome, otherwise the replayed queue loses this call
                        Self.mocks.deregisterRecordings?.record(.failure(error.localizedDescription))
                        throw error
                    }
                    Self.mocks.deregisterRecordings?.record(.succeed)
                    return
                }
                switch Self.mocks.deregisterRecordings?.next() {
                case .succeed:
                    return
                case let .failure(message):
                    throw SmartMockError.mocked(message)
                // `nil` (no mock) and `.delegate` both fall through to the wrapped implementation
                default:
                    return try await wrapped.deregister($0)
                }
            },
            deregisterAndPurgeOnProfileDeletion: {
                guard !isRecording else {
                    await wrapped.deregisterAndPurgeOnProfileDeletion($0)
                    Self.mocks.deregisterAndPurgeOnProfileDeletionRecordings?.record(.succeed)
                    return
                }
                switch Self.mocks.deregisterAndPurgeOnProfileDeletionRecordings?.next() {
                // a non-throwing closure cannot surface `failure`, so it degenerates to `succeed`
                case .succeed, .failure:
                    return
                // `nil` (no mock) and `.delegate` both fall through to the wrapped implementation
                default:
                    return await wrapped.deregisterAndPurgeOnProfileDeletion($0)
                }
            },
            deletePusher: {
                guard !isRecording else {
                    do {
                        try await wrapped.deletePusher($0,$1,$2)
                    } catch {
                        // record the throw as an outcome, otherwise the replayed queue loses this call
                        Self.mocks.deletePusherRecordings?.record(.failure(error.localizedDescription))
                        throw error
                    }
                    Self.mocks.deletePusherRecordings?.record(.succeed)
                    return
                }
                switch Self.mocks.deletePusherRecordings?.next() {
                case .succeed:
                    return
                case let .failure(message):
                    throw SmartMockError.mocked(message)
                // `nil` (no mock) and `.delegate` both fall through to the wrapped implementation
                default:
                    return try await wrapped.deletePusher($0,$1,$2)
                }
            },
            configureChannel: {
                guard !isRecording else {
                    do {
                        try await wrapped.configureChannel($0,$1,$2)
                    } catch {
                        // record the throw as an outcome, otherwise the replayed queue loses this call
                        Self.mocks.configureChannelRecordings?.record(.failure(error.localizedDescription))
                        throw error
                    }
                    Self.mocks.configureChannelRecordings?.record(.succeed)
                    return
                }
                switch Self.mocks.configureChannelRecordings?.next() {
                case .succeed:
                    return
                case let .failure(message):
                    throw SmartMockError.mocked(message)
                // `nil` (no mock) and `.delegate` both fall through to the wrapped implementation
                default:
                    return try await wrapped.configureChannel($0,$1,$2)
                }
            },
            loadChannels: {
                guard !isRecording else {
                    let result = try await wrapped.loadChannels($0)
                    Self.mocks.loadChannelsRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.loadChannelsRecordings?.next() {
                    return first
                }
                return try await wrapped.loadChannels($0)
            },
            listPushers: {
                guard !isRecording else {
                    let result = try await wrapped.listPushers($0)
                    Self.mocks.listPushersRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.listPushersRecordings?.next() {
                    return first
                }
                return try await wrapped.listPushers($0)
            },
            registeredPushkey: {
                guard !isRecording else {
                    let result = wrapped.registeredPushkey($0)
                    Self.mocks.registeredPushkeyRecordings?.record(result)
                    return result ?? nil 
                }
                if let first = Self.mocks.registeredPushkeyRecordings?.next() {
                    return first
                }
                return wrapped.registeredPushkey($0) ?? nil 
            },
            hasPresentedConsentAlert: {
                guard !isRecording else {
                    let result = wrapped.hasPresentedConsentAlert($0)
                    Self.mocks.hasPresentedConsentAlertRecordings?.record(result)
                    return result
                }
                if let first = Self.mocks.hasPresentedConsentAlertRecordings?.next() {
                    return first
                }
                return wrapped.hasPresentedConsentAlert($0)
            },
            markConsentAlertPresented: {
                guard !isRecording else {
                    wrapped.markConsentAlertPresented($0)
                    Self.mocks.markConsentAlertPresentedRecordings?.record(.succeed)
                    return
                }
                switch Self.mocks.markConsentAlertPresentedRecordings?.next() {
                // a non-throwing closure cannot surface `failure`, so it degenerates to `succeed`
                case .succeed, .failure:
                    return
                // `nil` (no mock) and `.delegate` both fall through to the wrapped implementation
                default:
                    return wrapped.markConsentAlertPresented($0)
                }
            },
            reconcilePushkeyIfNeeded: {
                guard !isRecording else {
                    let result = try await wrapped.reconcilePushkeyIfNeeded($0)
                    Self.mocks.reconcilePushkeyIfNeededRecordings?.record(result)
                    return result ?? nil 
                }
                if let first = Self.mocks.reconcilePushkeyIfNeededRecordings?.next() {
                    return first
                }
                return try await wrapped.reconcilePushkeyIfNeeded($0) ?? nil 
            },
            reconcileAllPushkeysIfNeeded: {
                guard !isRecording else {
                    await wrapped.reconcileAllPushkeysIfNeeded()
                    Self.mocks.reconcileAllPushkeysIfNeededRecordings?.record(.succeed)
                    return
                }
                switch Self.mocks.reconcileAllPushkeysIfNeededRecordings?.next() {
                // a non-throwing closure cannot surface `failure`, so it degenerates to `succeed`
                case .succeed, .failure:
                    return
                // `nil` (no mock) and `.delegate` both fall through to the wrapped implementation
                default:
                    return await wrapped.reconcileAllPushkeysIfNeeded()
                }
            }
        )
    }

    static var mocks: Mocks = Mocks()

    struct Mocks: VerifiableMock {
        var registerRecordings: MockAnswer<PushNotificationRegistrationService.RegistrationResult>? = .delegate
        var registerAndSubscribeAllChannelsRecordings: MockAnswer<PushNotificationRegistrationService.RegistrationResult>? = .delegate
        var registerAndSubscribeChannelsRecordings: MockAnswer<PushNotificationRegistrationService.RegistrationResult>? = .delegate
        var deregisterRecordings: MockAnswerVoid? = .delegate
        var deregisterAndPurgeOnProfileDeletionRecordings: MockAnswerVoid? = .delegate
        var deletePusherRecordings: MockAnswerVoid? = .delegate
        var configureChannelRecordings: MockAnswerVoid? = .delegate
        var loadChannelsRecordings: MockAnswer<[ChannelState]>? = .delegate
        var listPushersRecordings: MockAnswer<[PusherInfo]>? = .delegate
        var registeredPushkeyRecordings: MockAnswer<String?>? = .delegate
        var hasPresentedConsentAlertRecordings: MockAnswer<Bool>? = .delegate
        var markConsentAlertPresentedRecordings: MockAnswerVoid? = .delegate
        var reconcilePushkeyIfNeededRecordings: MockAnswer<PushNotificationRegistrationService.RegistrationResult?>? = .delegate
        var reconcileAllPushkeysIfNeededRecordings: MockAnswerVoid? = .delegate

        static var expectedKeys: Set<String> {
            [
                "registerRecordings",
                "registerAndSubscribeAllChannelsRecordings",
                "registerAndSubscribeChannelsRecordings",
                "deregisterRecordings",
                "deregisterAndPurgeOnProfileDeletionRecordings",
                "deletePusherRecordings",
                "configureChannelRecordings",
                "loadChannelsRecordings",
                "listPushersRecordings",
                "registeredPushkeyRecordings",
                "hasPresentedConsentAlertRecordings",
                "markConsentAlertPresentedRecordings",
                "reconcilePushkeyIfNeededRecordings",
                "reconcileAllPushkeysIfNeededRecordings",
            ]
        }
    }
    func recordedData() throws -> CodableMock {
        return try CodableMock(
            "PushNotificationRegistrationService",
            Self.mocks
        )
    }
}


#endif
