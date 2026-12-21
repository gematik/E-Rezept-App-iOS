# Push Notifications

Encrypted push notifications from the Fachdienst about prescription and message events: device registration, channel subscriptions, key management, and decryption/display in the notification service extension.

## Language

**Pusher**:
A device registration for push notifications at the Fachdienst, identified by (user, app_id, pushkey).
_Avoid_: subscription, device token record

**Channel**:
A Fachdienst event category (e.g. `erp.task.activate`) an insured person can subscribe a pusher to. A user-facing toggle may map to several channels.

**Deregistration**:
Deleting the pusher at the Fachdienst *and* purging local key material and the registration record. Requires the user to be authenticatable.
_Avoid_: unsubscribe, unregister (ambiguous about scope)

**Local purge**:
Deleting only the locally stored crypto key material and registration record, without any Fachdienst call. The fallback when no authentication is possible (e.g. profile deletion while logged out).

**Orphaned pusher**:
A pusher that remains registered at the Fachdienst after a local purge. Its pushes can no longer be decrypted on this device; it is removable via the registered-devices list from another device. The inverse of a stale registration.

**Stale registration**:
A local registration record whose pusher no longer exists at the Fachdienst — deleted from another device, or dropped by the Fachdienst after the push gateway reported the pushkey as rejected. The inverse of an orphaned pusher.
_Avoid_: dangling registration, ghost pusher

**Key material**:
The per-profile, per-keyIdentifier derived key generations stored in the shared keychain, used by the notification service extension to decrypt pushes.

**Silent fallback banner**:
The generic banner without sound shown when a push cannot be decrypted because key material is missing. Distinct from the audible error banner used for other decryption failures; full suppression requires Apple's notification-filtering entitlement.
