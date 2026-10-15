import Combine
import Foundation
import SwiftUI

/// The one way a view reads interface text: the project's server bundle for the active language
/// (`LocalizationStore`), then the English copy bundled with the build (`BundledStrings.en.json`,
/// the client translation file's English column), then the key itself.
///
/// `{{name}}` placeholders are filled from `values`; with a `count` value a key first looks for
/// its CLDR plural form (`key_one`, `key_other`, …) as i18next stores them.
@MainActor
final class AppStrings: ObservableObject {
    private let store: LocalizationStore?
    private let bundled: [String: String]
    private var observation: AnyCancellable?

    init(store: LocalizationStore?, bundled: [String: String] = AppStrings.loadBundledEnglish()) {
        self.store = store
        self.bundled = bundled
        observation = store?.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    var locale: String { store?.locale ?? InterfaceLanguage.normalized(DeviceLanguage.identifier) }

    func callAsFunction(_ key: String, _ values: [String: String] = [:]) -> String {
        text(key, values: values)
    }

    func callAsFunction(_ key: String, count: Int, _ values: [String: String] = [:]) -> String {
        var values = values
        values["count"] = values["count"] ?? Self.formatted(count, locale: locale)
        let category = Self.pluralCategory(count, locale: locale)
        let template = raw("\(key)_\(category)") ?? raw("\(key)_other") ?? raw(key) ?? key
        return Self.fill(template, values)
    }

    func text(_ key: String, values: [String: String] = [:]) -> String {
        Self.fill(raw(key) ?? key, values)
    }

    /// Like `text`, but returns `fallback` (filled) when neither bundle knows the key.
    func text(_ key: String, fallback: String, values: [String: String] = [:]) -> String {
        Self.fill(raw(key) ?? fallback, values)
    }

    func has(_ key: String) -> Bool { raw(key) != nil }

    private func raw(_ key: String) -> String? {
        store?.string(for: key) ?? bundled[key]
    }

    static func fill(_ template: String, _ values: [String: String]) -> String {
        guard !values.isEmpty, template.contains("{{") else { return template }
        var result = template
        for (name, value) in values {
            result = result.replacingOccurrences(of: "{{\(name)}}", with: value)
            result = result.replacingOccurrences(of: "{{ \(name) }}", with: value)
        }
        return result
    }

    static func formatted(_ value: Int, locale: String) -> String {
        value.formatted(.number.locale(Locale(identifier: locale)))
    }

    /// CLDR cardinal category for the languages the bundles carry; anything else uses one/other.
    nonisolated static func pluralCategory(_ count: Int, locale: String) -> String {
        let language = InterfaceLanguage.normalized(locale)
        let n = abs(count)
        switch language {
        case "ja", "ko", "zh", "th", "vi", "id", "ms":
            return "other"
        case "fr", "pt":
            return n <= 1 ? "one" : "other"
        case "ru", "uk":
            let mod10 = n % 10, mod100 = n % 100
            if mod10 == 1, mod100 != 11 { return "one" }
            if (2 ... 4).contains(mod10), !(12 ... 14).contains(mod100) { return "few" }
            return "many"
        case "hr", "sr", "bs":
            let mod10 = n % 10, mod100 = n % 100
            if mod10 == 1, mod100 != 11 { return "one" }
            if (2 ... 4).contains(mod10), !(12 ... 14).contains(mod100) { return "few" }
            return "other"
        case "ro":
            if n == 1 { return "one" }
            if n == 0 || (1 ... 19).contains(n % 100) { return "few" }
            return "other"
        case "sl":
            switch n % 100 {
            case 1: return "one"
            case 2: return "two"
            case 3, 4: return "few"
            default: return "other"
            }
        case "he":
            if n == 1 { return "one" }
            if n == 2 { return "two" }
            return "other"
        case "pl":
            let mod10 = n % 10, mod100 = n % 100
            if n == 1 { return "one" }
            if (2 ... 4).contains(mod10), !(12 ... 14).contains(mod100) { return "few" }
            return "many"
        case "cs", "sk":
            if n == 1 { return "one" }
            if (2 ... 4).contains(n) { return "few" }
            return "other"
        case "ar":
            let mod100 = n % 100
            if n == 0 { return "zero" }
            if n == 1 { return "one" }
            if n == 2 { return "two" }
            if (3 ... 10).contains(mod100) { return "few" }
            if (11 ... 99).contains(mod100) { return "many" }
            return "other"
        default:
            return n == 1 ? "one" : "other"
        }
    }

    /// Reads `BundledStrings.en.json` (a nested i18next tree) from the main bundle as dotted keys.
    nonisolated static func loadBundledEnglish(bundle: Bundle = .main) -> [String: String] {
        guard let url = bundle.url(forResource: "BundledStrings.en", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let tree = try? JSONDecoder().decode([String: TranslationValue].self, from: data)
        else { return [:] }
        var flat: [String: String] = [:]
        func walk(_ node: [String: TranslationValue], _ prefix: String) {
            for (key, value) in node {
                switch value {
                case let .string(text): if !text.isEmpty { flat[prefix + key] = text }
                case let .object(child): walk(child, prefix + key + ".")
                }
            }
        }
        walk(tree, "")
        return flat
    }
}
