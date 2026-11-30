# 0006: M0 ships a minimal counter and grouping

- Status: accepted

## Context

M0 must show "a counter and a popover from mock data". The specification places the counter and sorting logic in M1, and forbids business logic in the app target.

## Decision

M0 adds the smallest core logic that the scaffold needs, with tests, instead of putting it in the app:

- `ReviewCounter`: counts pull requests that are not draft and not approved by the owner (F5).
- `RepositoryGroup.grouping`: groups by repository in the order of first appearance.

The domain model follows the specification field by field. `AgentInfo` holds only the optional `result` of the agent convention; M6 extends it.

## Consequences

- M1 extends both: the counter gets the ignore list and superseded pull requests (F10), the grouping gets the sort order of F4.
- Classification, parsing, update type calculation, sorting and change detection are untouched and remain M1.
