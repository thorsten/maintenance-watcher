import Foundation

/// Looks texts up in the language the owner chose (F12): the system's, English or German.
///
/// The language can change while the app runs, so the lookup goes through a bundle of its own instead of
/// the one the system picked at launch.
struct Strings: @unchecked Sendable {
    let languageCode: String
    private let bundle: Bundle

    init(language: AppSettings.Language = .system, main: Bundle = .main) {
        let code: String
        switch language {
        case .system: code = main.preferredLocalizations.first ?? "en"
        case .en: code = "en"
        case .de: code = "de"
        }
        if let path = main.path(forResource: code, ofType: "lproj"), let bundle = Bundle(path: path) {
            self.bundle = bundle
            languageCode = code
        } else if let path = main.path(forResource: "en", ofType: "lproj"), let bundle = Bundle(path: path) {
            self.bundle = bundle
            languageCode = "en"
        } else {
            bundle = main
            languageCode = "en"
        }
    }

    func callAsFunction(_ key: L10n, _ arguments: any CVarArg...) -> String {
        let format = bundle.localizedString(forKey: key.rawValue, value: key.rawValue, table: nil)
        return arguments.isEmpty ? format : String(format: format, arguments: arguments)
    }

    static let english = Strings(language: .en)
}
