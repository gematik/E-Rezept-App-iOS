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

import Dependencies
import FeatureHelpers
import Foundation
import OSLog
import UserNotifications

extension SceneDelegate {
    class LocalNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
        init(router: Routing) {
            self.router = router
        }

        /// Dependencies framework is not setup for routing here!
        var router: Routing

        @MainActor
        func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
            // swiftlint:disable force_unwrapping
            if let medicationReminderEntriesUUIDs = response.notification.request.content
                .userInfo["entries"] as? [String] {
                let medicationReminderEntries = medicationReminderEntriesUUIDs.map { UUID(uuidString: $0)! }
                await router.routeTo(.mainScreen(.medicationReminder(medicationReminderEntries)))
            }
            // swiftlint:enable force_unwrapping
        }

        func userNotificationCenter(
            _: UNUserNotificationCenter,
            openSettingsFor _: UNNotification?
        ) {
            print("OPEN SETTINGS")
        }

        func userNotificationCenter(
            _: UNUserNotificationCenter,
            willPresent notification: UNNotification,
            withCompletionHandler completionHandler:
            @escaping (UNNotificationPresentationOptions) -> Void
        ) {
            // Confirms the delegate is consulted for foreground delivery; absence of this line for an
            // arriving notification means it was not registered at delivery time.
            Logger.eRpApp.debug(
                "willPresent notification \(notification.request.identifier, privacy: .public)"
            )
            completionHandler(Self.presentationOptions)
        }

        /// Presentation options used while the app is in the foreground. `.banner` alone shows the
        /// notification but drops it afterwards and stays silent; `.list` keeps it in Notification
        /// Center and `.sound` makes it audible. Applies to every notification type (Fachdienst
        /// pushes and local medication reminders alike).
        static let presentationOptions: UNNotificationPresentationOptions = [.banner, .list, .sound]
    }
}
