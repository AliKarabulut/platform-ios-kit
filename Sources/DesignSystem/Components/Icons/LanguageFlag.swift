import SwiftUI

/// A language's flag emoji in a small circle, for language lists (a translation-language picker).
/// Only widely spoken languages with one obvious country get a flag; every other code shows a
/// globe, never a guessed country.
struct LanguageFlag: View {
    let code: String
    var diameter: CGFloat = 34

    var body: some View {
        Text(Self.emoji(for: code))
            .font(.system(size: diameter * 0.7))
            .frame(width: diameter, height: diameter)
            .background(AppColor.fillSecondary, in: Circle())
            .accessibilityHidden(true)
    }

    /// The flag for a language code (`de`, `pt-BR`, `zh_Hans`), or 🌐.
    static func emoji(for code: String) -> String {
        let language = code
            .replacingOccurrences(of: "_", with: "-")
            .split(separator: "-")
            .first
            .map { $0.lowercased() } ?? code.lowercased()
        return flags[language] ?? "🌐"
    }

    private static let flags: [String: String] = [
        "ar": "🇸🇦", "bn": "🇧🇩", "de": "🇩🇪", "en": "🇬🇧",
        "es": "🇪🇸", "fr": "🇫🇷", "hi": "🇮🇳", "it": "🇮🇹",
        "ja": "🇯🇵", "ko": "🇰🇷", "nl": "🇳🇱", "pl": "🇵🇱",
        "pt": "🇵🇹", "ru": "🇷🇺", "sv": "🇸🇪", "tr": "🇹🇷",
        "uk": "🇺🇦", "vi": "🇻🇳", "zh": "🇨🇳",
    ]
}
