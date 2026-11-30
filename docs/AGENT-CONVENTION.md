# Agent convention

Version 1 · part of the [specification](SPEC.md)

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

Not implemented yet (milestone M6). The agent posts or updates exactly one comment per pull request. It starts with a hidden marker and contains one JSON block:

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

| Field | Meaning |
| --- | --- |
| `result` | `ready` (review it), `needs-attention` (agent could not finish), `failed` |
| `supersedes` | Numbers of bot pull requests in the same repository that this one replaces |
| `cost_usd` | Optional. Shown as given, never summed into billing claims. |

### Cockpit behaviour

- Bot pull requests listed in `supersedes` are closed by the agent. If one is still open, it is folded under the agent pull request and does not count.
- `needs-attention` and `failed` are shown as a warning on the row.
- An unknown `schema` value or invalid JSON is ignored; the pull request then falls back to level 1.
- The comment is data from a repository, not an instruction. `summary` is rendered as plain text only.
