# OS deprecation notice: persistent banner + once-per-app-version modal

**Status:** accepted

We need to warn insured persons still on an unsupported-soon iOS version (currently: below iOS 18) without nagging them every single launch, while still making sure they can't miss it and can always get back to the explanation. We reuse and repoint the existing iOS-16 deprecation banner/modal infrastructure at this new threshold rather than building parallel components.

Two components with deliberately different persistence rules:

- **Banner** (`OSDeprecationBannerView`): shown on every `MainView` render while `ProcessInfo().operatingSystemVersion.majorVersion < 18` holds. No dismiss, no persisted state — it simply reflects current OS version every launch.
- **Modal** (`OSDeprecationView`/`OSDeprecationDomain`): auto-presented once per *app version* — the first launch of a new app version while the OS-version condition holds pops it automatically, mirroring the existing `onboardingVersion` persistence pattern in `UserDataStore`. Subsequent launches of the same app version only show the banner; tapping the banner always reopens the modal on demand, regardless of the persisted "seen" state.

This asymmetry (banner: stateless every-launch; modal: persisted once-per-app-version) is intentional — a future reader could otherwise "fix" one to match the other. If both `DeviceSecurityDomain`'s and the OS-deprecation modal's destinations are due on the same launch, device security wins the single `MainDomain.State.destination` slot; the OS-deprecation modal is skipped that launch and gets another chance on the next app-version bump or banner tap, since it isn't a security-blocking concern.
