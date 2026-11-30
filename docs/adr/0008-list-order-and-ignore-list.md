# 0008: Order of repository groups, and what the ignore list hides

- Status: accepted (group order: owner decision, 30 November 2026)

## Context

F4 fixes the order within a repository group but not the order of the groups. F10 says a repository or a single package can be hidden, but not what happens to a grouped update that contains an ignored package.

## Decision

- **Within a group** (F4): security first, then agent-prepared, then CI green, then oldest first. "CI green" means passing; pending, failing and missing CI rank equally behind it. Pull requests that are equal on every rule are ordered by repository name and number, so the order never depends on the order of the API response.
- **Between groups**: a group is ranked by its first pull request, with the same rules. The most urgent repository comes first; equal groups are ordered by name. The order can change between refreshes.
- **Ignore list**: a pull request is hidden when its repository is ignored, or when every package it updates is ignored. A grouped update with at least one package that is not ignored stays visible and counts. A pull request without parsed packages is never hidden by a package rule. Repository names are compared without regard to case, package names exactly.
- Hidden pull requests do not count (F5), are not shown and raise no notification.

## Consequences

- Supersede folding (bot pull requests replaced by an agent pull request) is not part of this: it needs level 2 of the agent convention and stays in M6.
- Un-hiding a repository makes its pull requests new to the change detection (ADR 0010); a security update among them notifies then.
