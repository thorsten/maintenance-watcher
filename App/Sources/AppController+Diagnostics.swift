import Foundation
import MaintenanceCore

// What the diagnostics of the accounts in use are built from.
extension AppController {
    /// One runner per account in use, in the order of the accounts. An account is called "Account 2" by its
    /// position among the accounts in use, the number the log uses, unless "include names" is on.
    func diagnosticsRunners() -> [DiagnosticsRunner] {
        let includeNames = settings.general.diagnosticsIncludeNames
        return model.accounts.enumerated().compactMap { index, used in
            settingsAccount(used.id).map { account in
                DiagnosticsRunner(
                    resolver: AppController.resolver(for: account, dependencies: dependencies),
                    title: includeNames ? used.displayName : strings(.diagAccountNumbered, index + 1),
                    adapter: used.source.adapter,
                    scope: account.adapterScope,
                    ignoreList: settings.ignoreList,
                    includeNames: includeNames,
                    lastError: model.states[account.id]?.error,
                    strings: strings
                )
            }
        }
    }

    /// True when the token of any account in use can write; nil when no account reports it. An account says it
    /// with the refresh of the diagnostics run, or, when that run could not refresh, with its last refresh.
    func anyTokenCanWrite() -> Bool? {
        let reported = model.accounts.compactMap { used in
            report?.accounts.first { $0.id == used.id }?.tokenCanWrite
                ?? model.states[used.id]?.diagnostics?.tokenCanWrite
        }
        return reported.isEmpty ? nil : reported.contains(true)
    }
}
