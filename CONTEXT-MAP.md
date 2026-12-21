# Context Map

Bounded contexts of the E-Rezept iOS app (FdV). Contexts are business domains, not SPM targets — one context usually spans a domain module, eRpApp screens, and storage. Glossaries live under `doc/contexts/`; contexts without a linked file have no resolved glossary yet and get one lazily.

## Contexts

- [Core](./doc/contexts/core/CONTEXT.md) — shared kernel: actors and central entities (FdV, Fachdienst, insured person, Profile, Prescription)
- Prescriptions — fetching, storing and managing electronic prescriptions and their workflow states (glossary pending)
- Pharmacy & Redeeming — pharmacy search and redeeming prescriptions via Fachdienst or AVS (glossary pending)
- Identity & Authentication — IDP login, eGK/NFC card wall, biometric pairing, VAU/TrustStore transport trust (glossary pending)
- Profiles & Settings — local profiles, per-profile sessions and tokens, app settings (glossary pending)
- [Push Notifications](./doc/contexts/push-notifications/CONTEXT.md) — encrypted Fachdienst pushes: pusher registration, channels, key material, display
- Charge Items (PKV) — billing artifacts for privately insured persons (glossary pending)
- Communications — messages between insured person and pharmacies, shipment info (glossary pending)
- EU Prescriptions — cross-border dispensing of prescriptions in other EU countries (glossary pending)

## Relationships

- **Identity & Authentication → all Fachdienst-facing contexts**: provides the authenticated session (IDP token, VAU channel) every Fachdienst call runs over
- **Profiles & Settings → Push Notifications**: profile deletion triggers pusher deregistration (or a local purge when logged out); pusher registrations and key material are per-profile
- **Push Notifications → Prescriptions / Communications / Charge Items**: channels announce events of those contexts; banners group by the prescription's TaskId
- **Prescriptions ↔ Pharmacy & Redeeming**: redeeming consumes prescriptions; dispensing updates their workflow state
- **Prescriptions → Charge Items (PKV)**: dispensed prescriptions produce chargeable items for privately insured persons
- **Pharmacy & Redeeming ↔ Communications**: redeeming and pickup are negotiated via messages with the pharmacy
- **EU Prescriptions → Prescriptions / Pharmacy & Redeeming**: cross-border variant reusing prescription data and redeem flows
- **Core ← everyone**: shared language; contexts refine, never redefine, Core terms
