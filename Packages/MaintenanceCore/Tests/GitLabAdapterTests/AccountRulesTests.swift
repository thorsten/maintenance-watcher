import Foundation
import MaintenanceCore
import Testing

@testable import GitLabAdapter

@Suite("GitLab adapter: account rules")
struct AccountRulesTests {
    private let rules = GitLabAdapter.accountRules

    @Test("GitLab has no fixed host, a login that is a label, no CLI, and reports neither alerts nor rights")
    func traits() {
        #expect(rules.platform == .gitLab)
        #expect(rules.fixedHost == nil)
        #expect(!rules.loginIsOrganization)
        #expect(!rules.tokenFromCLI)
        #expect(!rules.reportsAlertsAndRights)
        #expect(rules.linkPathPrefix(login: "work") == nil)
    }

    @Test("a login may hold a dot", arguments: ["work", "first.last", "a-b_c", "7x"])
    func validLogin(_ login: String) {
        #expect(rules.isValidLogin(login))
    }

    @Test("no login", arguments: ["", ".hidden", "-x", "a b", "a/b", "ö", String(repeating: "a", count: 101)])
    func invalidLogin(_ login: String) {
        #expect(!rules.isValidLogin(login))
    }

    @Test("an extra repository is a full project path: the namespace is the owner, the last part the name")
    func extraRepository() throws {
        let found = try #require(rules.extraRepository("group/sub/project", host: "gitlab.example.com", login: ""))

        #expect(found.owner == "group/sub")
        #expect(found.name == "project")
        #expect(found.webURL.absoluteString == "https://gitlab.example.com/group/sub/project")
        #expect(rules.extraRepository("alice/app", host: "gitlab.example.com", login: "")?.owner == "alice")
    }

    @Test(
        "no project path: one part, an empty part, a dot part, other characters, more than 255 characters",
        arguments: [
            "", "project", "group/", "/project", "group//project", "group/../project", "group/./project",
            "group/pro ject", "group/pröject", "group/project?x", "g/" + String(repeating: "a", count: 254),
        ])
    func noRepository(_ entry: String) {
        #expect(rules.extraRepository(entry, host: "gitlab.example.com", login: "") == nil)
    }
}
