# 0018: The site shows the current version and copies the install command

- Status: accepted (owner request, 30 November 2026)
- Changes ADR 0017: the site has one script again.

## Context

The owner asked for two things on the site: the current version, and a way to copy the Homebrew command. The site is static and, since ADR 0017, had no JavaScript. Writing to the clipboard needs a script.

## Decision

- **Version.** `site/index.html` carries the placeholder `@VERSION@`. `scripts/build-site.sh` replaces it at deploy time with the version of the latest GitHub release; pre-releases do not count. When the release cannot be asked for (a local build without a token), it takes the version from `project.yml`. The build fails when neither gives a version of the form `1.2.3`. Nothing is fetched in the visitor's browser.
- **Copy button.** `site/copy.js` is the site's only script. The button is hidden in the markup and the script shows it, so without JavaScript or without clipboard access there is no button that does nothing; the command stays selectable. The result is announced to screen readers through a status element.
- The content security policy allows scripts from the site itself (`script-src 'self'`) and nothing else: no inline script, no other host.

## Consequences

- The Release workflow starts the Pages workflow after a release, so the page shows a new version within about a minute.
- The script reads and stores nothing; the statements in the legal notice (no cookies, no storage, no third-party requests) still hold.
