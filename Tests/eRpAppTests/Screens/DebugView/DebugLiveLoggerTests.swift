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

@testable import eRpFeatures
import HTTPClient
import Nimble
import XCTest

final class DebugLiveLoggerTests: XCTestCase {
    private let maskedValue = "<secret value>"

    override func setUp() {
        super.setUp()
        DebugLiveLogger.shared.requests = []
        DebugLiveLogger.shared.isLoggingEnabled = true
    }

    override func tearDown() {
        DebugLiveLogger.shared.requests = []
        DebugLiveLogger.shared.isLoggingEnabled = false
        super.tearDown()
    }

    func testSensitiveRequestHeadersAreMaskedAndOthersUntouched() throws {
        var request = try URLRequest(url: XCTUnwrap(URL(string: "https://example.com")))
        request.setValue("Bearer secret-token", forHTTPHeaderField: "Authorization")
        request.setValue("api-secret", forHTTPHeaderField: "X-Api-Key")
        request.setValue("session=abc", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let response: HTTPResponse = try (
            data: Data(),
            response: XCTUnwrap(try HTTPURLResponse(
                url: XCTUnwrap(URL(string: "https://example.com")),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Set-Cookie": "session=xyz", "Content-Type": "application/json"]
            )),
            status: .ok
        )

        DebugLiveLogger.shared.log(request: request, sentAt: Date(), response: response, receivedAt: Date())

        let log = try XCTUnwrap(DebugLiveLogger.shared.requests.first)

        expect(log.requestHeader["Authorization"]) == maskedValue
        expect(log.requestHeader["X-Api-Key"]) == maskedValue
        expect(log.requestHeader["Cookie"]) == maskedValue
        expect(log.requestHeader["Content-Type"]) == "application/json"

        expect(log.responseHeader["Set-Cookie"] as? String) == maskedValue
        expect(log.responseHeader["Content-Type"] as? String) == "application/json"
    }

    func testHeaderMatchingIsCaseInsensitive() throws {
        var request = try URLRequest(url: XCTUnwrap(URL(string: "https://example.com")))
        request.setValue("Bearer secret-token", forHTTPHeaderField: "authorization")

        DebugLiveLogger.shared.log(request: request, sentAt: Date(), response: nil, receivedAt: Date())

        let log = try XCTUnwrap(DebugLiveLogger.shared.requests.first)
        let value = log.requestHeader.first { $0.key.caseInsensitiveCompare("authorization") == .orderedSame }?.value

        expect(value) == maskedValue
    }
}
