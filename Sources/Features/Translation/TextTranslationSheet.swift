import SwiftUI

/// Shared lookup presentation. Hosts own localization, narration, saving and quota navigation.
struct TextTranslationSheet: View {
    @ObservedObject var store: TextTranslationStore
    let localize: @MainActor (_ key: String, _ fallback: String) -> String
    let isListening: Bool
    let isLoadingListen: Bool
    let onListen: @MainActor () -> Void
    let onRetry: @MainActor () -> Void
    let onUpgrade: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.four) {
                HStack(alignment: .top, spacing: AppSpacing.three) {
                    VStack(alignment: .leading, spacing: AppSpacing.two) {
                        Text(store.selection?.text ?? "")
                            .appText(AppType.title)
                            .foregroundStyle(AppColor.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if let pronunciation = store.translation?.pronunciation {
                            Text(pronunciation).appText(AppType.footnote).foregroundStyle(AppColor.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    SpeakButton(
                        isPlaying: isListening, isLoading: isLoadingListen,
                        playLabel: localize("listen", "Listen"), stopLabel: localize("stop", "Stop speaking"),
                        loadingLabel: localize("loadingAudio", "Loading…"),
                        action: onListen
                    )
                    .accessibilityIdentifier("text-lookup.listen")
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .semibold))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .foregroundStyle(AppColor.textSecondary)
                    .accessibilityLabel(localize("close", "Close"))
                    .accessibilityIdentifier("text-lookup.close")
                }
                translation
                if let answer = store.translation, answer.isLexical {
                    if let examples = answer.examples, !examples.isEmpty { exampleList(examples) }
                    if let synonyms = answer.synonyms, !synonyms.isEmpty { words("synonyms", "Synonyms", synonyms) }
                    if let antonyms = answer.antonyms, !antonyms.isEmpty { words("antonyms", "Antonyms", antonyms) }
                }
            }
            .padding(.horizontal, AppSpacing.five)
            .padding(.top, AppSpacing.six)
            .padding(.bottom, AppSpacing.seven)
            .appBottomSheetContentHeight()
        }
        .scrollIndicators(.hidden)
    }

    private var translation: some View {
        VStack(alignment: .leading, spacing: AppSpacing.three) {
            Text(localize("translation", "Translation"))
                .appText(AppType.label).foregroundStyle(AppColor.accent)
            if store.isLoading {
                SkeletonShimmer(accessibilityLabel: localize("translating", "Translating…")) {
                    VStack(alignment: .leading, spacing: AppSpacing.two) {
                        SkeletonTextLine(widthFraction: 0.94)
                        SkeletonTextLine(widthFraction: 0.7)
                    }
                }
                .accessibilityIdentifier("text-lookup.loading")
            } else if let error = store.error {
                if QuotaGate.exceededKind(error) == .translation {
                    Text(localize("quota", "You have used today's free translations.")).appText(AppType.body)
                    Button(localize("upgrade", "Get Plus"), action: onUpgrade)
                        .frame(minHeight: 44).accessibilityIdentifier("text-lookup.upgrade")
                } else {
                    Text(APIErrorText.message(
                        for: error,
                        lookup: { key in
                            let value = localize(key, key)
                            return value == key ? nil : value
                        },
                        generic: localize("failed", "The translation could not be loaded. Try again.")
                    )).appText(AppType.body)
                    Button(localize("retry", "Try again"), action: onRetry)
                        .frame(minHeight: 44).accessibilityIdentifier("text-lookup.retry")
                }
            } else if let answer = store.translation {
                if let segments = answer.segments, segments.count > 1 {
                    ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                        VStack(alignment: .leading, spacing: AppSpacing.one) {
                            Text(segment.source).appText(AppType.footnote).foregroundStyle(AppColor.textSecondary)
                            Text(segment.target).appText(AppType.body)
                        }
                    }
                } else {
                    Text(answer.translation).appText(AppType.body)
                        .accessibilityIdentifier("text-lookup.translation")
                }
                if let base = answer.baseForm {
                    Text(base.lemma + (base.translation.map { " · \($0)" } ?? ""))
                        .appText(AppType.body, weight: .semibold)
                }
            }
        }
        .foregroundStyle(AppColor.accent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.four)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: AppRadius.card))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func exampleList(_ examples: [TextTranslation.Example]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.two) {
            SettingsSectionLabel(title: localize("examples", "Example sentences"))
            ForEach(examples) { example in
                VStack(alignment: .leading, spacing: AppSpacing.one) {
                    Text(example.sentence).appText(AppType.body).foregroundStyle(AppColor.text)
                    Text(example.translation).appText(AppType.footnote).foregroundStyle(AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func words(_ key: String, _ fallback: String, _ values: [String]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.two) {
            SettingsSectionLabel(title: localize(key, fallback))
            FlowLayout(spacing: AppSpacing.two) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in Chip(label: value, size: .compact) }
            }
        }
    }
}
