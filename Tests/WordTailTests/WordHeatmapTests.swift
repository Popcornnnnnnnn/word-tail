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

    func testWordCloudPackerProducesNonOverlappingBoundedLayoutAndHonorsSeed() {
        let usage = WordUsageSnapshot(
            acceptedCounts: [:],
            appVocabulary: [
                "com.openai.codex": [
                    "implementation": 60, "architecture": 48, "quantitative": 40, "typescript": 35,
                    "idempotent": 30, "asynchronous": 26, "verification": 22, "concurrency": 20,
                    "benchmark": 18, "deterministic": 16, "refactor": 14, "snapshot": 12,
                    "workflow": 11, "calibration": 10, "baseline": 9, "telemetry": 8,
                    "pipeline": 7, "sandbox": 6, "webhook": 5, "canary": 4
                ]
            ]
        )
        let snapshot = WordHeatmapBuilder.build(
            usageSnapshot: usage,
            savedByWord: [:],
            metric: .allWords,
            hideCommonWords: true,
            limit: 40
        )

        let canvas = CGSize(width: 680, height: 226)
        let placedA = WordCloudPacker.pack(entries: snapshot.entries, in: canvas, seed: 101)
        let placedB = WordCloudPacker.pack(entries: snapshot.entries, in: canvas, seed: 202)

        XCTAssertGreaterThanOrEqual(placedA.count, 16)
        XCTAssertEqual(placedA, WordCloudPacker.pack(entries: snapshot.entries, in: canvas, seed: 101))
        XCTAssertNotEqual(placedA.map(\.frame), placedB.map(\.frame))

        let bounds = CGRect(origin: .zero, size: canvas)
        for i in 0..<placedA.count {
            XCTAssertTrue(bounds.contains(placedA[i].frame), "Word \(placedA[i].entry.word) escaped canvas bounds")
            for j in (i + 1)..<placedA.count {
                XCTAssertFalse(
                    placedA[i].frame.intersects(placedA[j].frame),
                    "Overlap detected between \(placedA[i].entry.word) and \(placedA[j].entry.word)"
                )
            }
        }

        if let first = placedA.first, let last = placedA.last {
            XCTAssertGreaterThan(first.fontSize, last.fontSize)
        }
    }

    func testKeyStatsAnomalyFilterSanitizesAbnormalClickSpikeWhilePreservingValidKeysAndStreak() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wordtail-anomaly-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = TimeZone.current
        let refDate = df.date(from: "2026-05-20")!

        // Build an archive with 10 normal days plus the exact abnormal spike day (2026-05-19: 4,312 keys, 618,089 clicks)
        let json = """
        {
          "version": 1,
          "history": {
            "2026-05-11": { "keyPresses": 5200, "leftClicks": 1100, "rightClicks": 120 },
            "2026-05-12": { "keyPresses": 6100, "leftClicks": 1400, "rightClicks": 150 },
            "2026-05-13": { "keyPresses": 4800, "leftClicks": 980, "rightClicks": 110 },
            "2026-05-14": { "keyPresses": 7300, "leftClicks": 1650, "rightClicks": 180 },
            "2026-05-15": { "keyPresses": 5900, "leftClicks": 1200, "rightClicks": 90 },
            "2026-05-16": { "keyPresses": 3200, "leftClicks": 700, "rightClicks": 80 },
            "2026-05-17": { "keyPresses": 4100, "leftClicks": 820, "rightClicks": 70 },
            "2026-05-18": { "keyPresses": 8400, "leftClicks": 1900, "rightClicks": 210 },
            "2026-05-19": {
              "keyPresses": 4312,
              "leftClicks": 618000,
              "rightClicks": 89,
              "peakCPS": 420,
              "appStats": {
                "com.google.Chrome": {
                  "bundleId": "com.google.Chrome",
                  "displayName": "Google Chrome",
                  "keyPresses": 4312,
                  "leftClicks": 618000,
                  "rightClicks": 89
                }
              }
            },
            "2026-05-20": { "keyPresses": 6400, "leftClicks": 1500, "rightClicks": 140 }
          }
        }
        """

        let store = KeyStatsStore(
            fileURL: tmpDir.appendingPathComponent("key_stats.json"),
            nowProvider: { refDate }
        )
        _ = try store.importJSONData(Data(json.utf8), merge: true)

        let allTime = store.snapshot(for: .allTime, deviceScope: .allDevices)
        // Abnormal 618,089 clicks excluded from totals, peakCPS, and app stats
        XCTAssertLessThan(allTime.totalClicks, 20_000)
        XCTAssertEqual(allTime.peakCPS, 0)
        XCTAssertEqual(allTime.filteredAnomalyDays, 1)
        // Valid 4,312 keys on 2026-05-19 and 10-day streak are completely preserved!
        XCTAssertEqual(allTime.currentStreakDays, 10)
        XCTAssertEqual(allTime.totalKeyPresses, 55_712)

        let anomalyCalDay = allTime.calendarDays.first { $0.dateKey == "2026-05-19" }
        XCTAssertEqual(anomalyCalDay?.keyPresses, 4312)
        XCTAssertEqual(anomalyCalDay?.clicks, 0)
        XCTAssertEqual(anomalyCalDay?.filteredAbnormalClicks, 618_089)

        let chrome = allTime.topApps.first { $0.bundleID == "com.google.Chrome" }
        XCTAssertEqual(chrome?.keyPresses, 4312)
        XCTAssertEqual(chrome?.clicks, 0)
    }

    func testRobustHeatmapScaleCapPreventsSingleOutlierFromFlatteningCalendar() {
        var days: [CalendarActivityDay] = (1...20).map { idx in
            CalendarActivityDay(dateKey: String(format: "2026-05-%02d", idx), keyPresses: 3000 + idx * 100, clicks: 800)
        }
        // Add one unusually large legitimate crunch day
        days.append(CalendarActivityDay(dateKey: "2026-05-21", keyPresses: 45_000, clicks: 8000))

        let cap = KeyStatsAnomalyFilter.robustHeatmapScaleCap(for: days)
        XCTAssertLessThan(cap, 10_000)
        XCTAssertGreaterThanOrEqual(cap, 5000)
    }

    func testKeyStatsAnomalyFilterHandlesIntMaxOverflowAndNegativeImportedCountersSafely() {
        var extreme = DailyKeyStatsRecord(dateKey: "2026-05-19")
        extreme.keyPresses = Int.max
        extreme.leftClicks = 60_000
        extreme.mouseDistancePx = .nan
        extreme.scrollDistancePx = -.infinity

        let baseline = KeyStatsAnomalyBaseline(days: [extreme])
        let sanitizedExtreme = KeyStatsAnomalyFilter.sanitizeDay(extreme, baseline: baseline)
        XCTAssertEqual(sanitizedExtreme.record.keyPresses, 0)
        XCTAssertEqual(sanitizedExtreme.filteredAbnormalKeys, Int.max)
        XCTAssertEqual(sanitizedExtreme.record.mouseDistancePx, 0)
        XCTAssertEqual(sanitizedExtreme.record.scrollDistancePx, 0)
        XCTAssertTrue(sanitizedExtreme.hadDistanceAnomaly)

        var negative = DailyKeyStatsRecord(dateKey: "2026-05-20")
        negative.keyPresses = -500
        negative.leftClicks = -100
        negative.rightClicks = 25
        negative.hourlyKeys[0] = -40
        let sanitizedNegative = KeyStatsAnomalyFilter.sanitizeDay(negative, baseline: KeyStatsAnomalyBaseline(days: []))
        XCTAssertEqual(sanitizedNegative.record.keyPresses, 0)
        XCTAssertEqual(sanitizedNegative.record.leftClicks, 0)
        XCTAssertEqual(sanitizedNegative.record.rightClicks, 25)
        XCTAssertEqual(sanitizedNegative.record.hourlyKeys[0], 0)
    }
}
