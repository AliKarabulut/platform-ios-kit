import Foundation

/// Preloads narration audio a screen is about to play (the next card of a round, a read-aloud's
/// full audio) into the disk cache, so the play starts from a local file.
///
/// It never asks `/narration/synthesize`: that request charges the reader's allowance for a text
/// they have not asked to hear. It downloads only audio whose URL is already known — handed in
/// directly, or remembered by `NarrationClipMemo` for a text this user has played before (a clip
/// pruned from disk comes back before it is played again).
nonisolated struct AudioPrefetcher: Sendable {
    let resolver: any NarrationAudioResolving
    var memo: NarrationClipMemo = .shared

    /// Downloads audio by URL (already-cached files cost nothing).
    func prefetch(urls: [URL]) {
        let resolver = resolver
        for url in Set(urls) {
            Task(priority: .utility) { await resolver.prefetch(url) }
        }
    }

    /// Downloads the remembered audio of texts this user has played, in `context`'s voice.
    func prefetchRemembered(texts: [String], language: String, context: NarrationClipMemo.Context?) {
        guard let context else { return }
        let resolver = resolver
        let memo = memo
        let keys = Set(texts.compactMap { text -> NarrationClipMemo.Key? in
            let trimmed = NarrationText.trim(text, language: language)
            return trimmed.isEmpty ? nil : NarrationClipMemo.Key(context: context, language: language, text: trimmed)
        })
        guard !keys.isEmpty else { return }
        Task(priority: .utility) {
            for key in keys {
                if let url = await memo.audioURL(for: key) { await resolver.prefetch(url) }
            }
        }
    }
}
