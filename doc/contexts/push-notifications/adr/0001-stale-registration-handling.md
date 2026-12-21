# A device whose pusher vanished does not silently re-register

A pusher can disappear from the Fachdienst without this device knowing: the insured person deletes it
from another device (A_27665), or the Fachdienst drops it after the push gateway reports the pushkey as
rejected. The local registration record then points at nothing, and every channel call fails.

When we detect this, we **purge the local record and its key material and leave push off**, rather than
re-registering automatically. Silent re-registration would undo a deletion the user deliberately
performed from their other device, and in the rejected-pushkey case it would re-register a token the
push provider has already refused. The user re-enables push with a toggle, which takes the normal
registration path.

## Considered options

Detection could have been **proactive** — extend `reconcilePushkeyIfNeeded` with a `GET /pushers/v1`
membership check at app start and on entering the push settings screen. We chose **reactive** detection
instead: the Fachdienst answers 404 on `/channels/v1/{pushkey}` when the pusher is gone, and the push
settings screen already makes that call on entry. The proactive variant costs an extra VAU round trip
per registered profile to learn what the existing call already reports.

## Consequences

- Detection only happens where channel calls happen. A vanished pusher is not noticed until the user
  opens push settings; until then the app believes it is registered and simply receives nothing.
- We match on the 404 status alone. The Fachdienst currently returns `errorCode: malformedRequest` with
  it, while the API spec (`erp_fd_push_notifications.yaml`) specifies `notFound` — matching on the
  `errorCode` would break when the Fachdienst is corrected.
- Only that 404 purges local state. Any other failure is treated as transient, so a network blip cannot
  deregister a working device.

## Follow-up when the Fachdienst corrects the errorCode

Tracked against `api-erp` branch `push-notifications-errorcods-description`,
which documents `404 | notFound | "No push registration found"` for `GET`
and `POST /channels/v1/{pushkey}`. As of this writing the branch is unmerged and DEV still answers that
404 with `errorCode: malformedRequest`.

**No code change is required when it merges.** `PushNotificationRegistrationService.isStaleRegistration`
matches the HTTP status only, so a corrected `errorCode` is transparent to us. Concretely:

- **Do** drop the "currently returns `malformedRequest`" caveat from the Consequences section above and
  from the doc comment on `isStaleRegistration` once DEV actually sends `notFound` — verify against a
  live log, not against the merged spec, since spec and implementation moved separately here.
- **Consider, do not assume:** additionally requiring `errorCode == "notFound"` would stop an unrelated
  404 (a routing or deploy fault) from purging a working registration. It costs decoding the error body,
  which `PushAPIOperation` currently discards. Only worth doing if such a 404 is ever actually observed.
- **Deliberately unhandled:** the same branch adds `500 internalServerError` to every push endpoint and
  `400 invalidParameter` / `missingParameter` to `/pushers/v1/set`. Both fall into our "any other error
  is transient" path, which is the correct behaviour — a 500 must not deregister the device, and a
  malformed registration simply leaves the toggle off. No work needed.
