import XCTest
@testable import WordTailCore

final class WordHeatmapTests: XCTestCase {
    func testBuilderRanksAllWordsFiltersCommonStopWordsAndAvoidsDoubleCounting() {
        let usage = WordUsageSnapshot(
            acceptedCounts: [
                "implementation": 10,
                "typescript": 6,
                "standalone": 4 // Accepted without bundleID -> should still appear
            ],
            appVocabulary: [
                "com.openai.codex": [
                    "the": 120,
                    "and": 90,
                    "implementation": 15,
                    "typescript": 8,
                    "architecture": 12
                ],
                "com.google.Chrome": [
                    "implementation": 5,
                    "architecture": 4,
                    "the": 30
                ]
            ],
            customWords: ["typescript"],
            customCasing: ["typescript": "TypeScript"]
        )

        let saved: [String: Int] = [
            "implementation": 80,
            "typescript": 42
        ]

        let snapshot = WordHeatmapBuilder.build(
            usageSnapshot: usage,
            savedByWord: saved,
            appDisplayNames: [
                "com.openai.codex": "Codex",
                "com.google.Chrome": "Google Chrome"
            ],
            metric: .allWords,
            hideCommonWords: true,
            limit: 20
        )

        XCTAssertEqual(snapshot.filteredCommonWordCount, 2) // "the", "and"
        XCTAssertEqual(snapshot.entries.map(\.word), ["implementation", "architecture", "TypeScript", "standalone"])

        // implementation: appSum = 15 + 5 = 20, accepted = 10 -> max(20, 10) = 20 (no double count)
        let first = snapshot.entries[0]
        XCTAssertEqual(first.heatValue, 20)
        XCTAssertEqual(first.totalUses, 20)
        XCTAssertEqual(first.tabAccepts, 10)
        XCTAssertEqual(first.charsSaved, 80)
        XCTAssertEqual(first.intensity, 1.0, accuracy: 0.0001)
        XCTAssertEqual(first.topApps.map(\.displayName), ["Codex", "Google Chrome"])
        XCTAssertEqual(first.topApps.map(\.count), [15, 5])

        // Custom casing preserved and marked custom
        let ts = snapshot.entries[2]
        XCTAssertEqual(ts.word, "TypeScript")
        XCTAssertTrue(ts.isCustom)
        XCTAssertEqual(ts.heatValue, 8)

        // Word accepted without appVocabulary still appears via acceptedCounts
        let standalone = snapshot.entries[3]
        XCTAssertEqual(standalone.word, "standalone")
        XCTAssertEqual(standalone.heatValue, 4)
        XCTAssertEqual(standalone.intensity, 0.08, accuracy: 0.0001)
        XCTAssertGreaterThan(snapshot.entries[0].intensity, snapshot.entries[1].intensity)
        XCTAssertGreaterThan(snapshot.entries[1].intensity, snapshot.entries[2].intensity)
        XCTAssertGreaterThan(snapshot.entries[2].intensity, snapshot.entries[3].intensity)

        // Total heat value sums all qualifying non-common words (20 + 16 + 8 + 4 = 48)
        XCTAssertEqual(snapshot.totalHeatValue, 48)
        XCTAssertEqual(snapshot.totalUniqueWords, 4)
        XCTAssertEqual(first.sharePercent, (20.0 / 48.0) * 100.0, accuracy: 0.01)
    }

    func testBuilderIncludesCommonWordsWhenFilterDisabledAndAlwaysKeepsCustomPinnedWords() {
        let usage = WordUsageSnapshot(
            acceptedCounts: [:],
            appVocabulary: [
                "com.apple.Notes": [
                    "the": 50,
                    "just": 20,
                    "benchmark": 10
                ]
            ],
            customWords: ["just"],
            customCasing: ["just": "Just"]
        )

        let filtered = WordHeatmapBuilder.build(
            usageSnapshot: usage,
            savedByWord: [:],
            metric: .allWords,
            hideCommonWords: true
        )
        // "just" is pinned as custom, so it bypasses stop-word filtering; "the" is filtered.
        XCTAssertEqual(filtered.filteredCommonWordCount, 1)
        XCTAssertEqual(filtered.entries.map(\.word), ["Just", "benchmark"])

        let unfiltered = WordHeatmapBuilder.build(
            usageSnapshot: usage,
            savedByWord: [:],
            metric: .allWords,
            hideCommonWords: false
        )
        XCTAssertEqual(unfiltered.filteredCommonWordCount, 0)
        XCTAssertEqual(unfiltered.entries.map(\.word), ["the", "Just", "benchmark"])
    }

