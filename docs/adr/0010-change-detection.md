# 0010: Change detection for notifications

- Status: accepted (CI rules: owner decisions, 30 November 2026)

## Context

F9 asks for three notifications, each once, also across a restart, and none on the first refresh after installation. The specification leaves open what "CI changed to failed" means for a pull request that is new, or that fails a second time.

## Decision

`ChangeDetector.detect` is a pure function of the current visible list and a `NotificationLedger`. It returns the events and the next ledger. The app stores the ledger and passes it back in; that is what makes a restart silent.

- The ledger holds, per open pull request: identity, last seen CI status, and whether it was already seen as a security update and as agent-prepared. No titles, no bodies.
- **First refresh**: an unprimed ledger records everything and reports nothing.
- **Security update**: reported when a pull request is a security update and was not seen as one before. That covers a new pull request and a known one that an alert is linked to later.
- **Agent-prepared**: the same rule for the agent marking.
- **CI failed**: reported when a known pull request changes to failing from any other status. Every such change reports again: red, green, red gives two notifications. A pull request that is already red when it is first seen reports nothing.
- **One event per pull request per refresh.** When several kinds apply at once, the order is security, CI failed, agent-prepared. The others are recorded as seen and are not reported later.
- **Switched-off kinds** are recorded as seen too, so switching a kind on later reports nothing old.
- Pull requests that are no longer open leave the ledger.
- The detector must only be called after a successful refresh. A failed refresh keeps the previous list and the previous ledger.

## Consequences

- A pull request that disappears from the list and comes back (for example after its owner was switched off and on in the settings) is new again and can report a second time.
- Storing the ledger, its `schema_version` and the system notifications themselves are M4.
