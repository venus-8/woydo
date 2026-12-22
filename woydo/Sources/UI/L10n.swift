import Foundation

/// Resolves strings from the app-selected language bundle instead of the device language.
enum L10n {
    static func string(_ key: String, language: String) -> String {
        string(key, locale: Locale(identifier: supportedLanguage(language)))
    }

    static func string(_ key: String, locale: Locale) -> String {
        let bundle = localizedBundle(for: locale)
        return NSLocalizedString(key, tableName: "Localizable", bundle: bundle, value: key, comment: "")
    }

    static func format(_ key: String, locale: Locale, _ arguments: CVarArg...) -> String {
        String(format: string(key, locale: locale), locale: locale, arguments: arguments)
    }

    private static func localizedBundle(for locale: Locale) -> Bundle {
        let language = supportedLanguage(locale.language.languageCode?.identifier ?? locale.identifier)
        guard let path = Bundle.main.path(forResource: language, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return .main }
        return bundle
    }

    private static func supportedLanguage(_ value: String) -> String {
        let language = value.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? value
        return ["ru", "en", "es"].contains(language) ? language : "ru"
    }
}
