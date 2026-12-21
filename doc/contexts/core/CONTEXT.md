# Core

Shared kernel of the E-Rezept app: the actors and central entities every other context speaks about. Mirrors the role of the `eRpKit` module in code.

## Language

**FdV**:
Frontend des Versicherten — the insured person's own app; this app.
_Avoid_: client app, patient app

**Fachdienst**:
The central E-Rezept backend service the app talks to (through the VAU-encrypted channel).
_Avoid_: backend, server, FD service (FD as shorthand is fine)

**Insured person**:
The human using the app, identified towards the Fachdienst by their KVNR.
_Avoid_: user (ambiguous with Profile), patient

**KVNR**:
Krankenversichertennummer — the lifelong health-insurance number identifying an insured person.

**Profile**:
A locally created identity in the app representing one insured person, holding that person's authentication state and data. Several profiles can exist on one device; deleting one is definitive.
_Avoid_: account, user

**Prescription**:
An electronic prescription and its workflow state at the Fachdienst (`ErxTask` in code, identified by a TaskId).
_Avoid_: recipe, task (outside code)
