import Foundation
import Testing

@testable import MaintenanceWatcher

@Suite("Localisation (F12)")
struct LocalizationTests {
    private func table(_ language: String) throws -> [String: String] {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let url = URL(fileURLWithPath: path).appendingPathComponent("Localizable.strings")
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    /// `%d`, `%@` and so on, in order.
    private func placeholders(_ text: String) -> [String] {
        text.matches(of: #/%[@dfs]/#).map { String($0.output) }
    }

    @Test("English and German have exactly the keys the app uses", arguments: ["en", "de"])
    func complete(_ language: String) throws {
        let keys = Set(try table(language).keys)

        #expect(keys == Set(L10n.allCases.map(\.rawValue)))
    }

    @Test("no text is empty, and both languages take the same arguments")
    func consistent() throws {
        let english = try table("en")
        let german = try table("de")

        for key in L10n.allCases.map(\.rawValue) {
            let en = try #require(english[key])
            let de = try #require(german[key])
            #expect(!en.isEmpty && !de.isEmpty, "\(key)")
            #expect(placeholders(en) == placeholders(de), "\(key)")
        }
    }

    @Test("the chosen language decides the wording, whatever the system uses")
    func chosenLanguage() {
        #expect(Strings(language: .en)(.actionRefresh) == "Refresh")
        #expect(Strings(language: .de)(.actionRefresh) == "Aktualisieren")
        #expect(Strings(language: .en).languageCode == "en")
        #expect(Strings(language: .de).languageCode == "de")
        #expect(["en", "de"].contains(Strings(language: .system).languageCode))
    }

    @Test("arguments are filled in")
    func arguments() {
        #expect(Strings(language: .en)(.headerSummary, 145, 140) == "Open updates: 145 · To review: 140")
        #expect(Strings(language: .de)(.headerSummary, 145, 140) == "Offene Updates: 145 · Zu prüfen: 140")
        #expect(Strings(language: .de)(.rowIgnorePackage, "vite") == "Paket „vite“ ignorieren")
        #expect(Strings(language: .en)(.accountTestOk, "octocat") == "Connected as octocat")
    }

    @Test("the account list names the account it removes, in both languages")
    func accountTexts() {
        let english = Strings(language: .en)
        let german = Strings(language: .de)

        #expect(
            english(.accountRemoveConfirm, "github.com (work)")
                == "Remove github.com (work)? Its token is deleted from the keychain.")
        #expect(
            german(.accountRemoveConfirm, "github.com (work)")
                == "github.com (work) entfernen? Der Token wird aus dem Schlüsselbund gelöscht.")
        #expect(
            english(.accountTokenRemoveConfirm, "github.com (work)")
                == "Remove the stored token of github.com (work)?")
        #expect(
            german(.accountTokenRemoveConfirm, "github.com (work)")
                == "Gespeicherten Token von github.com (work) entfernen?")
        #expect(english(.accountsTitle) == "Accounts")
        #expect(german(.accountsTitle) == "Konten")
        #expect(english(.accountInvalidHost) == "This is not a host name.")
        #expect(german(.accountInvalidHost) == "Das ist kein Hostname.")
    }

    @Test("the GitLab account texts exist in both languages")
    func gitLabTexts() {
        let english = Strings(language: .en)
        let german = Strings(language: .de)

        #expect(english(.accountPlatform) == "Platform")
        #expect(german(.accountPlatform) == "Plattform")
        #expect(english(.platformGitHub) == "GitHub")
        #expect(english(.platformGitLab) == "GitLab")
        #expect(english(.accountHostPromptGitLab) == "gitlab.example.com")
        #expect(
            english(.accountTokenHelpGitLab) == "A personal access token with the scope read_api. It can only read.")
        #expect(
            german(.accountTokenHelpGitLab)
                == "Ein persönlicher Zugriffstoken mit dem Scope read_api. Er kann nur lesen.")
        #expect(
            english(.accountInvalidHostGitLab)
                == "Enter the host name only, for example gitlab.example.com. A port or a path is not supported.")
        #expect(
            german(.accountInvalidHostGitLab)
                == "Nur den Hostnamen eingeben, zum Beispiel gitlab.example.com. "
                + "Ein Port oder ein Pfad wird nicht unterstützt.")
    }

    @Test("the Azure DevOps account texts exist in both languages, word for word")
    func azureDevOpsTexts() {
        let english = Strings(language: .en)
        let german = Strings(language: .de)

        #expect(english(.platformAzureDevOps) == "Azure DevOps" && german(.platformAzureDevOps) == "Azure DevOps")
        #expect(
            english(.accountInvalidOrganization)
                == "Enter the organisation's name only, for example contoso. An address is not supported.")
        #expect(
            german(.accountInvalidOrganization)
                == "Gib nur den Namen der Organisation ein, zum Beispiel contoso. Eine Adresse wird nicht unterstützt.")
        #expect(
            english(.accountTokenHelpAzureDevOps)
                == "A personal access token for this organisation with the scope Code (Read) and nothing else.")
        #expect(
            german(.accountTokenHelpAzureDevOps)
                == "Ein persönliches Zugriffstoken für diese Organisation mit dem Bereich Code (Lesen) "
                + "und sonst nichts."
        )
        #expect(
            english(.accountTokenOtherOrganization)
                == "The stored token stays. If it is not valid for this organisation, enter a new one.")
        #expect(
            german(.accountTokenOtherOrganization)
                == "Das gespeicherte Token bleibt. Gilt es nicht für diese Organisation, gib ein neues ein.")
        #expect(english(.ignoreHelpAzureDevOps) == "Azure DevOps: organisation/project/repository.")
        #expect(german(.ignoreHelpAzureDevOps) == "Azure DevOps: Organisation/Projekt/Repository.")
    }

    /// Key, and the texts in English and German.
    static let settingsWindowTexts: [(key: L10n, texts: [String])] = [
        (.settingsPaneRefresh, ["Refresh", "Abruf"]),
        (.settingsPaneNotifications, ["Notifications", "Mitteilungen"]),
        (.settingsGroupConnection, ["Connection", "Verbindung"]),
        (.settingsGroupSchedule, ["Schedule", "Zeitplan"]),
        (.settingsGroupHidden, ["Ignored", "Ignoriert"]),
        (.actionSave, ["Save", "Sichern"]),
        (
            .agentExplanation,
            [
                "A pull request with this label, or on a branch with this prefix, counts as prepared by your "
                    + "maintenance agent.",
                "Ein Pull Request mit diesem Label oder auf einem Branch mit diesem Präfix gilt als von deinem "
                    + "Wartungs-Agenten vorbereitet.",
            ]
        ),
        (
            .accountUnknownPlatform,
            [
                "This version cannot use an account of this platform. It is kept in the settings file.",
                "Diese Version kann ein Konto dieser Plattform nicht verwenden. Es bleibt in der "
                    + "Einstellungsdatei erhalten.",
            ]
        ),
        // Existing keys that already have the wanted text and are reused by the settings window.
        (.settingsScope, ["Scope", "Umfang"]),
        (.actionCancel, ["Cancel", "Abbrechen"]),
        (.settingsWindowTitle, ["Maintenance Watcher Settings", "Maintenance Watcher – Einstellungen"]),
        (.settingsUnsavedTitle, ["Save the changes to the settings?", "Änderungen an den Einstellungen sichern?"]),
        (
            .settingsUnsavedText,
            ["If you do not save, your changes are lost.", "Ohne Sichern gehen deine Änderungen verloren."]
        ),
        (.actionDiscard, ["Discard", "Verwerfen"]),
        (.accountTokenPrompt, ["Paste a token", "Token einfügen"]),
        (.accountLoginPrompt, ["optional", "optional"]),
        (
            .accountTestNeedsSave,
            [
                "Save the settings to test the changed connection.",
                "Sichere die Einstellungen, um die geänderte Verbindung zu testen.",
            ]
        ),
        (
            .diagNeedsSave,
            [
                "Save the settings to run the diagnostics with this choice.",
                "Sichere die Einstellungen, um die Diagnose mit dieser Auswahl auszuführen.",
            ]
        ),
        (
            .accountRemoveLastOne,
            ["The last account cannot be removed.", "Das letzte Konto kann nicht entfernt werden."]
        ),
        (
            .accountTokenImmediate,
            [
                "Save Token and Remove Token take effect at once, without Save.",
                "„Token sichern“ und „Token entfernen“ wirken sofort, ohne Sichern.",
            ]
        ),
        (.accountTokenSave, ["Save Token", "Token sichern"]),
    ]

    @Test("the settings window's texts exist in both languages")
    func settingsWindowTexts() {
        let languages = [Strings(language: .en), Strings(language: .de)]

        for (key, texts) in Self.settingsWindowTexts {
            #expect(languages.map { $0(key) } == texts, "\(key.rawValue)")
        }
    }
}
