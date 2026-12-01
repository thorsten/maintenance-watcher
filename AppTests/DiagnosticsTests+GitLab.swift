import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

// What Diagnostics says about a GitLab account that a GitHub account never shows.
extension DiagnosticsTests {
    @Test("a GitLab account's last auth error asks for a token, in English and German")
    func gitLabLastError() async throws {
        let english = try await gitLabReport(names: false, lastError: .auth)
        let german = try await gitLabReport(names: false, language: .de, lastError: .auth)

        #expect(
            line(english, "Last error")
                == "[FAIL] Last error: No valid token. Save a token in Settings > Accounts, then refresh.")
        #expect(
            german.text(Strings(language: .de)).contains(
                "Kein gültiger Token. Speichere einen Token unter Einstellungen > Konten und aktualisiere dann."))
        #expect(!english.text(.english).contains("gh auth login"))
    }

    @Test("a GitHub account's last auth error still names gh auth login")
    func gitHubLastError() async throws {
        let adapter = ExplainingAdapter(list: .success(list), details: details)

        let report = await run(adapter: adapter, cli: try cli(loggedIn: true), lastError: .auth)

        #expect(line(report, "Last error")?.contains("gh auth login") == true)
    }

    @Test("a GitLab account shows its requests and the projects read, the same with and without names")
    func gitLabRequests() async throws {
        let named = try await gitLabReport(names: true, repositoriesRead: 4)
        let anonymous = try await gitLabReport(names: false, repositoriesRead: 4)
        let german = try await gitLabReport(names: false, language: .de, repositoriesRead: 4)

        #expect(line(named, "Requests") == "[info] Requests: 3 for 4 projects")
        #expect(line(anonymous, "Requests") == "[info] Requests: 3 for 4 projects")
        #expect(line(german, "Anfragen", Strings(language: .de)) == "[Info] Anfragen: 3 für 4 Projekte")
    }

    @Test("an adapter that does not count repositories gets no request line")
    func noRequestLine() async throws {
        let gitLab = try await gitLabReport(names: true)
        let gitHub = await run(
            adapter: ExplainingAdapter(list: .success(list), details: details), cli: try cli(loggedIn: true))

        #expect(line(gitLab, "Requests") == nil)
        #expect(line(gitHub, "Requests") == nil)
    }

    @Test("a GitLab account that is a member of no project has no failing owner line")
    func gitLabNoOwners() async throws {
        let report = try await gitLabReport(names: false, owners: [])

        #expect(line(report, "Owners") == "[info] Owners: 0 searched")
    }

    @Test("a GitHub account without owners still fails the owner line")
    func gitHubNoOwners() async throws {
        var details = details
        details.owners = []
        let report = await run(
            adapter: ExplainingAdapter(list: .success(list), details: details), cli: try cli(loggedIn: true))

        #expect(line(report, "Owners") == "[FAIL] Owners: 0 searched")
    }
}
