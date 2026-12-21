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

#if DEBUG

import Dependencies
import Foundation

protocol SmartMock {
    func recordedData() throws -> CodableMock
}

protocol VerifiableMock: Codable {
    static var expectedKeys: Set<String> { get }
}

struct CodableMock: Codable {
    let jsonData: Data
    let name: String

    init(_ name: String, _ mock: some Codable) throws {
        self.name = name
        jsonData = try JSONEncoder().encode(mock)
    }
}

struct SmartMockState: DependencyKey {
    private static var _step: Int = 0

    var step: Int {
        Self._step
    }

    func setStep(_ step: Int) {
        Self._step = step
    }

    private static var _loginStatus = true

    var loginStatus: Bool {
        Self._loginStatus
    }

    func setLoginStatus(_ loginStatus: Bool) {
        Self._loginStatus = loginStatus
    }

    static let liveValue = Self()
    static let testValue = Self()
}

extension DependencyValues {
    var smartMockState: SmartMockState {
        get { self[SmartMockState.self] }
        set { self[SmartMockState.self] = newValue }
    }
}

/// Helper Class used by generated SmartMocks
enum MockAnswer<T: Codable>: Codable {
    case none
    case delegate
    case repeated(T)
    case queue([T])
    case steps([T])

    mutating func next() -> T? {
        @Dependency(\.smartMockState) var smartMockState

        switch self {
        case .none:
            return nil
        case let .repeated(value):
            return value
        case let .queue(queue):
            let result = queue.first
            self = .queue(Array(queue.dropFirst(1)))
            return result
        case let .steps(steps):
            if smartMockState.step < steps.count {
                return steps[smartMockState.step]
            }
            return steps.first
        case .delegate:
            return nil
        }
    }

    mutating func record(_ element: T) {
        switch self {
        case var .queue(queue):
            queue.append(element)
            self = .queue(queue)
        default:
            self = .queue([element])
        }
    }

    enum CodingKeys: String, CodingKey {
        case type
        case payload
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none:
            try container.encode("none", forKey: .type)
        case .delegate:
            try container.encode("delegate", forKey: .type)
        case let .repeated(value):
            try container.encode("repeated", forKey: .type)
            try container.encode(value, forKey: .payload)
        case let .queue(values):
            try container.encode("queue", forKey: .type)
            try container.encode(values, forKey: .payload)
        case let .steps(values):
            try container.encode("steps", forKey: .type)
            try container.encode(values, forKey: .payload)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "none":
            self = .none
        case "delegate":
            self = .delegate
        case "repeated":
            let value = try container.decode(T.self, forKey: .payload)
            self = .repeated(value)
        case "queue":
            let values = try container.decode([T].self, forKey: .payload)
            self = .queue(values)
        case "steps":
            let values = try container.decode([T].self, forKey: .payload)
            self = .steps(values)
        default:
            throw Error.unkownType(type: type, path: decoder.codingPath.map(\.stringValue).joined(separator: "."))
        }
    }

    enum Error: Swift.Error, LocalizedError {
        case decodingError
        case unkownType(type: String, path: String)

        var errorDescription: String? {
            switch self {
            case .decodingError:
                return "Decoding Error"
            case let .unkownType(type, path):
                return "Unknown type '\(type)' at '\(path)'. " +
                    "Expeced one of 'none', 'delegate', 'repeated', 'queue', 'steps'"
            }
        }
    }
}

/// Error thrown by a SmartMock when a scenario configures a `MockAnswerVoid.failure` outcome.
enum SmartMockError: Swift.Error, LocalizedError, Equatable {
    case mocked(String)

    var errorDescription: String? {
        switch self {
        case let .mocked(message):
            return message
        }
    }
}

/// Counterpart of `MockAnswer` for closures returning `Void`.
///
/// `MockAnswer<T>` requires `T: Codable` and `Void` cannot conform to `Codable`, so a
/// `Void`-returning member has no value to mock. What *is* worth mocking for such a member is its
/// **outcome**: does the call succeed silently, or does it throw? `failure` is only surfaced by
/// closures declared `throws`; on a non-throwing closure it degenerates to `succeed`.
///
/// JSON shape mirrors `MockAnswer`:
/// ```json
/// { "type": "succeed" }
/// { "type": "failure", "payload": "Löschen fehlgeschlagen" }
/// { "type": "steps", "payload": [{ "type": "failure", "payload": "boom" }, { "type": "succeed" }] }
/// ```
enum MockAnswerVoid: Codable, Equatable {
    /// Call through to the wrapped (live) implementation.
    case delegate
    /// Swallow the call and return successfully without touching the wrapped implementation.
    case succeed
    /// Throw `SmartMockError.mocked(_:)` instead of calling the wrapped implementation.
    case failure(String)
    /// One outcome per call, consumed from the front.
    case queue([MockAnswerVoid])
    /// Outcome selected by the current scenario step (see `UITestBridgeMessage.scenarioStep`).
    case steps([MockAnswerVoid])

    /// Returns the outcome to apply, or `nil` to delegate to the wrapped implementation.
    mutating func next() -> MockAnswerVoid? {
        @Dependency(\.smartMockState) var smartMockState

        switch self {
        case .delegate:
            return nil
        case .succeed, .failure:
            return self
        case let .queue(queue):
            let result = queue.first
            self = .queue(Array(queue.dropFirst(1)))
            return result
        case let .steps(steps):
            if smartMockState.step < steps.count {
                return steps[smartMockState.step]
            }
            return steps.first
        }
    }

    /// Records the outcome of a call that happened while recording mocks.
    ///
    /// Pass `.failure(_:)` when the wrapped implementation threw, so the replayed queue keeps the
    /// same length and the same success/failure sequence as the recording run.
    mutating func record(_ outcome: MockAnswerVoid = .succeed) {
        switch self {
        case var .queue(queue):
            queue.append(outcome)
            self = .queue(queue)
        default:
            self = .queue([outcome])
        }
    }

    enum CodingKeys: String, CodingKey {
        case type
        case payload
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .delegate:
            try container.encode("delegate", forKey: .type)
        case .succeed:
            try container.encode("succeed", forKey: .type)
        case let .failure(message):
            try container.encode("failure", forKey: .type)
            try container.encode(message, forKey: .payload)
        case let .queue(values):
            try container.encode("queue", forKey: .type)
            try container.encode(values, forKey: .payload)
        case let .steps(values):
            try container.encode("steps", forKey: .type)
            try container.encode(values, forKey: .payload)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "delegate":
            self = .delegate
        case "succeed":
            self = .succeed
        case "failure":
            self = try .failure(container.decodeIfPresent(String.self, forKey: .payload) ?? "mocked failure")
        case "queue":
            self = try .queue(container.decode([MockAnswerVoid].self, forKey: .payload))
        case "steps":
            self = try .steps(container.decode([MockAnswerVoid].self, forKey: .payload))
        default:
            throw Error.unkownType(type: type, path: decoder.codingPath.map(\.stringValue).joined(separator: "."))
        }
    }

    enum Error: Swift.Error, LocalizedError {
        case unkownType(type: String, path: String)

        var errorDescription: String? {
            switch self {
            case let .unkownType(type, path):
                return "Unknown type '\(type)' at '\(path)'. " +
                    "Expeced one of 'delegate', 'succeed', 'failure', 'queue', 'steps'"
            }
        }
    }
}

#endif
