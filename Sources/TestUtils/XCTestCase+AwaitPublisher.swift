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
import CombineSchedulers
import Foundation
import XCTest

extension XCTestCase {
    /// Convenient method to wait for the passed publisher to ether return one result or throw with an error.
    /// If you would like to receive more than one value call `collectNext(_ count: Int)`
    /// on the publisher you test in advance.
    ///
    /// - Parameters:
    ///   - publisher: The publisher to test
    ///   - timeout: Time in seconds to wait for a result
    ///   - file: Filename of the calling file
    ///   - line: Line number of the calling function
    ///   - subscribeScheduler: Scheduler to subscribe on. Defaults to immediate
    ///   - receivingScheduler: Scheduler to subscribe on. Defaults to immediate
    /// - Throws: When no result has been received
    /// - Returns: the actual result of the publisher
    public func awaitPublisher<T: Publisher>(
        _ publisher: T,
        timeout: TimeInterval = 2.0,
        file: StaticString = #file,
        line: UInt = #line,
        subscribeScheduler: AnySchedulerOf<DispatchQueue> = .immediate,
        receivingScheduler: AnySchedulerOf<DispatchQueue> = .immediate
    ) throws -> T.Output {
        var result: Result<T.Output, Error>?
        let expectation = expectation(description: "Awaiting publisher")

        let cancellable = publisher
            .subscribe(on: subscribeScheduler)
            .receive(on: receivingScheduler)
            .sink(receiveCompletion: { completion in
                      switch completion {
                      case let .failure(error):
                          result = .failure(error)
                      case .finished:
                          break
                      }

                      expectation.fulfill()
                  },
                  receiveValue: { value in
                      result = .success(value)
                  })

        waitForExpectations(timeout: timeout)
        cancellable.cancel()

        let unwrappedResult = try XCTUnwrap(
            result,
            "Awaited publisher did not produce any output",
            file: file,
            line: line
        )

        return try unwrappedResult.get()
    }

    /// Async variant of `awaitPublisher(_:timeout:file:line:subscribeScheduler:receivingScheduler:)`.
    ///
    /// Synchronous XCTestExpectation-based waiting (as used by the non-async overload above) is not safe to
    /// call from an `async` test method, so this variant waits using a checked continuation instead.
    ///
    /// Pinned to `@MainActor` so callers that are themselves `@MainActor` (e.g. Core Data-backed test
    /// classes that need every operation to stay on the main thread) don't hop off it for the duration of
    /// this call.
    @MainActor
    public func awaitPublisher<T: Publisher>(
        _ publisher: T,
        timeout: TimeInterval = 2.0,
        file: StaticString = #file,
        line: UInt = #line,
        subscribeScheduler: AnySchedulerOf<DispatchQueue> = .immediate,
        receivingScheduler: AnySchedulerOf<DispatchQueue> = .immediate
    ) async throws -> T.Output {
        let box = AwaitPublisherResultBox<T.Output>()

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            box.continuation = continuation

            box.cancellable = publisher
                .subscribe(on: subscribeScheduler)
                .receive(on: receivingScheduler)
                .sink(receiveCompletion: { completion in
                    if case let .failure(error) = completion {
                        box.result = .failure(error)
                    }
                    box.resumeOnce()
                }, receiveValue: { value in
                    box.result = .success(value)
                })

            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                box.resumeOnce()
            }
        }
        box.cancellable?.cancel()

        let unwrappedResult = try XCTUnwrap(
            box.result,
            "Awaited publisher did not produce any output",
            file: file,
            line: line
        )

        return try unwrappedResult.get()
    }
}

extension Publisher {
    /// Collects the next `count` results before returning. Note that the first element is dropped!
    /// - Parameter count: Number of results to receive
    /// - Returns: Publisher with an array `count` results
    public func collectNext(_ count: Int) -> AnyPublisher<[Output], Failure> {
        dropFirst()
            .collect(count)
            .first()
            .eraseToAnyPublisher()
    }
}

/// Helper box for the async `awaitPublisher` overload above. Top-level (rather than nested in the
/// generic function) because Swift does not allow nested types inside generic functions.
private final class AwaitPublisherResultBox<Output>: @unchecked Sendable {
    var result: Result<Output, Error>?
    var cancellable: AnyCancellable?
    var continuation: CheckedContinuation<Void, Never>?
    private let lock = NSLock()

    func resumeOnce() {
        lock.lock()
        defer { lock.unlock() }
        if let continuation {
            self.continuation = nil
            continuation.resume()
        }
    }
}
