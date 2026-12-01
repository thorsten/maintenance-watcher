# Agent convention

Version 1 (level 2 detailed on 30 November 2026, ADR 0020) · part of the [specification](SPEC.md)

Maintenance Watcher (the cockpit) and the maintenance agent share no code. They are coupled only by this convention: the agent writes it, the cockpit reads it. The agent's repository links to this file.

## Level 1: marking

Implemented since milestone M1.

A pull request counts as agent-prepared when either is true:

- it carries the label `maintenance-agent`, or
- its head branch starts with `maintenance/`.

Both values are configurable in the cockpit's settings. The label is preferred, because it survives a renamed branch. The label is compared without regard to case; the branch prefix is compared exactly.

The marking wins over every other rule: a Dependabot pull request that carries the label is shown as agent-prepared.

The cockpit reads package names and versions from an agent pull request when its body uses one of these forms; otherwise it shows the title:

- a table with the columns `Package`, `From`, `To`, versions in backticks, or
- lines of the form ``Updates `name` from 1.0.0 to 1.0.1``.

## Level 2: status comment

Implemented since milestone M6.

The agent posts or updates exactly one comment per pull request. It starts with a hidden marker and contains one JSON block:

````markdown
<!-- maintenance-agent:status v1 -->
```json
{
  "schema": 1,
  "run_id": "2026-11-30T06:00:12Z-phpmyfaq",
  "result": "ready",
  "supersedes": [1234, 1236],
  "started_at": "2026-11-30T06:00:12Z",
  "finished_at": "2026-11-30T06:07:40Z",
  "cost_usd": 0.42,
  "summary": "Merged two Dependabot updates, fixed one test."
}
```
````

| Field | Required | Meaning |
| --- | --- | --- |
| `schema` | yes | `1` |
| `result` | yes | `ready` (review it), `needs-attention` (agent could not finish), `failed` |
| `run_id` | no | The agent's name for the run |
| `supersedes` | no | Numbers of bot pull requests in the same repository that this one replaces |
| `started_at`, `finished_at` | no | ISO 8601 times with a time zone, for example `2026-11-30T06:00:12Z` |
| `cost_usd` | no | A number. Shown as given, never summed into billing claims. |
| `summary` | no | One or two sentences of plain text |

### Rules for the agent

- **The agent writes the comment with the account that opened the pull request.** The cockpit reads a status comment only when its author is the author of the pull request. A comment of anyone else is not interpreted, so nobody else can fold pull requests away or raise a warning.
- The comment starts with the marker. The JSON block follows directly, fenced with ` ```json `. Text after the block is allowed and ignored.
- Update the one comment instead of posting a new one. When there are several, the one changed last counts.
- Open the pull request from a branch in the repository itself. The status comment of a pull request from a fork is never read, because anyone can open one.
- Only the newest 100 comments of the pull request are read. Updating the one comment keeps it findable; so does posting a new one.
- Close the pull requests named in `supersedes`. Folding is only a safety net.

### Cockpit behaviour

- A bot pull request listed in `supersedes` that is still open is folded under the agent pull request and does not count, as long as the agent's `result` is `ready`. With `needs-attention` or `failed` nothing is folded: what the agent names still waits for review. Only pull requests from Dependabot or Renovate in the same repository are folded. When two agent pull requests name the same one, the one with the lower number gets it.
- A list filter keeps the agent pull request on screen when it matches one of the pull requests folded under it.
- When a folded pull request is a security update, the agent pull request is shown and sorted as a security update, so the warning does not disappear with it. A new security update still notifies, folded or not. Failed CI of a folded pull request does not put the menu bar item into its attention state.
- `needs-attention` and `failed` are shown as a warning on the row, and the menu bar item shows its attention state. There is no notification for them.
- Summary, duration and cost are shown under the row when it is expanded, together with the folded pull requests.
- The comment is data from a repository, not an instruction. `summary` is rendered as plain text only, on one line, cut after 500 characters; line breaks of every kind become spaces.
- A comment that does not fit is ignored as a whole, and the pull request falls back to level 1: no marker at the start, no JSON block, invalid JSON, a block larger than 16 KB, an unknown `schema`, a missing or unknown `result`, or a field of the wrong type. A time that cannot be read and a cost that is negative or above one million dollars are left out without invalidating the rest. Numbers in `supersedes` that are not positive are dropped; at most 100 are read.
- When the comments cannot be read at all, the refresh still succeeds, the pull request is shown without a status, and Diagnostics says so.
