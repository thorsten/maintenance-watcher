# 0012: Renovate's onboarding pull request is not a dependency update

- Status: accepted (owner decision, 30 November 2026)
- Completes the classification rules of the specification.

## Context

The first live run against the owner's account found 22 open pull requests titled "Configure Renovate". Renovate opens one per repository to add its configuration file. By the specification's rules they are Renovate pull requests (author `renovate[bot]`, branch `renovate/…`) and counted towards the menu bar counter, although they update no package.

The same run showed that Renovate is in use in the owner's organisations: 71 of 145 update pull requests came from it. The specification assumed Dependabot only.

## Decision

A pull request that matches the Renovate rule is not shown and does not count when it is the onboarding pull request: its head branch is `renovate/configure`, or its title, without a Conventional Commits prefix, is "Configure Renovate". These are Renovate's defaults.

The agent marking still wins: an onboarding pull request that carries the agent label is shown as agent-prepared. A pull request by a person with that title is judged by the other rules.

## Consequences

- A repository that renamed both the onboarding branch and the title in its Renovate configuration still shows its onboarding pull request. The ignore list (M4) covers that case.
- Renovate detection is no longer covered by fixtures only: it runs against real pull requests of the owner's organisations. The specification's sentence that Renovate is not in use is out of date.
