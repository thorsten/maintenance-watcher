// One case per text, so the file grows with the app; it cannot be split, as an enum's cases live in one place.
// swiftlint:disable file_length

/// Every text the app shows, by key. `en.lproj` and `de.lproj` hold the wording; a test fails when a key
/// is missing in either language.
enum L10n: String, CaseIterable, Sendable {
    /// Open updates: %d · To review: %d
    case headerSummary = "header.summary"
    /// %d of %d shown
    case headerShown = "header.shown"
    /// Last refresh %@
    case headerLastRefresh = "header.lastRefresh"
    /// List from %@
    case headerListFrom = "header.listFrom"
    /// Refreshing…
    case headerRefreshing = "header.refreshing"
    /// Not refreshed yet
    case headerNever = "header.never"
    /// just now
    case ageJustNow = "age.justNow"
    /// %d min ago
    case ageMinutes = "age.minutes"
    /// %d h ago
    case ageHours = "age.hours"
    /// %d d ago
    case ageDays = "age.days"
    /// Refresh
    case actionRefresh = "action.refresh"
    /// Quit
    case actionQuit = "action.quit"
    /// Quit Maintenance Watcher
    case actionQuitApp = "action.quitApp"
    /// Settings…
    case actionSettings = "action.settings"
    /// Filter
    case actionFilter = "action.filter"
    /// Save
    case actionSave = "action.save"
    /// Cancel
    case actionCancel = "action.cancel"
    /// Discard (the unsaved changes of Settings)
    case actionDiscard = "action.discard"
    /// GitHub's rate limit is low. Refreshing less often.
    case noteRateLimit = "note.rateLimit"
    /// No open dependency updates.
    case emptyNone = "empty.none"
    /// Loading…
    case emptyLoading = "empty.loading"
    /// No data yet.
    case emptyNoData = "empty.noData"
    /// No update matches the filter.
    case emptyFiltered = "empty.filtered"
    /// Mock data
    case footerMock = "footer.mock"
    /// %d packages
    case rowPackages = "row.packages"
    /// Open in Browser
    case rowOpen = "row.open"
    /// Copy Link
    case rowCopy = "row.copy"
    /// Ignore Repository
    case rowIgnoreRepository = "row.ignoreRepository"
    /// Ignore Package “%@”
    case rowIgnorePackage = "row.ignorePackage"
    /// Show packages
    case rowShowPackages = "row.showPackages"
    /// Hide packages
    case rowHidePackages = "row.hidePackages"
    /// Show details
    case rowShowDetails = "row.showDetails"
    /// Hide details
    case rowHideDetails = "row.hideDetails"
    /// needs attention
    case badgeAgentNeedsAttention = "badge.agentNeedsAttention"
    /// agent failed
    case badgeAgentFailed = "badge.agentFailed"
    /// Run: %@
    case agentRun = "agent.run"
    /// Cost as reported by the agent: %@
    case agentCost = "agent.cost"
    /// Replaced by this pull request, but still open (%d):
    case agentReplaces = "agent.replaces"
    /// %d s
    case durationSeconds = "duration.seconds"
    /// %d min
    case durationMinutes = "duration.minutes"
    /// %d h %d min
    case durationHours = "duration.hours"
    /// %@, %d open updates
    case groupCount = "group.count"
    /// security
    case badgeSecurity = "badge.security"
    /// draft
    case badgeDraft = "badge.draft"
    /// major
    case typeMajor = "type.major"
    /// minor
    case typeMinor = "type.minor"
    /// patch
    case typePatch = "type.patch"
    /// digest
    case typeDigest = "type.digest"
    /// unknown
    case typeUnknown = "type.unknown"
    /// Dependabot
    case originDependabot = "origin.dependabot"
    /// Renovate
    case originRenovate = "origin.renovate"
    /// Agent
    case originAgent = "origin.agent"
    /// Other
    case originUnknown = "origin.unknown"
    /// CI passing
    case ciPassing = "ci.passing"
    /// CI failing
    case ciFailing = "ci.failing"
    /// CI pending
    case ciPending = "ci.pending"
    /// No CI
    case ciNone = "ci.none"
    /// Not signed in. Run `gh auth login` in a terminal or add a token in Settings, then refresh.
    case errorAuth = "error.auth"
    /// No valid token. Save a token in Settings > Accounts, then refresh.
    case errorAuthToken = "error.auth.token"
    /// %@: %@ – list from %@
    case accountFailureListFrom = "account.failureListFrom"
    /// %@: %@ – no list yet
    case accountFailureNoList = "account.failureNoList"
    /// Rate limit reached. The next refresh waits for the reset.
    case errorRateLimited = "error.rateLimited"
    /// The hosting platform cannot be reached.
    case errorNetwork = "error.network"
    /// The hosting platform sent an unexpected answer.
    case errorUnexpected = "error.unexpected"
    /// Unexpected answer from the hosting platform: %@
    case errorUnexpectedDetail = "error.unexpected.detail"
    /// Maintenance Watcher
    case statusName = "status.name"
    /// %d to review
    case statusToReview = "status.toReview"
    /// needs attention
    case statusAttention = "status.attention"
    /// last refresh failed
    case statusError = "status.error"
    /// refreshing
    case statusRefreshing = "status.refreshing"
    /// Repository or package
    case filterText = "filter.text"
    /// Type
    case filterType = "filter.type"
    /// CI
    case filterCi = "filter.ci"
    /// Origin
    case filterOrigin = "filter.origin"
    /// Security only
    case filterSecurityOnly = "filter.securityOnly"
    /// Clear
    case filterClear = "filter.clear"
    /// Maintenance Watcher Settings (the title of the settings window)
    case settingsWindowTitle = "settings.window.title"
    /// Save the changes to the settings?
    case settingsUnsavedTitle = "settings.unsaved.title"
    /// If you do not save, your changes are lost.
    case settingsUnsavedText = "settings.unsaved.text"
    /// Scope
    case settingsScope = "settings.scope"
    /// Agent
    case settingsAgent = "settings.agent"
    /// General
    case settingsGeneral = "settings.general"
    /// Diagnostics
    case settingsDiagnostics = "settings.diagnostics"
    /// Refresh (the sidebar's name of the refresh pane)
    case settingsPaneRefresh = "settings.pane.refresh"
    /// Notifications (the sidebar's name of the notifications pane)
    case settingsPaneNotifications = "settings.pane.notifications"
    /// Connection
    case settingsGroupConnection = "settings.group.connection"
    /// Schedule
    case settingsGroupSchedule = "settings.group.schedule"
    /// Ignored
    case settingsGroupHidden = "settings.group.hidden"
    /// settings.json cannot be read. Changes are not saved until the file is fixed or removed.
    case settingsProblemUnreadable = "settings.problem.unreadable"
    /// settings.json was written by a newer version (schema %d). Changes are not saved.
    case settingsProblemNewer = "settings.problem.newer"
    /// settings.json holds %d account entries the app cannot use: without an id, or a duplicate. They stay in the file.
    case settingsEntriesIgnored = "settings.problem.entries_ignored"
    /// Platform
    case accountPlatform = "account.platform"
    /// GitHub
    case platformGitHub = "platform.github"
    /// GitLab
    case platformGitLab = "platform.gitlab"
    /// gitlab.example.com
    case accountHostPromptGitLab = "account.host.prompt.gitlab"
    /// A personal access token with the scope read_api. It can only read.
    case accountTokenHelpGitLab = "account.token.help.gitlab"
    /// Host
    case accountHost = "account.host"
    /// Credential source
    case accountSource = "account.source"
    /// GitHub CLI, then own token
    case accountSourceAutomatic = "account.source.automatic"
    /// Own token only
    case accountSourceToken = "account.source.token"
    /// Path to gh (optional)
    case accountGhPath = "account.ghPath"
    /// Own token
    case accountToken = "account.token"
    /// Save Token
    case accountTokenSave = "account.token.save"
    /// Save Token and Remove Token take effect at once, without Save.
    case accountTokenImmediate = "account.token.immediate"
    /// Paste a token (the placeholder of the empty token field)
    case accountTokenPrompt = "account.token.prompt"
    /// Remove Token
    case accountTokenRemove = "account.token.remove"
    /// Remove the stored token of %@?
    case accountTokenRemoveConfirm = "account.token.remove.confirm"
    /// A token is stored in the keychain.
    case accountTokenStored = "account.token.stored"
    /// No token is stored.
    case accountTokenNone = "account.token.none"
    /// The token could not be saved to the keychain.
    case accountTokenFailed = "account.token.failed"
    /// A fine-grained token needs read-only access to: Metadata, Pull requests, Commit statuses, Checks, Dependabo…
    case accountTokenPermissions = "account.token.permissions"
    /// Test Connection
    case accountTest = "account.test"
    /// Save the settings to test the changed connection.
    case accountTestNeedsSave = "account.test.needsSave"
    /// Connected as %@
    case accountTestOk = "account.test.ok"
    /// Connection failed: %@
    case accountTestFailed = "account.test.failed"
    /// This token can also write. A read-only token is sufficient.
    case accountWriteHint = "account.writeHint"
    /// Accounts
    case accountsTitle = "accounts.title"
    /// Add account
    case accountAdd = "account.add"
    /// Remove account
    case accountRemove = "account.remove"
    /// The last account cannot be removed.
    case accountRemoveLastOne = "account.remove.lastOne"
    /// Remove %@? Its token is deleted from the keychain.
    case accountRemoveConfirm = "account.remove.confirm"
    /// Login (optional)
    case accountLogin = "account.login"
    /// Only needed for a second account on the same host.
    case accountLoginHint = "account.login.hint"
    /// optional (the placeholder of the empty login field)
    case accountLoginPrompt = "account.login.prompt"
    /// This account exists already.
    case accountDuplicate = "account.duplicate"
    /// A login has letters, digits, hyphens and underscores only.
    case accountInvalidLogin = "account.invalidLogin"
    /// This is not a host name.
    case accountInvalidHost = "account.invalidHost"
    /// Enter the host name only, for example gitlab.example.com. A port or a path is not supported.
    case accountInvalidHostGitLab = "account.invalidHost.gitlab"
    /// Azure DevOps
    case platformAzureDevOps = "platform.azuredevops"
    /// Organisation
    case accountOrganization = "account.organization"
    /// contoso
    case accountOrganizationPrompt = "account.organization.prompt"
    /// Enter the organisation's name only, for example contoso. An address is not supported.
    case accountInvalidOrganization = "account.invalidOrganization"
    /// A personal access token for this organisation with the scope Code (Read) and nothing else.
    case accountTokenHelpAzureDevOps = "account.token.help.azuredevops"
    /// The stored token stays. If it is not valid for this organisation, enter a new one.
    case accountTokenOtherOrganization = "account.token.otherOrganization"
    /// Projects
    case scopeProjects = "scope.projects"
    /// Extra repositories (project/repository)
    case scopeExtraAzureDevOps = "scope.extra.azuredevops"
    /// Azure DevOps: organisation/project/repository.
    case ignoreHelpAzureDevOps = "ignore.help.azuredevops"
    /// The platform or host changed: save the settings, then enter the token again.
    case accountTokenNeeded = "account.tokenNeeded"
    /// This version cannot use an account of this platform. It is kept in the settings file.
    case accountUnknownPlatform = "account.unknownPlatform"
    /// Owners
    case scopeOwners = "scope.owners"
    /// Load Owners
    case scopeOwnersLoad = "scope.owners.load"
    /// Switch an owner off to leave its repositories out.
    case scopeOwnersHint = "scope.owners.hint"
    /// Extra repositories (owner/name, one per line)
    case scopeExtra = "scope.extra"
    /// Extra projects (full path such as group/subgroup/project, one per line)
    case scopeExtraGitLab = "scope.extra.gitlab"
    /// Ignored repositories (owner/name, one per line)
    case scopeIgnoredRepositories = "scope.ignoredRepositories"
    /// Ignored packages (one per line)
    case scopeIgnoredPackages = "scope.ignoredPackages"
    /// Include forks
    case scopeForks = "scope.forks"
    /// Include archived repositories
    case scopeArchived = "scope.archived"
    /// Interval
    case refreshInterval = "refresh.interval"
    /// %d min
    case refreshMinutes = "refresh.minutes"
    /// Refresh on wake
    case refreshOnWake = "refresh.onWake"
    /// Security updates
    case notifySecurity = "notify.security"
    /// CI failed
    case notifyCiFailed = "notify.ciFailed"
    /// Agent-prepared pull requests
    case notifyAgent = "notify.agent"
    /// Security update
    case notifyTitleSecurity = "notify.title.security"
    /// CI failed
    case notifyTitleCiFailed = "notify.title.ciFailed"
    /// Prepared by the agent
    case notifyTitleAgent = "notify.title.agent"
    /// Label
    case agentLabel = "agent.label"
    /// Branch prefix
    case agentBranchPrefix = "agent.branchPrefix"
    /// A pull request with this label, or on a branch with this prefix, counts as prepared by your maintenance…
    case agentExplanation = "agent.explanation"
    /// Language
    case generalLanguage = "general.language"
    /// System
    case generalLanguageSystem = "general.language.system"
    /// English
    case generalLanguageEn = "general.language.en"
    /// Deutsch
    case generalLanguageDe = "general.language.de"
    /// Appearance
    case generalTheme = "general.theme"
    /// System
    case generalThemeSystem = "general.theme.system"
    /// Light
    case generalThemeLight = "general.theme.light"
    /// Dark
    case generalThemeDark = "general.theme.dark"
    /// Launch at login
    case generalLaunchAtLogin = "general.launchAtLogin"
    /// Launch at login could not be changed. The app may need to be in the Applications folder.
    case generalLaunchAtLoginFailed = "general.launchAtLogin.failed"
    /// Log level
    case generalLogLevel = "general.logLevel"
    /// Errors only
    case generalLogLevelError = "general.logLevel.error"
    /// Info
    case generalLogLevelInfo = "general.logLevel.info"
    /// Debug
    case generalLogLevelDebug = "general.logLevel.debug"
    /// Run Diagnostics
    case diagRun = "diag.run"
    /// Save the settings to run the diagnostics with this choice.
    case diagNeedsSave = "diag.needsSave"
    /// Running…
    case diagRunning = "diag.running"
    /// Copy as Text
    case diagCopy = "diag.copy"
    /// Include owner and repository names
    case diagNames = "diag.names"
    /// pass
    case diagPass = "diag.pass"
    /// FAIL
    case diagFail = "diag.fail"
    /// info
    case diagInfo = "diag.info"
    /// GitHub CLI
    case diagCli = "diag.cli"
    /// found and logged in
    case diagCliOk = "diag.cli.ok"
    /// found, but not logged in for this host
    case diagCliLoggedOut = "diag.cli.loggedOut"
    /// not found at the Homebrew locations or the configured path
    case diagCliMissing = "diag.cli.missing"
    /// not used: the credential source is the own token
    case diagCliUnused = "diag.cli.unused"
    /// Token
    case diagToken = "diag.token"
    /// valid, from the GitHub CLI, account %@
    case diagTokenCli = "diag.token.cli"
    /// valid, own token from the keychain, account %@
    case diagTokenOwn = "diag.token.own"
    /// valid, from the GitHub CLI (without the account name)
    case diagTokenCliAnonymous = "diag.token.cli.anonymous"
    /// valid, own token from the keychain (without the account name)
    case diagTokenOwnAnonymous = "diag.token.own.anonymous"
    /// Account %d
    case diagAccountNumbered = "diag.account.numbered"
    /// no token available
    case diagTokenNone = "diag.token.none"
    /// the hosting platform rejected the token
    case diagTokenInvalid = "diag.token.invalid"
    /// Host
    case diagHost = "diag.host"
    /// %@ is reachable
    case diagHostOk = "diag.host.ok"
    /// %@ cannot be reached
    case diagHostFailed = "diag.host.failed"
    /// %@ was not checked, because no token is available
    case diagHostUnknown = "diag.host.unknown"
    /// Owners
    case diagOwners = "diag.owners"
    /// %d searched
    case diagOwnersCount = "diag.owners.count"
    /// Repositories
    case diagRepositories = "diag.repositories"
    /// %d with open updates
    case diagRepositoriesCount = "diag.repositories.count"
    /// Pull requests
    case diagPullRequests = "diag.pullRequests"
    /// %d open, %d classified as updates, %d skipped
    case diagPullRequestsCount = "diag.pullRequests.count"
    /// %d of the updates are hidden by the ignore list
    case diagPullRequestsHidden = "diag.pullRequests.hidden"
    /// Requests
    case diagRequests = "diag.requests"
    /// %d for %d projects
    case diagRequestsCount = "diag.requests.count"
    /// %d for %d repositories (Azure DevOps)
    case diagRequestsCountRepositories = "diag.requests.countRepositories"
    /// Rate limit
    case diagRateLimit = "diag.rateLimit"
    /// %d of %d left, resets in %d min
    case diagRateLimitCountReset = "diag.rateLimit.countReset"
    /// Security alerts
    case diagAlerts = "diag.alerts"
    /// readable
    case diagAlertsOk = "diag.alerts.ok"
    /// not readable for every repository; the token may lack the permission. The security label is the fallback.
    case diagAlertsFailed = "diag.alerts.failed"
    /// nothing to read
    case diagAlertsNone = "diag.alerts.none"
    /// GitLab: how security updates are recognised, since GitLab reports no linked alerts
    case diagSecurityTitleAndLabel = "diag.security.titleAndLabel"
    /// GitLab reports no request budget.
    case diagRateLimitNotReported = "diag.rateLimit.notReported"
    /// Azure DevOps: the service has not sent a request budget yet
    case diagBudgetNotReportedYet = "diag.rateLimit.notReportedYet"
    /// Azure DevOps: how security updates are recognised, since Azure DevOps reports no linked alerts
    case diagSecurityAzureDevOps = "diag.security.azureDevOps"
    /// Agent status
    case diagAgent = "diag.agent"
    /// %d of %d agent pull requests carry a status comment
    case diagAgentCount = "diag.agent.count"
    /// the comments of agent pull requests could not be read; they are shown without a status
    case diagAgentFailed = "diag.agent.failed"
    /// Token permissions
    case diagPermissions = "diag.permissions"
    /// the token can also write; a read-only token is sufficient
    case diagPermissionsWrite = "diag.permissions.write"
    /// read-only
    case diagPermissionsReadOnly = "diag.permissions.readOnly"
    /// not reported by the platform (fine-grained token)
    case diagPermissionsUnknown = "diag.permissions.unknown"
    /// GitLab does not report what the token may do; use the scope read_api only
    case diagPermissionsGitLab = "diag.permissions.gitlab"
    /// Azure DevOps does not report what the token may do; use the scope Code (Read) only
    case diagPermissionsAzureDevOps = "diag.permissions.azureDevOps"
    /// Partial errors
    case diagPartial = "diag.partial"
    /// The platform sent errors together with data (neutral wording for platforms without organisations)
    case diagPartialErrorsGeneric = "diag.partial.generic"
    /// %d (for example an organisation that requires single sign-on)
    case diagPartialCount = "diag.partial.count"
    /// Last error
    case diagLastError = "diag.lastError"
    /// none
    case diagLastErrorNone = "diag.lastError.none"
    /// Settings file
    case diagSettingsFile = "diag.settingsFile"
    /// readable
    case diagSettingsFileOk = "diag.settingsFile.ok"
    /// not checked, because the refresh failed
    case diagNotRun = "diag.notRun"
    /// not reported by this adapter
    case diagUnavailable = "diag.unavailable"
    /// Check for Updates…
    case actionCheckForUpdates = "action.checkForUpdates"
    /// Check for updates automatically
    case generalUpdates = "general.updates"
    /// Updates are not set up in this build.
    case generalUpdatesUnavailable = "general.updates.unavailable"
    /// Updates
    case diagUpdates = "diag.updates"
    /// automatic check is on
    case diagUpdatesOn = "diag.updates.on"
    /// automatic check is switched off
    case diagUpdatesOff = "diag.updates.off"
    /// not set up in this build (no public key)
    case diagUpdatesUnavailable = "diag.updates.unavailable"
}
