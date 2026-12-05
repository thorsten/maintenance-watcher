# 0029: Nothing is lost or cut off without a word: the account list, long lists, error texts

- Status: accepted (owner decision, 5 December 2026; written by a coding agent after a code review on 3 December 2026)
- Completes the specification's rule "Unknown keys are preserved on write" and ADR 0015 and 0021 (settings file).

## Context

1. **A save could lose account entries.** Writing merged the known keys into the file, but replaced a list as a whole. Reading leaves out an entry of `accounts` that has no id, repeats an id or an identity, or is no object. The next save wrote the list without it. Keys inside an account entry that this version does not know were lost the same way. Nothing said so.
2. **A list could be cut off unnoticed.** The GitLab adapter stops after 100 pages of projects and of a project's merge requests. GitHub ends a search at 1,000 results and does not say that more exists. In both cases the app showed a shorter list as if it were complete. The Azure DevOps adapter already named a project that reached its bound.
3. **An unexpected error was shown as the adapter wrote it**, in English, although every text the app shows has a wording in both languages.
4. **Replacing a token deleted the old one first.** When the keychain then refused the new one, the account had no token.

## Decision

### The account list is merged entry by entry

On a save, an account keeps the keys its entry in the file holds and this version does not know, also inside its `scope`. An entry that was left out when the file was read stays in the file as it is, after the accounts. An entry that was read and is no longer among the accounts was removed by the owner and goes.

Reading counts the entries it left out. The count is no problem that stops a save. The log records it (`settings file has account entries left out count=…`, the number only), and the "Settings file" line of Diagnostics fails with a text that says how many entries the app cannot use and that they stay in the file.

### A list that was cut off says so

A refresh adds a partial error, which Diagnostics shows:

- GitLab: the account has more than 100 pages of projects; a project has more than 100 pages of merge requests (the project is named).
- GitHub: a search returned 1,000 results or ended at the page bound. The message names no owner. A search with exactly 1,000 results gets the message too; the app cannot tell the two apart without asking for more.

### An unexpected error is a sentence in the app's language

`error.unexpected.detail`: "Unexpected answer from the hosting platform: …" / "Unerwartete Antwort der Hosting-Plattform: …", with what the adapter or the platform said after the colon, as plain text. Without a detail the sentence stands alone (`error.unexpected`). The detail stays as it came: a server's message has no translation, and the adapters' own details are few and technical (an HTTP status, an answer that could not be read).

### A stored token is changed in place

`SecItemUpdate`, and `SecItemAdd` only when no entry exists. A token the keychain refuses leaves the stored one as it was.

## Consequences

- An entry without an id stays in `settings.json` until the owner removes it or gives it an id. The app never uses it.
- The order inside `accounts` changes on a save when the file held unusable entries between usable ones: the accounts come first.
- Diagnostics without "include names" hides the lines of partial errors, as before; the count is shown.
- The keychain change has no automated test: no test touches the real keychain. It needs the manual checklist.

## Evidence

- `SettingsStoreAccountTests`, `SettingsStoreTests.defaults`, `AppControllerTests.ignoredEntries`, `DiagnosticsTests.ignoredEntries`, `FileLoggerTests.events`.
- `FailureTests` of the GitLab adapter (`projectsPageBound`, `mergeRequestPageBound`), `SearchLimitTests` of the GitHub adapter.
- `ErrorMessageTests`.