    func testBuilderSupportsPerAppFilteringAndTabAndSavedMetrics() {
        let usage = WordUsageSnapshot(
            acceptedCounts: [
                "idempotent": 9,
                "calibration": 3
            ],
            appVocabulary: [
                "com.openai.codex": ["idempotent": 12, "refactor": 7],
                "com.apple.Notes": ["calibration": 14, "idempotent": 2]
            ]
        )
        let saved: [String: Int] = [
            "calibration": 27,
            "idempotent": 54
        ]

        // Filter to Notes in Typed mode
        let notesOnly = WordHeatmapBuilder.build(
            usageSnapshot: usage,
            savedByWord: saved,
            appDisplayNames: ["com.apple.Notes": "Notes"],
            metric: .allWords,
            selectedBundleID: "com.apple.Notes",
            hideCommonWords: true
        )
        XCTAssertEqual(notesOnly.selectedBundleID, "com.apple.Notes")
        XCTAssertEqual(notesOnly.entries.map(\.word), ["calibration", "idempotent"])
        XCTAssertEqual(notesOnly.entries.map(\.heatValue), [14, 2])

        // Tab Accepted metric ignores bundle filter and ranks by acceptedCounts
        let tabSnapshot = WordHeatmapBuilder.build(
            usageSnapshot: usage,
            savedByWord: saved,
            metric: .tabAccepted,
            selectedBundleID: "com.apple.Notes"
        )
        XCTAssertNil(tabSnapshot.selectedBundleID)
        XCTAssertEqual(tabSnapshot.entries.map(\.word), ["idempotent", "calibration"])
        XCTAssertEqual(tabSnapshot.entries.map(\.heatValue), [9, 3])

        // Chars Saved metric ranks by savedByWord
        let savedSnapshot = WordHeatmapBuilder.build(
            usageSnapshot: usage,
            savedByWord: saved,
            metric: .charsSaved
        )
        XCTAssertEqual(savedSnapshot.entries.map(\.word), ["idempotent", "calibration"])
        XCTAssertEqual(savedSnapshot.entries.map(\.heatValue), [54, 27])
        XCTAssertEqual(savedSnapshot.totalHeatValue, 81)
    }

    func testStoresMergeLocalAndRemoteShardsForWordHeatmap() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wordtail-heatmap-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let history = UserHistoryStore(fileURL: tmpDir.appendingPathComponent("accepted_words.json"))
        history.addCustomWord("WordTail", persistAsync: false)
        history.recordAcceptance(of: "WordTail", previousWord: nil, bundleID: "com.openai.codex", persistAsync: false)
        history.recordNaturalWordUsage(word: "heatmap", previousWord: "word", bundleID: "com.openai.codex", persistAsync: false)
        history.recordNaturalWordUsage(word: "heatmap", previousWord: "word", bundleID: "com.apple.Notes", persistAsync: false)

        var remoteHistory = UserHistoryStore.SyncShard()
        remoteHistory.counts["wordtail"] = 3
        remoteHistory.appVocabulary["com.openai.codex"] = ["wordtail": 3, "heatmap": 4]
        history.applyRemoteShards(["peer-mac": remoteHistory])

        let tracker = TypingHabitTracker(
            fileURL: tmpDir.appendingPathComponent("typing_insights.json"),
            validWordChecker: { _ in true }
        )
        _ = tracker.recordTabAccepted(
            fullWord: "wordtail",
            insertedText: "tail",
            previousWordFromContext: nil,
            bundleID: "com.openai.codex",
            persistAsync: false,
            charsSavedOverride: 5
        )
        var remoteInsights = TypingHabitTracker.SyncShard()
        remoteInsights.savedByWord["wordtail"] = 15
        tracker.applyRemoteShards(["peer-mac": remoteInsights])

        let snapshot = WordHeatmapBuilder.build(
            usageSnapshot: history.wordUsageSnapshot(),
            savedByWord: tracker.savedCharsByWord(),
            appDisplayNames: [
                "com.openai.codex": "Codex",
                "com.apple.Notes": "Notes"
            ],
            metric: .allWords,
            hideCommonWords: true
        )

        XCTAssertEqual(snapshot.entries.map(\.word), ["heatmap", "WordTail"])
        XCTAssertEqual(snapshot.entries[0].heatValue, 6) // 1 + 1 local + 4 remote
        XCTAssertEqual(snapshot.entries[1].heatValue, 4) // 1 local + 3 remote
        XCTAssertEqual(snapshot.entries[1].tabAccepts, 4)
        XCTAssertEqual(snapshot.entries[1].charsSaved, 20) // 5 local + 15 remote
        XCTAssertTrue(snapshot.entries[1].isCustom)
    }
}
