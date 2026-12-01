# 0015: Settings, credentials, notifications, localisation and diagnostics

- Status: accepted
- The account settings, the keychain layout and the settings schema are changed by ADR 0021.
- Settings is a window of its own with Save and Cancel instead of a panel with Done: ADR 0023.

## Context

M4 adds settings, the own token, notifications, launch at login, diagnostics and the German interface. The specification fixes what must exist; these are the choices it leaves open.

## Decision

**Settings file**

- `settings.json` lives in `~/Library/Application Support/<bundle identifier>/` with snake_case keys and `schema_version` 1. Sections: `account`, `scope`, `refresh`, `notifications`, `agent`, `general`, `filters`.
- Writing merges into the file that is there, so unknown keys survive, also inside a section. Reading is forgiving: a missing key or a value this version does not know gets its default.
- A file that is not a JSON object is "unreadable": the app runs on defaults, shows one line and writes nothing. A file with a higher `schema_version` is used as far as it is understood and never written. A file with a lower or missing version is copied to `settings.backup-v<N>.json` and then written in the current schema.
- Settings are edited in a draft and applied with Done. Typing a host does not start a refresh per keystroke. The filter and the ignore actions of the list apply at once.

**Credentials**

- Two sources: "GitHub CLI, then own token" (default) and "own token only". The own token is one generic password per host in the login keychain. It is never part of the settings, the draft, a log or an error, and the interface never shows it again after saving.
- Tests use an in-memory store. No test touches the real keychain, login items, notification centre or the real `gh`.

**Filter and ignore list**

- A filter narrows the list on screen. It changes neither the menu bar counter (F5 defines it without a filter) nor the attention state nor notifications. The header says how many of the visible pull requests are shown.
- The text filter matches repository and package names, not titles.
- "Ignore Package" is offered in the row menu only for a single-package update, because a grouped update stays visible until every package in it is ignored (ADR 0008).

**Notifications**

- The ledger of ADR 0010 is stored as `notifications.json` next to the settings. A missing or corrupt ledger starts fresh, which means one silent refresh.
- macOS is asked for permission when the first notification is due, not at launch.
- Title: the kind. Body: repository and package, as plain text. A click opens the pull request through the link policy; a pull request whose link the policy rejects is not notified at all.

**Localisation**

- Every text has a key in `L10n`; `en.lproj` and `de.lproj` hold the wording. A test fails when a key is missing in a language or the arguments differ.
- The language can be System, English or German and changes without a restart, because texts are looked up in the chosen language's bundle instead of the one the system picked at launch.
- Counts are worded without plural forms ("Open updates: 3"). Messages that come from the hosting platform are shown as they came.

**Diagnostics and log**

- The checks of the specification, plus security alerts, token permissions, partial errors and the settings file. Running them performs one read-only refresh.
- Adapters report through the platform-neutral `RefreshDiagnostics` in the core, so the app needs no GitHub knowledge.
- Names of owners and repositories, and the text of an unexpected error, appear only with the opt-in.
- The log can only record a fixed set of events with numbers (`LogEvent`); there is no way to log free text. The file rotates at 512 KB and keeps two older files.

**Other**

- The theme sets the app's appearance; System follows macOS.
- Launch at login uses `SMAppService`. The system is the truth: when it refuses, the switch goes back and a line says so.
- Requests use an ephemeral `URLSession`, so the system keeps no HTTP cache and no cookies on disk. The only stored list is the app's own cache file.
- Mock mode uses none of this: no settings file, keychain, cache, ledger or log.

## Consequences

- The keychain store, system notifications, `SMAppService` and the theme switch are not covered by automated tests. They are on the manual checklist.
- An ad hoc signed build is a different app for the keychain after every rebuild, and macOS may refuse to register it as a login item. Both go away with Developer ID signing in M5.
- "Check for Updates…" and the update-check switch of the General group arrived with Sparkle in M5 (ADR 0016).
- The owners list in Settings is loaded on demand with one request; it is not cached.
