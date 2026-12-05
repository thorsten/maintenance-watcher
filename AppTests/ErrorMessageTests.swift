import Foundation
import MaintenanceCore
import Testing

@testable import MaintenanceWatcher

@Suite("Error messages")
struct ErrorMessageTests {
    private let english = Strings(language: .en)
    private let german = Strings(language: .de)

    @Test("errors read as one clear line in both languages")
    func errorMessages() {
        #expect(AdapterError.network.message(english) == "The hosting platform cannot be reached.")
        #expect(AdapterError.network.message(german) == "Die Hosting-Plattform ist nicht erreichbar.")
        #expect(AdapterError.auth.message(german).contains("gh auth login"))
        // What the adapter or the platform said is shown as it came, as plain text, in a sentence of the app's
        // language.
        let detail = "GitHub answered with HTTP status 418."
        #expect(
            AdapterError.unexpected(detail).message(english)
                == "Unexpected answer from the hosting platform: GitHub answered with HTTP status 418.")
        #expect(
            AdapterError.unexpected(detail).message(german)
                == "Unerwartete Antwort der Hosting-Plattform: GitHub answered with HTTP status 418.")
        #expect(AdapterError.unexpected("").message(english) == "The hosting platform sent an unexpected answer.")
        #expect(AdapterError.unexpected(" ").message(german) == "Die Hosting-Plattform hat unerwartet geantwortet.")
    }
}
