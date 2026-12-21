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

import Foundation

/// Shared, fixed timestamps for Tile snapshot test fixtures.
///
/// Snapshot tests must never derive their timestamps from `Date()`/`Date().addingTimeInterval(...)`: tiles render
/// timestamps using formatters that fall back to relative phrasing (e.g. "15 minutes ago") for dates close to now,
/// which makes the rendered text — and therefore the recorded snapshot — depend on the exact moment the test runs.
/// Using a fixed date safely in the past keeps the rendered text, and the snapshot, stable across runs.
enum TileFixtureDate {
    /// A fixed reference timestamp, several days in the past relative to any conceivable test run.
    static let timestamp = Date(timeIntervalSince1970: 1_704_207_000)

    /// A second fixed timestamp, distinct from ``timestamp``, for fixtures that need more than one point in time.
    static let laterTimestamp = Date(timeIntervalSince1970: 1_704_210_480)
}
