import AppKit
import CoreGraphics
import Foundation
import XCTest
@testable import WordTailCore

private struct MockSpellCompleter: SpellCompleting {
    let handler: (String, String) -> [String]

    func completions(forPartialWordRange range: NSRange, in string: String, language: String) -> [String] {
        let prefix = (string as NSString).substring(with: range)
        return handler(prefix, string)
    }
}

final class WordCompleterTests: XCTestCase {
    private func makeTempHistory() -> UserHistoryStore {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailTests-\(UUID().uuidString)", isDirectory: true)
        return UserHistoryStore(fileURL: tempDir.appendingPathComponent("accepted.json"))
    }

    func testRealSystemSpellCompleterGrammarAndSingleWord() throws {
        let completer = WordCompleter(historyStore: makeTempHistory())

        let match1 = completer.complete(textBeforeCursor: "I major in computer science and I kn")
        XCTAssertEqual(match1, CompletionMatch(prefix: "kn", fullWord: "know", suffix: "ow"))

        let match2 = completer.complete(textBeforeCursor: "She kn")
        XCTAssertEqual(match2, CompletionMatch(prefix: "kn", fullWord: "knows", suffix: "ows"))

        let match3 = try XCTUnwrap(completer.complete(textBeforeCursor: "quantitative inv"))
        XCTAssertEqual(match3.prefix, "inv")
        XCTAssertFalse(match3.suffix.isEmpty)
        XCTAssertTrue(match3.fullWord.allSatisfy(\.isLetter))
        XCTAssertEqual(match3.fullWord, match3.prefix + match3.suffix)
    }

    func testCandidateCyclingReturnsMultipleSingleWordMatches() {
        let completer = WordCompleter(historyStore: makeTempHistory())
        let list = completer.candidates(textBeforeCursor: "Let us study quantit", limit: 5)
        XCTAssertGreaterThanOrEqual(list.count, 2)
        XCTAssertTrue(list.contains(where: { $0.fullWord == "quantitative" }))
    }

    func testTechLexiconAndCustomPinnedVocabulary() {
        let history = makeTempHistory()
        let emptySpell = MockSpellCompleter { _, _ in [] }
        let completer = WordCompleter(spellCompleter: emptySpell, historyStore: history, enableTechLexicon: true)

        // Built-in Tech/AI lexicon matches "typescr" -> "typescript"
        let ts = completer.complete(textBeforeCursor: "migrate to typescr")
        XCTAssertEqual(ts, CompletionMatch(prefix: "typescr", fullWord: "typescript", suffix: "ipt"))

        // Custom pinned word always ranks #1 and adapts cleanly to both TitleCase and lowercase prefixes
        XCTAssertTrue(history.addCustomWord("OpenBot", persistAsync: false))
        XCTAssertEqual(
            completer.complete(textBeforeCursor: "launch OpenB"),
            CompletionMatch(prefix: "OpenB", fullWord: "OpenBot", suffix: "ot")
        )
        XCTAssertEqual(
            completer.complete(textBeforeCursor: "launch openb"),
            CompletionMatch(prefix: "openb", fullWord: "openbot", suffix: "ot")
        )
    }

    func testSmartTrailingSpaceGuard() {
        XCTAssertTrue(WordCompleter.shouldAppendTrailingSpace(charAfterCursor: nil))
        XCTAssertTrue(WordCompleter.shouldAppendTrailingSpace(charAfterCursor: "\n"))
        XCTAssertFalse(WordCompleter.shouldAppendTrailingSpace(charAfterCursor: " "))
        XCTAssertFalse(WordCompleter.shouldAppendTrailingSpace(charAfterCursor: "."))
        XCTAssertFalse(WordCompleter.shouldAppendTrailingSpace(charAfterCursor: ","))
    }

    func testCasePreservationForSentenceStartAndAllCaps() {
        let mock = MockSpellCompleter { _, _ in ["quantitative", "quantity"] }
        let completer = WordCompleter(spellCompleter: mock, historyStore: makeTempHistory())

        let titleMatch = completer.complete(textBeforeCursor: "Quantit")
        XCTAssertEqual(titleMatch, CompletionMatch(prefix: "Quantit", fullWord: "Quantitative", suffix: "ative"))

        let capsMatch = completer.complete(textBeforeCursor: "QUANTIT")
        XCTAssertEqual(capsMatch, CompletionMatch(prefix: "QUANTIT", fullWord: "QUANTITATIVE", suffix: "ATIVE"))
    }

    func testWordBoundaryPreventsMidWordOverlap() {
        let completer = WordCompleter(historyStore: makeTempHistory())

        XCTAssertNil(completer.complete(textBeforeCursor: "I kn", charAfterCursor: "o"))

        let beforePeriod = completer.complete(textBeforeCursor: "I kn", charAfterCursor: ".")
        XCTAssertEqual(beforePeriod?.suffix, "ow")
    }

    func testIgnoresURLsPathsFlagsAndSnakeCase() {
        let completer = WordCompleter(historyStore: makeTempHistory())

        XCTAssertNil(completer.complete(textBeforeCursor: "https://git"))
        XCTAssertNil(completer.complete(textBeforeCursor: "/usr/lo"))
        XCTAssertNil(completer.complete(textBeforeCursor: "--ver"))
        XCTAssertNil(completer.complete(textBeforeCursor: "user_na"))
        XCTAssertNil(completer.complete(textBeforeCursor: "alice@gm"))
    }

    func testSkipsPossessiveAndSingleCharSuffixes() {
        let mock = MockSpellCompleter { _, _ in ["knows", "colleague's", "colleague"] }
        let completer = WordCompleter(spellCompleter: mock, historyStore: makeTempHistory(), enableTechLexicon: false)

        let shortMock = MockSpellCompleter { _, _ in ["knows"] }
        let shortCompleter = WordCompleter(spellCompleter: shortMock, historyStore: makeTempHistory(), enableTechLexicon: false)
        XCTAssertNil(shortCompleter.complete(textBeforeCursor: "know"))

        let match = completer.complete(textBeforeCursor: "my colleag")
        XCTAssertEqual(match, CompletionMatch(prefix: "colleag", fullWord: "colleague", suffix: "ue"))
    }

    func testCapitalizesBeforeCommaAfterSentenceAndReturn() throws {
        let bufferedContext = ObviousTypoCorrector.sentenceContextAfterReturn("The clickable part is below there.") + "also"
        let target = try XCTUnwrap(ObviousTypoCorrector.extractPunctuationOrSpaceTarget(
            rollingBuffer: bufferedContext,
            typedDelimiter: ","
        ))
        let context = ObviousTypoCorrector.sentenceContext(
            forWord: target.word,
            liveContext: "also",
            bufferedContext: target.bufferUpToWord
        )
        let replacement = ObviousTypoCorrector.spaceReplacement(
            forWord: target.word,
            lineContextIncludingWord: context,
            autoCorrectTypos: false,
            autoCapitalizeSentences: true,
            habitTracker: nil,
            historyStore: nil,
            validWordChecker: { $0 == "also" }
        )
        XCTAssertEqual(replacement.map { $0 + target.outputDelimiter }, "Also,")

        XCTAssertEqual(ObviousTypoCorrector.sentenceContextAfterReturn("The clickable part is below"), "\n")
        XCTAssertEqual(ObviousTypoCorrector.sentenceContextAfterReturn("Examples, e.g."), "\n")
        XCTAssertEqual(ObviousTypoCorrector.sentenceContext(
            forWord: "also",
            liveContext: "I also",
            bufferedContext: bufferedContext
        ), "I also")
    }

    func testCapitalizesWhenPreviousParagraphWasNotTypedInWordTail() throws {
        let target = try XCTUnwrap(ObviousTypoCorrector.extractPunctuationOrSpaceTarget(
            rollingBuffer: "also",
            typedDelimiter: ","
        ))
        let context = ObviousTypoCorrector.sentenceContext(
            forFirstWord: target.word,
            paragraphPrefix: "also",
            readPreviousTail: { "card.\n" }
        )
        XCTAssertEqual(context, "card.\nalso")
        let replacement = ObviousTypoCorrector.spaceReplacement(
            forWord: target.word,
            lineContextIncludingWord: context,
            autoCorrectTypos: false,
            autoCapitalizeSentences: true,
            habitTracker: nil,
            historyStore: nil,
            validWordChecker: { $0 == "also" }
        )
        XCTAssertEqual(replacement.map { $0 + target.outputDelimiter }, "Also,")

        for previousTail in ["card", "e.g."] {
            let continuation = ObviousTypoCorrector.sentenceContext(
                forFirstWord: "also",
                paragraphPrefix: "also",
                readPreviousTail: { previousTail }
            )
            XCTAssertFalse(ObviousTypoCorrector.isWordAtSentenceStart(word: "also", inContextBeforeCursor: continuation))
        }
        XCTAssertNil(ObviousTypoCorrector.sentenceContext(
            forFirstWord: "also",
            paragraphPrefix: "we also",
            readPreviousTail: {
                XCTFail("No lookback needed within the paragraph")
                return nil
            }
        ))
    }

    func testPersonalHistoryBoostOverridesDefaultOrder() {
        let history = makeTempHistory()
        let mock = MockSpellCompleter { _, _ in ["quantities", "quantitative"] }
        let completer = WordCompleter(spellCompleter: mock, historyStore: history, enableTechLexicon: false)

        let initial = completer.complete(textBeforeCursor: "Let us study quantit")
        XCTAssertEqual(initial, CompletionMatch(prefix: "quantit", fullWord: "quantities", suffix: "ies"))

        history.recordAcceptance(of: "quantitative", persistAsync: false)
        let boosted = completer.complete(textBeforeCursor: "Let us study quantit")
        XCTAssertEqual(boosted, CompletionMatch(prefix: "quantit", fullWord: "quantitative", suffix: "ative"))
    }

    func testScreenGeometryBaselineInvariantUnderBottomLineSpacing() {
        let font = NSFont.systemFont(ofSize: 14)
        let glyphH = font.ascender - font.descender
        let exactRect = CGRect(x: 300, y: 200, width: 9, height: glyphH)
        let spacedRect = CGRect(x: 300, y: 200, width: 9, height: 24)

        let pExact = ScreenGeometry.baselinePlacement(forAXCharRect: exactRect, primaryScreenHeight: 1080, font: font)
        let pSpaced = ScreenGeometry.baselinePlacement(forAXCharRect: spacedRect, primaryScreenHeight: 1080, font: font)
        XCTAssertEqual(pExact.anchorX, 309)
        XCTAssertEqual(pExact.baselineY, pSpaced.baselineY, accuracy: 0.01)

        let tightChromiumRect = CGRect(x: 300, y: 200, width: 9, height: 14)
        let pTight = ScreenGeometry.baselinePlacement(forAXCharRect: tightChromiumRect, primaryScreenHeight: 1080, font: font)
        XCTAssertGreaterThan(pTight.baselineY, 1080 - 200 - font.ascender)
    }

    func testScreenGeometrySymmetricBaselineInvariantUnderCSSLineHeightAndSmoothFontEstimate() {
        let font = NSFont.systemFont(ofSize: 14)
        let primaryH: CGFloat = 1080
        let centerCocoaY: CGFloat = 500

        var baselines: [CGFloat] = []
        for height in [CGFloat(18.0), CGFloat(21.0), CGFloat(26.0)] {
            let axTopCocoa = centerCocoaY + height * 0.5
            let axOriginY = primaryH - axTopCocoa
            let rect = CGRect(x: 300, y: axOriginY, width: 9, height: height)
            let placement = ScreenGeometry.baselinePlacement(
                forAXCharRect: rect,
                primaryScreenHeight: primaryH,
                font: font,
                lineSpacingBias: .symmetric
            )
            baselines.append(placement.baselineY)
        }
        XCTAssertEqual(baselines[0], baselines[1], accuracy: 0.01)
        XCTAssertEqual(baselines[1], baselines[2], accuracy: 0.01)

        XCTAssertEqual(ScreenGeometry.estimatedFontSize(forLineHeight: 16.5), 13.25, accuracy: 1e-9)
        XCTAssertEqual(ScreenGeometry.estimatedFontSize(forLineHeight: 17.5), 14.0, accuracy: 1e-9)
    }

    func testExtractAXFontSkipsLeadingAttachments() {
        let attr = NSMutableAttributedString(string: "\u{FFFC}W")
        attr.addAttribute(
            NSAttributedString.Key("AXFont"),
            value: ["AXFontSize": NSNumber(value: 14.0), "AXFontName": ".AppleSystemUIFont"],
            range: NSRange(location: 1, length: 1)
        )
        let extracted = ScreenGeometry.extractAXFont(from: attr)
        XCTAssertNotNil(extracted)
        XCTAssertEqual(extracted?.pointSize ?? 0, 14.0, accuracy: 0.01)

        XCTAssertNil(ScreenGeometry.extractAXFont(from: NSAttributedString(string: "")))
        XCTAssertNil(ScreenGeometry.extractAXFont(from: NSAttributedString(string: "\u{FFFC}")))
    }

    func testPersonalBigramsAndSentenceBoundaryIsolation() {
        let history = makeTempHistory()
        let mock = MockSpellCompleter { _, _ in ["really", "recent", "request", "reason"] }
        let completer = WordCompleter(spellCompleter: mock, historyStore: history, enableTechLexicon: false)

        // Default order before learning bigram
        XCTAssertEqual(completer.complete(textBeforeCursor: "pull re")?.fullWord, "really")

        // Learn "pull -> request" passively from natural typing
        history.recordNaturalWordUsage(word: "request", previousWord: "pull", bundleID: "com.openai.codex", persistAsync: false)

        // After "pull ", "re" ranks "request" #1!
        let bigramMatch = completer.complete(textBeforeCursor: "open a pull re")
        XCTAssertEqual(bigramMatch, CompletionMatch(prefix: "re", fullWord: "request", suffix: "quest"))
        XCTAssertEqual(bigramMatch?.previousWord, "pull")

        // Sentence boundary ("pull. re") must NOT trigger the "pull" bigram
        XCTAssertEqual(completer.complete(textBeforeCursor: "push and pull. re")?.fullWord, "really")
    }

    func testPerAppVocabularyAffinitySeparatesCodeChatFromMail() {
        let history = makeTempHistory()
        let mock = MockSpellCompleter { _, _ in ["impact", "important", "implementation"] }
        let completer = WordCompleter(spellCompleter: mock, historyStore: history, enableTechLexicon: false)

        history.recordAcceptance(of: "implementation", previousWord: nil, bundleID: "com.openai.codex", persistAsync: false)
        history.recordAcceptance(of: "important", previousWord: nil, bundleID: "com.apple.mail", persistAsync: false)

        XCTAssertEqual(
            completer.complete(textBeforeCursor: "check the imp", bundleID: "com.openai.codex")?.fullWord,
            "implementation"
        )
        XCTAssertEqual(
            completer.complete(textBeforeCursor: "check the imp", bundleID: "com.apple.mail")?.fullWord,
            "important"
        )
    }

    func testTypingHabitTrackerTypoTrapsBurstWPMAndPrivacyGuard() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailHabits-\(UUID().uuidString)", isDirectory: true)
        var simulatedTime = Date(timeIntervalSince1970: 1_700_000_000)
        let validSet: Set<String> = ["definitely", "receive", "actually", "pull", "request"]

        let tracker = TypingHabitTracker(
            fileURL: tempDir.appendingPathComponent("insights.json"),
            nowProvider: { simulatedTime },
            validWordChecker: { validSet.contains($0.lowercased()) }
        )
        let history = UserHistoryStore(fileURL: tempDir.appendingPathComponent("accepted.json"))
        let mock = MockSpellCompleter { _, _ in ["define", "definition", "definitely"] }
        let completer = WordCompleter(spellCompleter: mock, historyStore: history, habitTracker: tracker, enableTechLexicon: false)

        // 1. Simulate mistyping "definately", backspacing "ately", and finishing "definitely "
        for ch in "definately" {
            simulatedTime.addTimeInterval(0.14)
            tracker.recordTypedCharacters(String(ch), bundleID: "com.apple.Notes", persistAsync: false)
        }
        for _ in 0..<5 {
            simulatedTime.addTimeInterval(0.10)
            tracker.recordBackspace()
        }
        var lastOutcome: WordCompletionOutcome?
        for ch in "itely " {
            simulatedTime.addTimeInterval(0.14)
            if let out = tracker.recordTypedCharacters(String(ch), bundleID: "com.apple.Notes", persistAsync: false) {
                lastOutcome = out
            }
        }

        XCTAssertEqual(lastOutcome?.word, "definitely")
        XCTAssertEqual(lastOutcome?.detectedTypoMistype, "definately")

        // Typo trap automatically boosts "definitely" to #1 ahead of "define" / "definition"!
        XCTAssertEqual(completer.complete(textBeforeCursor: "I defi")?.fullWord, "definitely")

        // 2. Privacy check: non-dictionary / secret token mistypes must NEVER be stored
        for ch in "mySecretKey" {
            simulatedTime.addTimeInterval(0.12)
            tracker.recordTypedCharacters(String(ch), bundleID: "com.apple.Notes", persistAsync: false)
        }
        tracker.recordBackspace()
        let rejected = tracker.recordTypedCharacters("z ", bundleID: "com.apple.Notes", persistAsync: false)
        XCTAssertNil(rejected)

        // 3. Suggestion opportunity deduplication + Tab acceptance + IME switch
        tracker.recordSuggestionShownOncePerWord()
        tracker.recordSuggestionShownOncePerWord() // duplicate within same word stem ignored
        _ = tracker.recordTabAccepted(
            fullWord: "actually",
            insertedText: "ally ",
            previousWordFromContext: nil,
            bundleID: "com.apple.Notes",
            persistAsync: false
        )
        tracker.recordIMESwitch(persistAsync: false)

        let snap = tracker.snapshot()
        XCTAssertEqual(snap.typoTraps.count, 1)
        XCTAssertEqual(snap.typoTraps.first?.word, "definitely")
        XCTAssertEqual(snap.typoTraps.first?.commonMistype, "definately")
        XCTAssertEqual(snap.tabsAccepted, 1)
        XCTAssertEqual(snap.suggestionsShown, 1)
        XCTAssertEqual(snap.hitRatePercent, 100)
        XCTAssertEqual(snap.charactersSaved, 5)
        XCTAssertGreaterThan(snap.averageBurstWPM, 40)
        XCTAssertEqual(snap.imeSwitches, 1)
        XCTAssertTrue(snap.fillerHabits.contains(where: { $0.word == "actually" }))
    }

    func testTypingHabitTrackerRecordsNonRomanChineseCadenceWithoutPollutingEnglishWords() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailChineseHabits-\(UUID().uuidString)", isDirectory: true)
        var simulatedTime = Date(timeIntervalSince1970: 1_700_000_000)
        let tracker = TypingHabitTracker(
            fileURL: tempDir.appendingPathComponent("insights.json"),
            nowProvider: { simulatedTime },
            validWordChecker: { _ in true }
        )

        // Simulate a Chinese Pinyin burst (letters + candidate space commits + 2 backspaces)
        for i in 0..<18 {
            simulatedTime.addTimeInterval(0.18)
            tracker.recordNonRomanCadence(isBackspace: false, isBoundaryKey: (i == 5 || i == 11 || i == 17), persistAsync: false)
        }
        simulatedTime.addTimeInterval(0.15)
        tracker.recordNonRomanCadence(isBackspace: true, persistAsync: false)
        simulatedTime.addTimeInterval(0.15)
        tracker.recordNonRomanCadence(isBackspace: true, persistAsync: false)

        // Flush burst by resetting session context
        tracker.resetSessionContext()

        let snap = tracker.snapshot()
        XCTAssertEqual(snap.totalTypedLetters, 15)
        XCTAssertEqual(snap.totalBackspaces, 2)
        XCTAssertGreaterThan(snap.peakBurstWPM, 0)
        XCTAssertGreaterThan(snap.averageBurstWPM, 0)
        XCTAssertTrue(snap.typoTraps.isEmpty, "Pinyin cadence must not pollute English typo traps")
        XCTAssertTrue(snap.fillerHabits.isEmpty, "Pinyin cadence must not pollute English filler counts")
        XCTAssertEqual(snap.hourlyBuckets.reduce(0) { $0 + $1.typedLetters }, 15)
        XCTAssertEqual(snap.hourlyBuckets.reduce(0) { $0 + $1.backspaces }, 2)
    }

    func testKeyStatsStoreHardwareTelemetrySecurePrivacyAndExternalImport() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailKeyStats-\(UUID().uuidString)", isDirectory: true)
        let simulatedTime = Date(timeIntervalSince1970: 1_763_500_000)
        let store = KeyStatsStore(
            fileURL: tempDir.appendingPathComponent("keystats.json"),
            nowProvider: { simulatedTime }
        )

        // 1. Normal key press + Cmd+C shortcut + auto-repeat ignored in keyPresses
        store.recordKeyDown(
            keyCode: 8, // C
            rawFlags: CGEventFlags.maskCommand.rawValue,
            isAutoRepeat: false,
            isSecureInput: false,
            isRomanLayout: true,
            appBundleID: "com.openai.codex",
            appName: "Codex"
        )
        store.recordKeyDown(
            keyCode: 0, // A (auto-repeat)
            rawFlags: 0,
            isAutoRepeat: true,
            isSecureInput: false,
            isRomanLayout: true,
            appBundleID: "com.openai.codex",
            appName: "Codex"
        )

        // 2. Secure input (password field): counts total keystroke anonymously without leaking letter identity into heatmap!
        store.recordKeyDown(
            keyCode: 35, // P
            rawFlags: 0,
            isAutoRepeat: false,
            isSecureInput: true,
            isRomanLayout: true,
            appBundleID: "com.apple.Safari",
            appName: "Safari"
        )

        // 3. Mouse clicks, mouse movement, and scroll distance
        store.recordMouseClick(button: .left, appBundleID: "com.openai.codex", appName: "Codex")
        store.recordMouseMove(to: CGPoint(x: 100, y: 100))
        store.recordMouseMove(to: CGPoint(x: 500, y: 400)) // +500 px
        store.recordScroll(deltaX: 0, deltaY: 1000, appBundleID: "com.openai.codex", appName: "Codex")
        store.flushNow()

        let today = store.snapshot(for: .today)
        XCTAssertEqual(today.totalKeyPresses, 2)
        XCTAssertEqual(today.totalClicks, 1)
        XCTAssertEqual(today.keyHeatmap["C"], 1)
        XCTAssertNil(today.keyHeatmap["P"]) // password character never recorded in heatmap!
        XCTAssertEqual(today.topShortcuts.first, RankedCountItem(label: "⌘C", count: 1))
        XCTAssertGreaterThan(today.mouseDistanceMeters, 0.12)
        XCTAssertGreaterThan(today.scrollDistanceMeters, 0.25)

        // 4. Native export + external `debugtheworldbot/keyStats` JSON import compatibility
        let externalJSON = """
        {
          "version": 1,
          "history": {
            "2026-11-10": {
              "keyPresses": 3200,
              "keyPressCounts": { "Space": 600, "Cmd+V": 45, "Delete": 120 },
              "leftClicks": 410,
              "rightClicks": 30,
              "mouseDistance": 100000,
              "scrollDistance": 50000,
              "peakKPS": 11,
              "appStats": {
                "com.apple.Notes": {
                  "bundleId": "com.apple.Notes",
                  "displayName": "Notes",
                  "keyPresses": 1200,
                  "leftClicks": 90,
                  "scrollDistance": 8000
                }
              }
            }
          }
        }
        """.data(using: .utf8)!

        let importedDays = try store.importJSONData(externalJSON, merge: true)
        XCTAssertEqual(importedDays, 1)

        let allTime = store.snapshot(for: .allTime)
        XCTAssertEqual(allTime.totalKeyPresses, 3202)
        XCTAssertEqual(allTime.totalClicks, 441)
        XCTAssertTrue(allTime.topShortcuts.contains(RankedCountItem(label: "⌘V", count: 45)))
        XCTAssertTrue(allTime.topApps.contains(where: { $0.bundleID == "com.apple.Notes" && $0.keyPresses == 1200 }))
    }

    func testContractionsSentenceCapitalizationAndDeveloperSafeGuards() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailTypo-\(UUID().uuidString)", isDirectory: true)
        let adaptive = AdaptiveCorrectionStore(fileURL: tempDir.appendingPathComponent("adaptive.json"))
        let validWords: Set<String> = ["hello", "world", "next", "lets", "the", "know", "definitely"]

        // 1. Contractions & joined-word patterns ("im" -> "I'm", "dont" -> "don't", "alot" -> "a lot")
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "im",
                lineContextIncludingWord: "so im",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            ),
            "I'm"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "dont",
                lineContextIncludingWord: "we dont",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            ),
            "don't"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "alot",
                lineContextIncludingWord: "thanks alot",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            ),
            "a lot"
        )

        // 2. Sentence-start capitalization (2-letter "do", "hello", after period) + standalone "i" + context-aware "lets" -> "Let's"
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "do",
                lineContextIncludingWord: "do",
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil
            ),
            "Do"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "hello",
                lineContextIncludingWord: "hello",
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            ),
            "Hello"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "next",
                lineContextIncludingWord: "All done. next",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            ),
            "Next"
        )
        // Soft-wrapped line or plain newline WITHOUT period ("...behind the back of a word\nrather") must NEVER capitalize!
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "rather",
                lineContextIncludingWord: "just behind the back of a word\nrather",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { _ in true }
            )
        )
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "rather",
                lineContextIncludingWord: "just behind the back of a word rather",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { _ in true }
            )
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "teh",
                lineContextIncludingWord: "teh",
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            ),
            "The"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "i",
                lineContextIncludingWord: "think i",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            ),
            "I"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "lets",
                lineContextIncludingWord: "lets",
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            ),
            "Let's"
        )
        // Mid-sentence "lets" ("it lets") must stay untouched!
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "lets",
                lineContextIncludingWord: "it lets",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            )
        )

        // 3. Abbreviations ("e.g. "), mid-sentence words, CLI commands ("git"), and camelCase ("macOS") stay untouched!
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "next",
                lineContextIncludingWord: "see e.g. next",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { validWords.contains($0) }
            )
        )
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "git",
                lineContextIncludingWord: "git",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { _ in true }
            )
        )
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "macOS",
                lineContextIncludingWord: "macOS",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { _ in true }
            )
        )
    }

    func testBuiltInBrandAndProseTypoCorrectionsAtWordBoundaries() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailTypo-\(UUID().uuidString)", isDirectory: true)
        let adaptive = AdaptiveCorrectionStore(fileURL: tempDir.appendingPathComponent("adaptive.json"))

        func replacement(in buffer: String, delimiter: String, enabled: Bool = true) -> String? {
            guard let target = ObviousTypoCorrector.extractPunctuationOrSpaceTarget(
                rollingBuffer: buffer,
                typedDelimiter: delimiter
            ) else { return nil }
            return ObviousTypoCorrector.spaceReplacement(
                forWord: target.word,
                lineContextIncludingWord: target.bufferUpToWord,
                autoCorrectTypos: enabled,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil
            )
        }

        for typo in ["chtagpt", "Chtagpt", "ChtaGPT", "ChatGTP", "chatgtp", "chagpt", "chatgbt", "chatgptt"] {
            XCTAssertEqual(replacement(in: "ask \(typo)", delimiter: " "), "ChatGPT", typo)
            XCTAssertEqual(replacement(in: "ask \(typo)", delimiter: ","), "ChatGPT", typo)
        }
        XCTAssertEqual(replacement(in: "ask chtagpt.", delimiter: " "), "ChatGPT")
        XCTAssertEqual(replacement(in: "ask chatgpt", delimiter: " "), "ChatGPT")
        XCTAssertEqual(replacement(in: "built by OpneAI", delimiter: " "), "OpenAI")
        XCTAssertEqual(replacement(in: "hosted on githbu", delimiter: " "), "GitHub")
        XCTAssertEqual(replacement(in: "use airpdos", delimiter: " "), "AirPods")
        XCTAssertEqual(replacement(in: "send via imessage", delimiter: " "), "iMessage")
        XCTAssertEqual(replacement(in: "Imessage", delimiter: " "), "iMessage")
        XCTAssertEqual(replacement(in: "send an imesage", delimiter: " "), "iMessage")
        XCTAssertEqual(replacement(in: "sync with icloud", delimiter: " "), "iCloud")
        XCTAssertEqual(replacement(in: "call on facetime", delimiter: " "), "FaceTime")
        XCTAssertNil(replacement(in: "send via iMessage", delimiter: " "))
        XCTAssertEqual(replacement(in: "this exmaple", delimiter: " "), "example")
        XCTAssertEqual(replacement(in: "send a reqeust", delimiter: ","), "request")
        XCTAssertEqual(replacement(in: "a new dependecy", delimiter: " "), "dependency")

        for text in ["ask ChatGPT", "use useState", "view https://chtagpt", "edit tool_chtagpt", "see chtagpt.com"] {
            XCTAssertNil(replacement(in: text, delimiter: " "), text)
        }
        XCTAssertNil(replacement(in: "ask chtagpt", delimiter: " ", enabled: false))

        let completer = WordCompleter(
            spellCompleter: MockSpellCompleter { _, _ in [] },
            historyStore: makeTempHistory()
        )
        let suggestion = try XCTUnwrap(completer.complete(textBeforeCursor: "ask chtagpt"))
        XCTAssertEqual(suggestion.fullWord, "ChatGPT")
        XCTAssertTrue(suggestion.isTypoCorrection)

        adaptive.recordUndo(forTrigger: "chtagpt", persistAsync: false)
        XCTAssertTrue(adaptive.recordUndo(forTrigger: "chtagpt", persistAsync: false))
        XCTAssertNil(replacement(in: "ask chtagpt", delimiter: " "))
        XCTAssertTrue(adaptive.addCustomRule(trigger: "chtagpt", replacement: "my assistant", persistAsync: false))
        XCTAssertEqual(replacement(in: "ask chtagpt", delimiter: " "), "my assistant")
    }

    func testLearnableAutoCorrectPositiveGraduationNegativeUndoMutingAndInlineTabFix() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailLearn-\(UUID().uuidString)", isDirectory: true)
        let adaptive = AdaptiveCorrectionStore(fileURL: tempDir.appendingPathComponent("adaptive.json"))
        let history = UserHistoryStore(fileURL: tempDir.appendingPathComponent("accepted.json"))
        let emptySpell = MockSpellCompleter { _, _ in [] }
        let completer = WordCompleter(
            spellCompleter: emptySpell,
            historyStore: history,
            adaptiveStore: adaptive,
            enableTechLexicon: false,
            enableInlineTypoFix: true
        )

        // 1. Inline Tab fix catches partial/full mistypes ("definatel" -> "definitely") with minimal-diff edit!
        let inlineFix = completer.complete(textBeforeCursor: "I definatel")
        XCTAssertEqual(inlineFix?.fullWord, "definitely")
        XCTAssertEqual(inlineFix?.isTypoCorrection, true)
        XCTAssertEqual(inlineFix?.replacementDeleteCount, 4) // deletes "atel"
        XCTAssertEqual(inlineFix?.suffix, "itely")           // inserts "itely"

        // 2. Positive self-learning: observing a multi-edit personal mistype ("fnctn" -> "function") twice graduates it to Space auto-correct!
        XCTAssertNil(ObviousTypoCorrector.spaceAutoCorrection(forWord: "fnctn", adaptiveStore: adaptive, habitTracker: nil, historyStore: history))
        adaptive.recordObservedCorrection(mistype: "fnctn", corrected: "function", persistAsync: false)
        adaptive.recordObservedCorrection(mistype: "fnctn", corrected: "function", persistAsync: false)
        XCTAssertEqual(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "fnctn", adaptiveStore: adaptive, habitTracker: nil, historyStore: history),
            "function"
        )

        // 3. Negative self-learning: undoing "cant" -> "can't" twice with Backspace mutes "cant" automatically!
        XCTAssertEqual(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "cant", adaptiveStore: adaptive, habitTracker: nil, historyStore: history),
            "can't"
        )
        XCTAssertFalse(adaptive.recordUndo(forTrigger: "cant", persistAsync: false))
        XCTAssertTrue(adaptive.recordUndo(forTrigger: "cant", persistAsync: false))
        XCTAssertNil(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "cant", adaptiveStore: adaptive, habitTracker: nil, historyStore: history)
        )

        // 4. Custom shorthand rule ("omw" -> "on my way") works on both Tab and Space
        XCTAssertTrue(adaptive.addCustomRule(trigger: "omw", replacement: "on my way", persistAsync: false))
        XCTAssertEqual(completer.complete(textBeforeCursor: "hey omw")?.fullWord, "on my way")
        XCTAssertEqual(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "omw", adaptiveStore: adaptive, habitTracker: nil, historyStore: history),
            "on my way"
        )
    }

    func testMidSentenceInsertionDirectlyAgainstFollowingWordWithoutRearSpace() {
        let completer = WordCompleter(historyStore: makeTempHistory())

        // Inserting "kn" directly against "the" ("I want to kn|the answer" — space in front, NO space in rear):
        let inserted = completer.complete(
            textBeforeCursor: "I want to kn",
            charAfterCursor: "t",
            textAfterCursorOnLine: "the answer"
        )
        XCTAssertEqual(inserted, CompletionMatch(prefix: "kn", fullWord: "know", suffix: "ow"))
        // Accepting with Tab must append a separating space before "the" even if appendSpacePreference is false!
        XCTAssertTrue(WordCompleter.shouldAppendSpaceOnTab(charAfterCursor: "t", appendSpacePreference: false))

        // Whereas cursor inside a single existing word ("I kn|ow") must STILL stay silent!
        let insideSingleWord = completer.complete(
            textBeforeCursor: "I kn",
            charAfterCursor: "o",
            textAfterCursorOnLine: "ow"
        )
        XCTAssertNil(insideSingleWord)
    }

    func testConservativeMultiWordPhraseIdiomsLearningPrivacyAndPartialWordSplit() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailPhrases-\(UUID().uuidString)", isDirectory: true)
        let phraseFile = tempDir.appendingPathComponent("learned_phrases.json")
        let predictor = PhrasePredictor(fileURL: phraseFile)
        let completer = WordCompleter(
            historyStore: makeTempHistory(),
            phrasePredictor: predictor,
            enablePhrasePrediction: true
        )

        // 1. Built-in high-certainty idioms after Space ("as far " -> "as I'm concerned", "on the other " -> "hand")
        let asFar = completer.candidates(textBeforeCursor: "as far ", limit: 3)
        XCTAssertEqual(asFar.first, CompletionMatch(prefix: "", fullWord: "as I'm concerned", suffix: "as I'm concerned"))
        XCTAssertTrue(asFar.map(\.fullWord).contains("as I know"))

        // Mid-word 1-letter continuation ("as far a" -> "as I'm concerned")
        let asFarMid = completer.complete(textBeforeCursor: "as far a")
        XCTAssertEqual(asFarMid, CompletionMatch(prefix: "a", fullWord: "as I'm concerned", suffix: "s I'm concerned"))

        // Partial 1-word acceptance (`⌥ →`) splits cleanly word-by-word!
        let step1 = PhrasePredictor.splitFirstWord(of: "as I'm concerned")
        XCTAssertEqual(step1.acceptedChunk, "as ")
        XCTAssertEqual(step1.remainingPhrase, "I'm concerned")
        let step2 = PhrasePredictor.splitFirstWord(of: step1.remainingPhrase ?? "")
        XCTAssertEqual(step2.acceptedChunk, "I'm ")
        XCTAssertEqual(step2.remainingPhrase, "concerned")

        // 2. Conservative guardrails: generic "in the ", sentence boundary "Hello. far ", and URL "https://as far " stay silent!
        XCTAssertNil(completer.complete(textBeforeCursor: "in the "))
        XCTAssertNil(completer.complete(textBeforeCursor: "Hello. far "))
        XCTAssertNil(completer.complete(textBeforeCursor: "https://as far "))

        // 3. Privacy & self-learning:
        //    - 1st time typing a personal phrase ("in my humble opinion") stays in RAM probation ONLY (no disk file created)!
        for (idx, w) in ["in", "my", "humble", "opinion"].enumerated() {
            predictor.observeCompletedWord(w, endedSentence: idx == 3, persistAsync: false)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: phraseFile.path))
        XCTAssertNil(completer.complete(textBeforeCursor: "in my "))

        //    - 2nd time promotes to disk (`count == 2`), still conservative (waits for 3x)
        for (idx, w) in ["in", "my", "humble", "opinion"].enumerated() {
            predictor.observeCompletedWord(w, endedSentence: idx == 3, persistAsync: false)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: phraseFile.path))
        XCTAssertNil(completer.complete(textBeforeCursor: "in my "))

        //    - 3rd time (`count >= 3` & `confidence >= 50%`) activates conservative personal phrase prediction!
        for (idx, w) in ["in", "my", "humble", "opinion"].enumerated() {
            predictor.observeCompletedWord(w, endedSentence: idx == 3, persistAsync: false)
        }
        let learnedMatch = completer.complete(textBeforeCursor: "in my ")
        XCTAssertEqual(learnedMatch?.fullWord, "humble opinion")

        // 4. Custom pinned phrases work immediately!
        XCTAssertTrue(predictor.addCustomPhrase("happy to review this pull request", persistAsync: false))
        XCTAssertEqual(
            completer.complete(textBeforeCursor: "happy to ")?.fullWord,
            "review this pull request"
        )
    }

    func testRuntimeHotPathZeroIPCSpaceGateIndexedLexiconAndSpellCache() {
        // 1. Mid-sentence words preceded by `<word> ` or `<word>, ` skip synchronous AX IPC on Space!
        XCTAssertFalse(
            ObviousTypoCorrector.needsLiveSentenceContextOnSpace(
                forWord: "rather",
                rollingBuffer: "back of a word rather",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true
            )
        )
        XCTAssertFalse(
            ObviousTypoCorrector.needsLiveSentenceContextOnSpace(
                forWord: "im",
                rollingBuffer: "well, im",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true
            )
        )
        // Standalone "i" ("i" -> "I"), CLI safe words ("git"), and already-capitalized words also skip AX IPC!
        XCTAssertFalse(
            ObviousTypoCorrector.needsLiveSentenceContextOnSpace(
                forWord: "i",
                rollingBuffer: "i",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true
            )
        )
        XCTAssertFalse(
            ObviousTypoCorrector.needsLiveSentenceContextOnSpace(
                forWord: "git",
                rollingBuffer: "git",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true
            )
        )

        // 2. First word in fresh buffer ("do") or word right after period ("done. next") DOES request live sentence context!
        XCTAssertTrue(
            ObviousTypoCorrector.needsLiveSentenceContextOnSpace(
                forWord: "do",
                rollingBuffer: "do",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true
            )
        )
        XCTAssertTrue(
            ObviousTypoCorrector.needsLiveSentenceContextOnSpace(
                forWord: "next",
                rollingBuffer: "done. next",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true
            )
        )

        // 3. First-letter indexed TechLexicon & cached spellchecker return consistent results
        let qMatches = TechLexicon.matching(lowercasedPrefix: "quant")
        XCTAssertTrue(qMatches.contains("quantitative"))
        XCTAssertTrue(TypingHabitTracker.defaultValidEnglishWordCheck("sentence"))
        XCTAssertTrue(TypingHabitTracker.defaultValidEnglishWordCheck("sentence")) // cache hit
        XCTAssertFalse(TypingHabitTracker.defaultValidEnglishWordCheck("zzzzqwxk"))
        XCTAssertFalse(TypingHabitTracker.defaultValidEnglishWordCheck("zzzzqwxk")) // negative cache hit

        // 4. General QWERTY / transposition / missing-letter Space auto-correction:
        //    Fixes "aslo" -> "Also" (at sentence start) and "similat" -> "similar", while leaving brand/tech terms ("awesun", "vite", "cuda", "wip") untouched!
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "aslo",
                lineContextIncludingWord: "aslo",
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Also"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "similat",
                lineContextIncludingWord: "check if there any similat",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "similar"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "functoin", adaptiveStore: nil, habitTracker: nil, historyStore: nil),
            "function"
        )
        XCTAssertNil(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "awesun", adaptiveStore: nil, habitTracker: nil, historyStore: nil)
        )
        XCTAssertNil(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "vite", adaptiveStore: nil, habitTracker: nil, historyStore: nil)
        )
        XCTAssertNil(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "cuda", adaptiveStore: nil, habitTracker: nil, historyStore: nil)
        )

        // 5. Contractions & possessives with typed ASCII `'` or Smart Quote `’` at sentence start ("This should be ok? this's" -> "This's")
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "this's",
                lineContextIncludingWord: "This should be ok? this's",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "This's"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "this's",
                lineContextIncludingWord: "This should be ok? this’s",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "This's"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "don't",
                lineContextIncludingWord: "don't",
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Don't"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "today's",
                lineContextIncludingWord: "Done! today's",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Today's"
        )

        // 6. Smart 2nd-word CLI -> Prose promotion ("git status" stays lowercase, while "git is" -> "Git is"!)
        //    + Mixed-case brands ("macos" -> "macOS", "iphone" -> "iPhone") & prose tech nouns ("repo" -> "Repo")
        XCTAssertNil(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "git",
                lineContextIncludingWord: "git",
                isAtDocumentStart: true,
                sliceStartsAtDocumentZero: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            )
        )
        XCTAssertNil(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "status",
                lineContextIncludingWord: "git status",
                isAtDocumentStart: false,
                sliceStartsAtDocumentZero: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            )
        )
        XCTAssertEqual(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "is",
                lineContextIncludingWord: "git is",
                isAtDocumentStart: false,
                sliceStartsAtDocumentZero: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            SpaceTransformResult(replacedSourceSpan: "git is", replacementText: "Git is")
        )
        XCTAssertEqual(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "isnt",
                lineContextIncludingWord: "Done. docker isnt",
                isAtDocumentStart: false,
                sliceStartsAtDocumentZero: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            SpaceTransformResult(replacedSourceSpan: "docker isnt", replacementText: "Docker isn't")
        )
        // Mid-sentence "git is" ("because git is") stays lowercase!
        XCTAssertNil(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "is",
                lineContextIncludingWord: "because git is",
                isAtDocumentStart: false,
                sliceStartsAtDocumentZero: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            )
        )
        // Mixed-case brands ("macos" -> "macOS", "iphone" -> "iPhone") & prose tech nouns ("repo" -> "Repo")
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "macos",
                lineContextIncludingWord: "macos",
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "macOS"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "iphone",
                lineContextIncludingWord: "my iphone",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "iPhone"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "repo",
                lineContextIncludingWord: "repo",
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Repo"
        )

        // 7. Punctuation-delimited starters & contractions ("wow," -> "Wow,", "thanks!" -> "Thanks!", "yes. " -> "Yes. ", while "notes.md" & "e.g. " skip!)
        let commaTarget = ObviousTypoCorrector.extractPunctuationOrSpaceTarget(rollingBuffer: "wow", typedDelimiter: ",")
        XCTAssertEqual(commaTarget?.word, "wow")
        XCTAssertEqual(commaTarget?.outputDelimiter, ",")
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: commaTarget!.word,
                lineContextIncludingWord: commaTarget!.bufferUpToWord,
                isAtDocumentStart: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Wow"
        )

        let dotSpaceTarget = ObviousTypoCorrector.extractPunctuationOrSpaceTarget(rollingBuffer: "yes.", typedDelimiter: " ")
        XCTAssertEqual(dotSpaceTarget?.word, "yes")
        XCTAssertEqual(dotSpaceTarget?.existingTrailingDot, true)

        // Abbreviations ("e.g.") and domain/file dots ("notes.md.") are never extracted as standalone dot-space targets!
        XCTAssertNil(ObviousTypoCorrector.extractPunctuationOrSpaceTarget(rollingBuffer: "e.g.", typedDelimiter: " "))
        XCTAssertNil(ObviousTypoCorrector.extractPunctuationOrSpaceTarget(rollingBuffer: "notes.md", typedDelimiter: "."))

        // 8. Stale Chromium/Electron AX snapshot detection ("Wha" vs "What" overlap guard) + Proper Nouns ("tailscale" -> "Tailscale", "monday" -> "Monday", "california" -> "California")
        XCTAssertTrue(
            ObviousTypoCorrector.isSnapshotBehindRollingBuffer(
                snapshotText: "Wha",
                isFallbackText: false,
                rollingBuffer: "What"
            )
        )
        XCTAssertFalse(
            ObviousTypoCorrector.isSnapshotBehindRollingBuffer(
                snapshotText: "Hello What",
                isFallbackText: false,
                rollingBuffer: "What"
            )
        )

        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "tailscale",
                lineContextIncludingWord: "using tailscale",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Tailscale"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "monday",
                lineContextIncludingWord: "see you monday",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Monday"
        )
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "california",
                lineContextIncludingWord: "in california",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "California"
        )
        // Words that also serve as common lowercase English words ("may", "march", "apple", "swift") stay lowercase mid-sentence!
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "may",
                lineContextIncludingWord: "it may",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            )
        )
    }

    func testConflictFreeMultiDeviceSyncAcrossTwoMacsWithoutDoubleCounting() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailSyncTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sharedSyncFolder = root.appendingPathComponent("iCloudWordTail", isDirectory: true)
        let macADir = root.appendingPathComponent("MacA", isDirectory: true)
        let macBDir = root.appendingPathComponent("MacB", isDirectory: true)
        try FileManager.default.createDirectory(at: macADir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: macBDir, withIntermediateDirectories: true)

        let fixedDate = Date(timeIntervalSince1970: 1_763_540_000)

        let suiteA = "WordTailTestSuiteA-\(UUID().uuidString)"
        let suiteB = "WordTailTestSuiteB-\(UUID().uuidString)"
        let defaultsA = UserDefaults(suiteName: suiteA)!
        let defaultsB = UserDefaults(suiteName: suiteB)!
        defer {
            defaultsA.removePersistentDomain(forName: suiteA)
            defaultsB.removePersistentDomain(forName: suiteB)
        }

        let histA = UserHistoryStore(fileURL: macADir.appendingPathComponent("accepted_words.json"))
        let corrA = AdaptiveCorrectionStore(fileURL: macADir.appendingPathComponent("adaptive_corrections.json"))
        let phrA = PhrasePredictor(fileURL: macADir.appendingPathComponent("learned_phrases.json"))
        let habA = TypingHabitTracker(fileURL: macADir.appendingPathComponent("typing_insights.json"), nowProvider: { fixedDate })
        let statsA = KeyStatsStore(fileURL: macADir.appendingPathComponent("key_stats.json"), nowProvider: { fixedDate })
        let syncA = SyncEngine(
            historyStore: histA,
            adaptiveStore: corrA,
            phrasePredictor: phrA,
            habitTracker: habA,
            keyStatsStore: statsA,
            defaults: defaultsA,
            overrideDeviceID: "mac-a-uuid",
            localCacheURL: macADir.appendingPathComponent("remote_sync_cache.json")
        )

        let histB = UserHistoryStore(fileURL: macBDir.appendingPathComponent("accepted_words.json"))
        let corrB = AdaptiveCorrectionStore(fileURL: macBDir.appendingPathComponent("adaptive_corrections.json"))
        let phrB = PhrasePredictor(fileURL: macBDir.appendingPathComponent("learned_phrases.json"))
        let habB = TypingHabitTracker(fileURL: macBDir.appendingPathComponent("typing_insights.json"), nowProvider: { fixedDate })
        let statsB = KeyStatsStore(fileURL: macBDir.appendingPathComponent("key_stats.json"), nowProvider: { fixedDate })
        let syncB = SyncEngine(
            historyStore: histB,
            adaptiveStore: corrB,
            phrasePredictor: phrB,
            habitTracker: habB,
            keyStatsStore: statsB,
            defaults: defaultsB,
            overrideDeviceID: "mac-b-uuid",
            localCacheURL: macBDir.appendingPathComponent("remote_sync_cache.json")
        )

        // Mac A activity: 4 keystrokes, 1 Tab acceptance, pinned brand "OpenClaw", shorthand "omw -> on my way",
        // custom phrase "let me double check", and 1x mistype repair "recieve -> receive".
        for _ in 0..<4 {
            statsA.recordKeyDown(keyCode: 0, rawFlags: 0, isAutoRepeat: false, isSecureInput: false, isRomanLayout: true, appBundleID: "com.apple.Notes", appName: "Notes")
        }
        _ = habA.recordTabAccepted(fullWord: "quantitative", insertedText: "itative", previousWordFromContext: nil, bundleID: "com.apple.Notes", persistAsync: false)
        XCTAssertTrue(histA.addCustomWord("OpenClaw", persistAsync: false))
        XCTAssertTrue(corrA.addCustomRule(trigger: "omw", replacement: "on my way", persistAsync: false))
        XCTAssertTrue(phrA.addCustomPhrase("let me double check", persistAsync: false))
        corrA.recordObservedCorrection(mistype: "recieve", corrected: "receive", persistAsync: false)

        // Mac B activity: 6 keystrokes, 2 Tab acceptances, and 1x mistype repair "recieve -> receive".
        for _ in 0..<6 {
            statsB.recordKeyDown(keyCode: 1, rawFlags: 0, isAutoRepeat: false, isSecureInput: false, isRomanLayout: true, appBundleID: "com.apple.mail", appName: "Mail")
        }
        _ = habB.recordTabAccepted(fullWord: "idempotent", insertedText: "potent", previousWordFromContext: nil, bundleID: "com.apple.mail", persistAsync: false)
        _ = habB.recordTabAccepted(fullWord: "telemetry", insertedText: "metry", previousWordFromContext: nil, bundleID: "com.apple.mail", persistAsync: false)
        corrB.recordObservedCorrection(mistype: "recieve", corrected: "receive", persistAsync: false)

        // Sync Round 1 -> Round 2 -> Round 3 (proves idempotence & zero exponential double-counting!)
        _ = syncA.enableSync(folderURL: sharedSyncFolder)
        _ = syncB.enableSync(folderURL: sharedSyncFolder)
        for _ in 0..<3 {
            _ = syncA.syncNow()
            _ = syncB.syncNow()
        }

        // 1. KeyStats sum cleanly: 4 (Mac A) + 6 (Mac B) == 10 on BOTH Macs, even after 3 repeated sync rounds!
        XCTAssertEqual(statsA.snapshot(for: .today).totalKeyPresses, 10)
        XCTAssertEqual(statsB.snapshot(for: .today).totalKeyPresses, 10)
        XCTAssertEqual(syncA.statusSnapshot().syncedPeerCount, 1)
        XCTAssertEqual(syncB.statusSnapshot().syncedPeerCount, 1)

        // 2. Typing Insights sum cleanly: 1 (Mac A) + 2 (Mac B) == 3 Tabs accepted on BOTH Macs!
        XCTAssertEqual(habA.snapshot().tabsAccepted, 3)
        XCTAssertEqual(habB.snapshot().tabsAccepted, 3)

        // 3. Custom words, shorthand rules, and custom phrases propagated to Mac B!
        XCTAssertEqual(histB.customPinnedCasing(for: "openclaw"), "OpenClaw")
        XCTAssertEqual(corrB.customOrLearnedReplacement(for: "omw"), "on my way")
        XCTAssertEqual(phrB.predictAfterSpace(precedingWords: ["let", "me"]).first, "double check")

        // 4. Cross-Mac learned typo graduation: 1x on Mac A + 1x on Mac B == 2x graduated on BOTH Macs!
        XCTAssertEqual(corrA.customOrLearnedReplacement(for: "recieve"), "receive")
        XCTAssertEqual(corrB.customOrLearnedReplacement(for: "recieve"), "receive")

        // 5. Last-Write-Wins deletion tombstone: deleting "OpenClaw" and "omw" on Mac B removes them on Mac A after sync!
        Thread.sleep(forTimeInterval: 0.02)
        histB.removeWord("OpenClaw")
        corrB.removeRuleOrUnmute(trigger: "omw")
        _ = syncB.syncNow()
        _ = syncA.syncNow()

        XCTAssertNil(histA.customPinnedCasing(for: "openclaw"))
        XCTAssertNil(corrA.customOrLearnedReplacement(for: "omw"))

        // 6. Disconnecting sync on Mac B restores strictly local counts (6 keys on Mac B) without losing local data!
        _ = syncB.disableSync()
        XCTAssertEqual(statsB.snapshot(for: .today).totalKeyPresses, 6)
        XCTAssertEqual(habB.snapshot().tabsAccepted, 2)
    }

    func testSemanticVersionComparatorForAutoUpdater() {
        XCTAssertTrue(VersionComparator.isNewer(remote: "v0.6.1", current: "0.6.0"))
        XCTAssertTrue(VersionComparator.isNewer(remote: "0.10.0", current: "0.6.9"))
        XCTAssertTrue(VersionComparator.isNewer(remote: "v1.0.0", current: "0.9.9"))
        XCTAssertFalse(VersionComparator.isNewer(remote: "v0.6.0", current: "0.6.0"))
        XCTAssertFalse(VersionComparator.isNewer(remote: "0.5.6", current: "0.6.0"))
        XCTAssertFalse(VersionComparator.isNewer(remote: "invalid", current: "0.6.0"))
    }

    func testSentenceStartCapitalizationNeverBlockedByLegacyMutedEnglishWords() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailMutedCap-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let adaptiveFile = tempDir.appendingPathComponent("adaptive_corrections.json")
        // Simulate a legacy `adaptive_corrections.json` where pressing Backspace twice after sentence-start `"Can "`
        // falsely muted `"can"`, and where an accidental extra Backspace learned `"wnat" -> "ant"`.
        let legacyJSON = """
        {
          "customRules": {},
          "candidatePairs": { "wnat": { "ant": 2 } },
          "undoCounts": { "can": 2, "what": 1, "wnat": 2, "cant": 2 },
          "mutedTriggers": ["can", "wnat", "cant"]
        }
        """
        try Data(legacyJSON.utf8).write(to: adaptiveFile)

        let adaptive = AdaptiveCorrectionStore(fileURL: adaptiveFile)

        // 1. Legacy false mute on valid English starter `"can"` is automatically scrubbed on load!
        XCTAssertFalse(adaptive.isMuted("can"))
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "can",
                lineContextIncludingWord: "What's going on with this attention? can",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive,
                habitTracker: nil,
                historyStore: nil
            ),
            "Can"
        )
        XCTAssertTrue(
            ObviousTypoCorrector.needsLiveSentenceContextOnSpace(
                forWord: "can",
                rollingBuffer: "can",
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: adaptive
            )
        )

        // 2. Bogus fragment pair `"wnat" -> "ant"` shadowing built-in `"wnat" -> "want"` is scrubbed and unmuted!
        XCTAssertFalse(adaptive.isMuted("wnat"))
        XCTAssertEqual(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "wnat", adaptiveStore: adaptive, habitTracker: nil, historyStore: nil),
            "want"
        )

        // 3. Genuine spelling/contraction mute (`"cant"` -> `"can't"`) stays muted, while sentence-start capitalization still works!
        XCTAssertTrue(adaptive.isMuted("cant"))
        XCTAssertNil(
            ObviousTypoCorrector.spaceAutoCorrection(forWord: "cant", adaptiveStore: adaptive, habitTracker: nil, historyStore: nil)
        )
    }

    func testNumberedListCapitalizationAndMidLineNumberGuard() {
        // 1. Start-of-field and multi-line numbered list items (`"1. "`, `"2. "`, `"  10. "`, `"1) "`, `"\t1.\t"`) capitalize!
        for context in [
            "1. first",
            "Steps:\n1. first",
            "1. Done\n2. first",
            "   10. first",
            "Notes:\n\t1.\tfirst",
            "1) first"
        ] {
            XCTAssertEqual(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: "first",
                    lineContextIncludingWord: context,
                    isAtDocumentStart: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                "First",
                "Expected capitalization in context: \(context)"
            )
        }

        // 2. Smart 2nd-word CLI -> Prose promotion works inside numbered list items (`"1. git status"` stays lowercase, `"1. git is"` -> `"Git is"`)!
        XCTAssertNil(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "git",
                lineContextIncludingWord: "1. git",
                isAtDocumentStart: false,
                sliceStartsAtDocumentZero: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            )
        )
        XCTAssertEqual(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "is",
                lineContextIncludingWord: "1. git is",
                isAtDocumentStart: false,
                sliceStartsAtDocumentZero: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            SpaceTransformResult(replacedSourceSpan: "git is", replacementText: "Git is")
        )

        // 3. Rich editors that swallow `"1. "` into `<ol><li>` (reporting only `"first"` in AX) still capitalize from buffer or AXListMarker!
        let recoveredFromBuffer = ObviousTypoCorrector.sentenceContext(
            forWord: "first",
            liveContext: "first",
            bufferedContext: "1. first"
        )
        XCTAssertEqual(recoveredFromBuffer, "1. first")
        XCTAssertTrue(ObviousTypoCorrector.isWordAtSentenceStart(word: "first", inContextBeforeCursor: recoveredFromBuffer))

        let recoveredFromMarker = ObviousTypoCorrector.sentenceContext(
            forFirstWord: "second",
            paragraphPrefix: "second",
            readPreviousTail: { "2. " }
        )
        XCTAssertEqual(recoveredFromMarker, "\n2. second")
        XCTAssertTrue(ObviousTypoCorrector.isWordAtSentenceStart(word: "second", inContextBeforeCursor: recoveredFromMarker))

        // 4. Mid-sentence numbers (`"See item 1. below"`, `"Version 2. now"`, `"3.14 is"`) must NOT falsely capitalize!
        for midSentence in [
            "See item 1. below",
            "Read chapter 2. now",
            "3.14 is"
        ] {
            let word = String(midSentence.split(separator: " ").last!)
            XCTAssertNil(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: word,
                    lineContextIncludingWord: midSentence,
                    isAtDocumentStart: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                "Expected NO capitalization in mid-sentence context: \(midSentence)"
            )
        }
    }

    func testRichEditorAttachmentAndParagraphConcatenationCapitalization() {
        // 1. `\u{FFFC}` block/attachment break after `"All done."` preserves paragraph separation instead of collapsing to `"All done.also"`!
        let cleanedAttachment = ObviousTypoCorrector.cleanAccessibilityText("All done.\u{FFFC}also")
        XCTAssertEqual(cleanedAttachment, "All done.\nalso")
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "also",
                lineContextIncludingWord: cleanedAttachment,
                autoCorrectTypos: false,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Also"
        )

        // 2. `<div contenteditable><p>All done.</p><p>also</p></div>` where `fullRange` returns `"All done.also"` without `\n`
        //    while `AXParagraphTextMarkerRange` returns `"also"` injects `\n` and capitalizes `"also,"` -> `"Also,"`!
        let reconciledEnded = ObviousTypoCorrector.reconcileParagraphBoundaryInFullSlice(
            fullSlice: "All done.also",
            paragraphSlice: "also",
            firstWord: "also"
        )
        XCTAssertEqual(reconciledEnded, "All done.\nalso")
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "also",
                lineContextIncludingWord: reconciledEnded,
                autoCorrectTypos: false,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "Also"
        )

        // 3. Ordinary line break without sentence-ending punctuation (`<p>All done</p><p>also</p>`) stays lowercase!
        let reconciledUnended = ObviousTypoCorrector.reconcileParagraphBoundaryInFullSlice(
            fullSlice: "All donealso",
            paragraphSlice: "also",
            firstWord: "also"
        )
        XCTAssertEqual(reconciledUnended, "All done\nalso")
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "also",
                lineContextIncludingWord: reconciledUnended,
                autoCorrectTypos: false,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            )
        )

        // 4. Same-paragraph dot token (`notes.md` where paragraphSlice is `"notes.md"`) is NOT split!
        let samePara = ObviousTypoCorrector.reconcileParagraphBoundaryInFullSlice(
            fullSlice: "notes.md",
            paragraphSlice: "notes.md",
            firstWord: "md"
        )
        XCTAssertEqual(samePara, "notes.md")
    }

    func testInputGuardRomanLayoutCheckSafeFromBackgroundThread() {
        let exp = expectation(description: "Background thread InputGuard check completes without HIToolbox SIGTRAP")
        let guardInstance = InputGuard()
        DispatchQueue.global(qos: .userInteractive).async {
            _ = InputGuard.isCurrentInputSourceRomanKeyboardLayout()
            _ = guardInstance.shouldAllowPrediction(frontmostBundleID: "com.apple.Notes")
            XCTAssertFalse(guardInstance.shouldAllowPrediction(frontmostBundleID: "com.apple.Terminal", cachedRomanLayout: true))
            exp.fulfill()
        }
        wait(for: [exp], timeout: 2.0)
    }

    func testInstalledKeyStatsImportReconciliationHourlyPeerAndDeduplication() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WordTailKeyStatsMerge-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Local clock = 2026-11-21 14:30:00 +0800 (Asia/Shanghai)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let nov21Morning = cal.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 10, minute: 30))!
        let nov21Hour14 = cal.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 14, minute: 0))!

        let store = KeyStatsStore(
            fileURL: tempDir.appendingPathComponent("keystats_history.json"),
            nowProvider: { nov21Morning }
        )

        // Record 10 local WordTail keys on 2026-11-21 (6 Roman, 4 non-Roman) + 1 Tab completion saved
        for i in 0..<10 {
            store.recordKeyDown(
                keyCode: 0, // A
                rawFlags: 0,
                isAutoRepeat: false,
                isSecureInput: false,
                isRomanLayout: i < 6,
                appBundleID: "com.apple.Notes",
                appName: "Notes"
            )
        }
        store.recordWordTailCompletion(charsSaved: 7, appBundleID: "com.apple.Notes", appName: "Notes")
        store.flushNow()

        // Create synthetic installed KeyStats plist
        let historyPayload: [String: Any] = [
            "2026-11-20": [
                "keyPresses": 1000,
                "keyPressCounts": ["Space": 200, "Enter": 40, "LeftCmd+C": 15, "Key160": 99],
                "leftClicks": 120,
                "rightClicks": 10,
                "mouseDistance": 50_000.0,
                "scrollDistance": 12_000.0,
                "appStats": [
                    "com.apple.Safari": [
                        "bundleId": "com.apple.Safari",
                        "displayName": "Safari",
                        "keyPresses": 600,
                        "keyPressCounts": ["Space": 120, "Enter": 20],
                        "leftClicks": 80,
                        "scrollDistance": 6_000.0
                    ]
                ]
            ],
            "2026-11-21": [
                "keyPresses": 500,
                "keyPressCounts": ["A": 120, "Enter": 30],
                "leftClicks": 50,
                "rightClicks": 5,
                "mouseDistance": 10_000.0,
                "scrollDistance": 2_000.0
            ]
        ]
        let currentStatsPayload: [String: Any] = [
            "date": nov21Morning.timeIntervalSinceReferenceDate,
            "keyPresses": 520,
            "keyPressCounts": ["A": 130, "Enter": 32],
            "leftClicks": 55,
            "rightClicks": 5,
            "mouseDistance": 11_000.0,
            "scrollDistance": 2_500.0
        ]
        let hourlyPayload: [String: Any] = [
            "timeZoneIdentifier": "Asia/Shanghai",
            "buckets": [
                "\(Int(nov21Hour14.timeIntervalSince1970))": ["keys": 310, "clicks": 22]
            ]
        ]

        let plistDict: [String: Any] = [
            "sync.installationDeviceId.v1": "local-dev-1",
            "dailyStatsHistory": try JSONSerialization.data(withJSONObject: historyPayload),
            "dailyStats": try JSONSerialization.data(withJSONObject: currentStatsPayload),
            "hourlyStats.v1": try JSONSerialization.data(withJSONObject: hourlyPayload)
        ]
        let plistURL = tempDir.appendingPathComponent("com.keystats.app.plist")
        let plistData = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .binary, options: 0)
        try plistData.write(to: plistURL)

        // Create synthetic synced peer cache with both an own-device duplicate and a distinct peer Mac
        let syncCacheDict: [String: Any] = [
            "schemaVersion": 1,
            "shards": [
                "local-dev-1|2026-11-21": [
                    "snapshot": [
                        "deviceId": "local-dev-1",
                        "localDay": "2026-11-21",
                        "keyPresses": 520,
                        "clicks": ["left": 55]
                    ]
                ],
                "peer-dev-2|2026-11-19": [
                    "snapshot": [
                        "deviceId": "peer-dev-2",
                        "localDay": "2026-11-19",
                        "keyPresses": 800,
                        "keyPressCounts": ["Space": 150, "Backspace": 40],
                        "clicks": ["left": 90, "right": 10]
                    ]
                ]
            ]
        ]
        let syncCacheURL = tempDir.appendingPathComponent("sync-cache.json")
        try JSONSerialization.data(withJSONObject: syncCacheDict).write(to: syncCacheURL)

        // 1. First import merges local + peer without double-counting 2026-11-21 (`520`, not `530`)
        let report1 = try store.importFromInstalledKeyStats(plistURL: plistURL, syncCacheURL: syncCacheURL)
        XCTAssertEqual(report1.localDaysImported, 2)
        XCTAssertEqual(report1.hourlyBucketsImported, 1)
        XCTAssertEqual(report1.peerDevicesImported, 1)

        // 2. Second identical import is 100% idempotent
        let report2 = try store.importFromInstalledKeyStats(plistURL: plistURL, syncCacheURL: syncCacheURL)
        XCTAssertEqual(report2.totalKeysAfterImport, report1.totalKeysAfterImport)

        let thisMacAll = store.snapshot(for: .allTime, deviceScope: .thisMac)
        XCTAssertEqual(thisMacAll.totalKeyPresses, 1_520) // 1000 (Nov 20) + max(10, 520) (Nov 21)
        XCTAssertEqual(thisMacAll.deviceCount, 1)
        XCTAssertEqual(thisMacAll.keyHeatmap["Return"], 72) // Enter(40) + Enter(32)
        XCTAssertNil(thisMacAll.keyHeatmap["Key160"]) // synthetic token filtered out
        XCTAssertTrue(thisMacAll.topApps.contains { $0.bundleID == "com.apple.Safari" && $0.keyHeatmap["Return"] == 20 })

        let allDevicesAll = store.snapshot(for: .allTime, deviceScope: .allDevices)
        XCTAssertEqual(allDevicesAll.totalKeyPresses, 2_320) // +800 from peer-dev-2
        XCTAssertEqual(allDevicesAll.deviceCount, 2)
        XCTAssertGreaterThanOrEqual(allDevicesAll.calendarDays.count, 365)

        let today = store.snapshot(for: .today, deviceScope: .thisMac)
        XCTAssertEqual(today.totalKeyPresses, 520)
        XCTAssertEqual(today.englishKeyPercent, 60) // preserved 6/10 Roman ratio onto reconciled 520 keys!
        XCTAssertEqual(today.hourlyKeys[14], 310)
        XCTAssertEqual(today.topApps.first(where: { $0.bundleID == "com.apple.Notes" })?.charactersSaved, 7)

        // 3. Automatic deduplication once peer-dev-2 connects directly via WordTail iCloud Sync
        var livePeerNov19 = DailyKeyStatsRecord(dateKey: "2026-11-19")
        livePeerNov19.keyPresses = 850
        store.applyRemoteDeviceDays(["wordtail-peer-uuid": ["2026-11-19": livePeerNov19]], claimedLegacyDeviceIDs: ["PEER-DEV-2"])
        let deduped = store.snapshot(for: .allTime, deviceScope: .allDevices)
        XCTAssertEqual(deduped.totalKeyPresses, 2_370) // uses live 850 instead of 800 + 850!
        XCTAssertEqual(deduped.deviceCount, 2)
    }

    func testScreenGeometryWebKitTopExpandedLine2BaselineAlignment() {
        let font = NSFont.systemFont(ofSize: 16)
        let primaryH: CGFloat = 1117

        // Observed macOS WKWebView AXBounds for font-size 16px, line-height 26px:
        // Line 1: tight glyph rect (y=633, h=18 -> bottom=651)
        // Line 2: selectionRect expands upward into inter-line leading (y=652, h=26 -> bottom=678)
        // Line 3: selectionRect expands upward by another 26pt step (y=678, h=26 -> bottom=704)
        let line1 = CGRect(x: 275, y: 633, width: 10, height: 18)
        let line2 = CGRect(x: 285, y: 652, width: 11, height: 26)
        let line3 = CGRect(x: 274, y: 678, width: 12, height: 26)

        let p1Bot = ScreenGeometry.baselinePlacement(forAXCharRect: line1, primaryScreenHeight: primaryH, font: font, verticalAdjustment: 0, lineSpacingBias: .bottomAdded)
        let p1Top = ScreenGeometry.baselinePlacement(forAXCharRect: line1, primaryScreenHeight: primaryH, font: font, verticalAdjustment: 0, lineSpacingBias: .topAdded)
        XCTAssertEqual(p1Top.baselineY, p1Bot.baselineY, accuracy: 0.01)

        // Under old `.bottomAdded`, Line 2 baseline dropped only (678 - 651) - 8 = ~19pt instead of 26-27pt, causing ghost text to float above Line 2!
        let p2Old = ScreenGeometry.baselinePlacement(forAXCharRect: line2, primaryScreenHeight: primaryH, font: font, verticalAdjustment: 0, lineSpacingBias: .bottomAdded)
        let p2Fixed = ScreenGeometry.baselinePlacement(forAXCharRect: line2, primaryScreenHeight: primaryH, font: font, verticalAdjustment: 0, lineSpacingBias: .topAdded)
        let p3Fixed = ScreenGeometry.baselinePlacement(forAXCharRect: line3, primaryScreenHeight: primaryH, font: font, verticalAdjustment: 0, lineSpacingBias: .topAdded)

        XCTAssertGreaterThan(p2Old.baselineY - p2Fixed.baselineY, 5.0)
        XCTAssertEqual(p1Top.baselineY - p2Fixed.baselineY, 27.0, accuracy: 0.01)
        XCTAssertEqual(p2Fixed.baselineY - p3Fixed.baselineY, 26.0, accuracy: 0.01)

        // Tight rect (height < font glyph height) works identically under `.topAdded` and `.bottomAdded`.
        let tight = CGRect(x: 300, y: 200, width: 9, height: 14)
        let tBot = ScreenGeometry.baselinePlacement(forAXCharRect: tight, primaryScreenHeight: 1080, font: font, verticalAdjustment: 0, lineSpacingBias: .bottomAdded)
        let tTop = ScreenGeometry.baselinePlacement(forAXCharRect: tight, primaryScreenHeight: 1080, font: font, verticalAdjustment: 0, lineSpacingBias: .topAdded)
        XCTAssertEqual(tTop.baselineY, tBot.baselineY, accuracy: 0.01)
    }

    func testKeyStatsCurrentRatesAndScrollPxFormatting() {
        XCTAssertEqual(KeyStatsAggregateSnapshot.formatScrollPx(0), "0 px")
        XCTAssertEqual(KeyStatsAggregateSnapshot.formatScrollPx(425.4), "425 px")
        XCTAssertEqual(KeyStatsAggregateSnapshot.formatScrollPx(405_300), "405.3 kPx")
        XCTAssertEqual(KeyStatsAggregateSnapshot.formatScrollPx(1_250_000), "1.25 MPx")
        XCTAssertEqual(KeyStatsAggregateSnapshot.formatScrollKPx(0), "0 px")
        XCTAssertEqual(KeyStatsAggregateSnapshot.formatScrollKPx(425.4), "425 px")
        XCTAssertEqual(KeyStatsAggregateSnapshot.formatScrollKPx(87_200), "87.2 kPx")
        XCTAssertEqual(KeyStatsAggregateSnapshot.formatScrollKPx(18_331_400), "18,331.4 kPx")

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wordtail-rates-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        var fakeNow = Date(timeIntervalSince1970: 1_760_000_100)
        let store = KeyStatsStore(
            fileURL: dir.appendingPathComponent("keystats_history.json"),
            nowProvider: { fakeNow }
        )

        store.recordKeyDown(keyCode: 0, rawFlags: 0, isAutoRepeat: false, isSecureInput: false, isRomanLayout: true, appBundleID: "com.apple.Notes", appName: "Notes")
        store.recordKeyDown(keyCode: 1, rawFlags: 0, isAutoRepeat: false, isSecureInput: false, isRomanLayout: true, appBundleID: "com.apple.Notes", appName: "Notes")
        store.recordKeyDown(keyCode: 2, rawFlags: 0, isAutoRepeat: false, isSecureInput: false, isRomanLayout: true, appBundleID: "com.apple.Notes", appName: "Notes")
        store.recordMouseClick(button: .left, appBundleID: "com.apple.Notes", appName: "Notes")
        store.recordMouseClick(button: .right, appBundleID: "com.apple.Notes", appName: "Notes")
        store.recordScroll(deltaX: 0, deltaY: 125.0, appBundleID: "com.apple.Notes", appName: "Notes")

        fakeNow = Date(timeIntervalSince1970: 1_760_000_100.3)
        let liveRates = store.currentRatesSnapshot()
        XCTAssertEqual(liveRates.currentKPS, 3)
        XCTAssertEqual(liveRates.currentCPS, 2)
        XCTAssertEqual(liveRates.peakKPS, 3)
        XCTAssertEqual(liveRates.peakCPS, 2)

        // After the 1.0s sliding window expires, live rates drop to 0 while peak stays preserved.
        fakeNow = Date(timeIntervalSince1970: 1_760_000_102.0)
        let idleRates = store.currentRatesSnapshot()
        XCTAssertEqual(idleRates.currentKPS, 0)
        XCTAssertEqual(idleRates.currentCPS, 0)
        XCTAssertEqual(idleRates.peakKPS, 3)
        XCTAssertEqual(idleRates.peakCPS, 2)

        let snap = store.snapshot(for: .today, deviceScope: .allDevices)
        XCTAssertEqual(snap.scrollDistancePx, 125.0, accuracy: 0.01)
        XCTAssertEqual(snap.dailyTrend.last?.scrollDistancePx ?? 0, 125.0, accuracy: 0.01)
        XCTAssertEqual(snap.topApps.first?.scrollPx ?? 0, 125.0, accuracy: 0.01)
    }

    func testKeyStatsHourlyTrendSingleDayBoundsAPMCalibrationAndResetToday() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wordtail-v080-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        // 2026-11-21 15:30:00 local time (Saturday)
        var components = DateComponents(year: 2026, month: 11, day: 21, hour: 15, minute: 30, second: 0)
        components.timeZone = cal.timeZone
        let baseNow = cal.date(from: components)!
        var fakeNow = baseNow

        let store = KeyStatsStore(
            fileURL: tempDir.appendingPathComponent("keystats.json"),
            nowProvider: { fakeNow }
        )

        // Populate remote Nov 17 (Tuesday) peak
        var peerPeakDay = DailyKeyStatsRecord(dateKey: "2026-11-17")
        peerPeakDay.keyPresses = 4_000
        peerPeakDay.leftClicks = 600
        peerPeakDay.hourlyKeys[15] = 900

        store.applyRemoteDeviceDays(["peer-mac": ["2026-11-17": peerPeakDay]])

        // Record events on Nov 20 22:30 via nowProvider first
        fakeNow = cal.date(byAdding: .hour, value: -17, to: baseNow)! // Nov 20 ~22:30
        store.recordKeyDown(keyCode: 0, rawFlags: 0, isAutoRepeat: false, isSecureInput: false, isRomanLayout: true, appBundleID: "com.apple.Notes", appName: "Notes")
        store.recordMouseClick(button: .left, appBundleID: "com.apple.Notes", appName: "Notes")

        // Record burst on Nov 21 15:30 via nowProvider
        fakeNow = baseNow
        for _ in 0..<45 {
            store.recordKeyDown(keyCode: 0, rawFlags: 0, isAutoRepeat: false, isSecureInput: false, isRomanLayout: true, appBundleID: "com.apple.Terminal", appName: "Terminal")
        }
        for _ in 0..<15 {
            store.recordMouseClick(button: .right, appBundleID: "com.apple.Terminal", appName: "Terminal")
        }
        store.recordMouseClick(button: .left, appBundleID: "com.apple.Terminal", appName: "Terminal")

        // 1. currentAPM over 60s window should equal 45 keys + 16 clicks = 61
        XCTAssertEqual(store.currentAPM(windowSeconds: 60.0), 61)
        // Advance 31s -> 30s window sees 0, 60s window still sees 61
        fakeNow = baseNow.addingTimeInterval(31.0)
        XCTAssertEqual(store.currentAPM(windowSeconds: 30.0), 0)
        XCTAssertEqual(store.currentAPM(windowSeconds: 60.0), 61)
        fakeNow = baseNow

        // 2. singleDaySnapshot & bounds
        let bounds = store.availableDateBounds(scope: .allDevices)
        XCTAssertLessThan(bounds.earliest, bounds.latest)
        let nov21Snap = store.singleDaySnapshot(for: baseNow, deviceScope: .thisMac)
        XCTAssertEqual(nov21Snap.totalKeyPresses, 45)
        XCTAssertEqual(nov21Snap.rightClicks, 15)
        XCTAssertEqual(nov21Snap.leftClicks, 1)
        XCTAssertEqual(nov21Snap.leftClickPercent, 6) // 1 / 16 = 6.25% -> 6

        // 3. Peak metadata on allTime synced snapshot
        let allTime = store.snapshot(for: .allTime, deviceScope: .allDevices)
        XCTAssertEqual(allTime.peakDayDateKey, "2026-11-17")
        XCTAssertEqual(allTime.peakWeekdayName, "Tuesday")

        // 4. Hourly trend: By Date (Nov 21) vs Rolling 24h
        let byDate = store.hourlyTrend(for: baseNow, recent24Hours: false)
        XCTAssertEqual(byDate.buckets.count, 24)
        XCTAssertEqual(byDate.buckets[15].localKeys, 45)
        XCTAssertEqual(byDate.buckets[15].syncedKeys, 45)
        XCTAssertEqual(byDate.busiestKeyHour, "15:00")
        XCTAssertEqual(byDate.busiestClickHour, "15:00")

        let rolling24 = store.hourlyTrend(for: baseNow, recent24Hours: true)
        XCTAssertEqual(rolling24.buckets.count, 24)
        XCTAssertEqual(rolling24.buckets.last?.localKeys, 45)
        XCTAssertGreaterThanOrEqual(rolling24.buckets.reduce(0) { $0 + $1.localKeys }, 46) // includes Nov 20 22:30 key

        // 5. Mouse calibration lifecycle
        store.beginMouseCalibration()
        store.recordMouseMove(to: CGPoint(x: 0, y: 0))
        store.recordMouseMove(to: CGPoint(x: 20, y: 0))
        XCTAssertEqual(store.currentMouseCalibrationPixels(), 20.0, accuracy: 0.01)
        XCTAssertNil(store.finishMouseCalibration(knownMeters: 0.10)) // < 40 px rejected

        store.beginMouseCalibration()
        store.recordMouseMove(to: CGPoint(x: 220, y: 0)) // from lastMousePoint (20, 0) -> 200 px
        XCTAssertEqual(store.currentMouseCalibrationPixels(), 200.0, accuracy: 0.01)
        let calResult = store.finishMouseCalibration(knownMeters: 0.10)
        XCTAssertNotNil(calResult)
        let expectedFactor = ((0.10 / (200.0 * KeyStatsAggregateSnapshot.metersPerPixel)) * 100.0).rounded() / 100.0
        XCTAssertEqual(calResult?.factor ?? 0, expectedFactor, accuracy: 0.001)
        XCTAssertEqual(store.mouseCalibrationFactor, expectedFactor, accuracy: 0.001)

        store.beginMouseCalibration()
        store.recordMouseMove(to: CGPoint(x: 300, y: 0))
        store.cancelMouseCalibration()
        XCTAssertEqual(store.currentMouseCalibrationPixels(), 0.0, accuracy: 0.01)

        // 6. resetTodayLocal clears Nov 21 local keys while preserving Nov 20 local and remote Nov 17
        store.resetTodayLocal()
        let todayAfterReset = store.snapshot(for: .today, deviceScope: .thisMac)
        XCTAssertEqual(todayAfterReset.totalKeyPresses, 0)
        XCTAssertEqual(todayAfterReset.totalClicks, 0)

        let allAfterReset = store.snapshot(for: .allTime, deviceScope: .allDevices)
        XCTAssertEqual(allAfterReset.totalKeyPresses, 4_001) // peer Nov 17 (4000) + local Nov 20 (1)
    }

    func testProIntegrationDomainPacksBilingualSnippetsAndProfileOverrides() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("WordTailProInt-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let history = UserHistoryStore(fileURL: tempDir.appendingPathComponent("accepted.json"))
        let phrasePredictor = PhrasePredictor(fileURL: tempDir.appendingPathComponent("phrases.json"))
        let domainPacks = DomainPackStore(directoryURL: tempDir)
        XCTAssertTrue(domainPacks.setEnabledPackIDs(["ai_quant"]))
        let snippetStore = SnippetStore(directoryURL: tempDir)
        var clipboardFetches = 0

        let emptySpell = MockSpellCompleter { _, _ in [] }
        let completer = WordCompleter(spellCompleter: emptySpell, historyStore: history, enableTechLexicon: false)
        completer.phrasePredictor = phrasePredictor
        completer.domainLexiconProvider = { lowerPrefix, _ in
            domainPacks.matching(lowercasedPrefix: lowerPrefix)
        }
        completer.snippetMatcher = { textBeforeCursor, bundleID in
            snippetStore.match(
                textBeforeCursor: textBeforeCursor,
                bundleID: bundleID,
                now: Date(timeIntervalSince1970: 1_763_540_000),
                clipboardTextProvider: {
                    clipboardFetches += 1
                    return "PASTE_OK"
                }
            )
        }

        // 1. Domain vocabulary pack fallback works even when MIT TechLexicon is disabled
        let packMatch = try XCTUnwrap(completer.complete(textBeforeCursor: "model heteroske"))
        XCTAssertEqual(packMatch.fullWord, "heteroskedasticity")
        XCTAssertEqual(packMatch.suffix, "dasticity")
        XCTAssertFalse(packMatch.needsLeadingSpace)

        // 2. Bilingual CJK-English boundaries (leading & trailing), PanGu spacing, and live trial lock
        XCTAssertNil(completer.complete(textBeforeCursor: "请看heteroske"))
        var liveBilingualUnlocked = true
        completer.bilingualCompletionEnabled = false
        completer.bilingualCompletionProvider = { liveBilingualUnlocked }
        completer.bilingualSpacingProvider = { _ in true }
        let biMatch = try XCTUnwrap(completer.complete(textBeforeCursor: "请看heteroske"))
        XCTAssertEqual(biMatch.fullWord, "heteroskedasticity")
        XCTAssertTrue(biMatch.needsLeadingSpace)

        let beforeCJKMatch = try XCTUnwrap(completer.complete(
            textBeforeCursor: "请看heteroske",
            charAfterCursor: "中",
            textAfterCursorOnLine: "中文"
        ))
        XCTAssertEqual(beforeCJKMatch.fullWord, "heteroskedasticity")
        XCTAssertTrue(beforeCJKMatch.needsLeadingSpace)
        XCTAssertTrue(BilingualSpacingGuard.needsTrailingSpace(
            charAfterCursor: "中", appendSpacePreference: false, bilingualSpacingEnabled: true
        ))

        let beforePunctMatch = try XCTUnwrap(completer.complete(
            textBeforeCursor: "请看heteroske",
            charAfterCursor: "。",
            textAfterCursorOnLine: "。"
        ))
        XCTAssertEqual(beforePunctMatch.fullWord, "heteroskedasticity")
        XCTAssertFalse(BilingualSpacingGuard.needsTrailingSpace(
            charAfterCursor: "。", appendSpacePreference: true, bilingualSpacingEnabled: true
        ))

        XCTAssertNil(completer.complete(textBeforeCursor: "中文/heteroske"))
        liveBilingualUnlocked = false
        XCTAssertNil(completer.complete(textBeforeCursor: "请看heteroske"))
        XCTAssertNil(completer.complete(textBeforeCursor: "请看heteroske", charAfterCursor: "中", textAfterCursorOnLine: "中文"))

        // 3. Snippets: lazy clipboard, isSnippet != isTypoCorrection, and {cursor} back-steps
        let dateMatch = try XCTUnwrap(completer.complete(textBeforeCursor: "today ;date"))
        XCTAssertTrue(dateMatch.isSnippet)
        XCTAssertFalse(dateMatch.isTypoCorrection)
        XCTAssertEqual(dateMatch.prefix, ";date")
        XCTAssertEqual(dateMatch.replacementDeleteCount, 5)
        XCTAssertEqual(dateMatch.cursorBackSteps, 0)
        XCTAssertEqual(clipboardFetches, 0)

        let meetMatch = try XCTUnwrap(completer.complete(textBeforeCursor: ";meet"))
        XCTAssertTrue(meetMatch.isSnippet)
        XCTAssertFalse(meetMatch.isTypoCorrection)
        XCTAssertEqual(meetMatch.fullWord, "Meeting Notes")
        XCTAssertGreaterThan(meetMatch.cursorBackSteps, 0)
        XCTAssertEqual(clipboardFetches, 0)

        let clipMatch = try XCTUnwrap(completer.complete(textBeforeCursor: ";clip"))
        XCTAssertTrue(clipMatch.isSnippet)
        XCTAssertEqual(clipMatch.suffix, "PASTE_OK")
        XCTAssertEqual(clipboardFetches, 1)

        // 4. Per-app writing profile provider overrides global typo-fix & phrase prediction flags
        completer.inlineTypoFixProvider = { bundleID in bundleID != "com.openai.codex" }
        completer.phrasePredictionProvider = { bundleID in bundleID != "com.openai.codex" }
        let notesFix = completer.complete(textBeforeCursor: "I saw teh", bundleID: "com.apple.Notes")
        XCTAssertEqual(notesFix?.fullWord, "the")
        XCTAssertEqual(notesFix?.isTypoCorrection, true)
        XCTAssertNil(completer.complete(textBeforeCursor: "I saw teh", bundleID: "com.openai.codex"))
        XCTAssertFalse(completer.candidates(textBeforeCursor: "as far as ", bundleID: "com.apple.Notes").isEmpty)
        XCTAssertTrue(completer.candidates(textBeforeCursor: "as far as ", bundleID: "com.openai.codex").isEmpty)
    }

    func testNonBreakingSpaceAndPunctuationCapitalization() throws {
        // 1. cleanAccessibilityText normalizes NBSP / narrow NBSP / figure space to ASCII space
        XCTAssertEqual(
            ObviousTypoCorrector.cleanAccessibilityText("seriously?\u{00A0}what\u{202F}are\u{2007}these"),
            "seriously? what are these"
        )

        // 2. Document-start word followed by `?` delimiter capitalizes ("seriously?" -> "Seriously?")
        let firstTarget = try XCTUnwrap(ObviousTypoCorrector.extractPunctuationOrSpaceTarget(
            rollingBuffer: "seriously",
            typedDelimiter: "?"
        ))
        let firstTransform = ObviousTypoCorrector.evaluateSpaceTransform(
            forWord: firstTarget.word,
            lineContextIncludingWord: firstTarget.bufferUpToWord,
            isAtDocumentStart: true,
            sliceStartsAtDocumentZero: true,
            autoCorrectTypos: true,
            autoCapitalizeSentences: true,
            adaptiveStore: nil,
            habitTracker: nil,
            historyStore: nil,
            validWordChecker: { $0 == "seriously" }
        )
        XCTAssertEqual(firstTransform.map { $0.replacementText + firstTarget.outputDelimiter }, "Seriously?")

        // 3. Raw NBSP after sentence-ending punctuation still capitalizes the following word
        for rawContext in [
            "seriously?\u{00A0}what",
            "done.\u{00A0}what",
            "wow!\u{00A0}what",
            "done.\"\u{00A0}what"
        ] {
            XCTAssertEqual(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: "what",
                    lineContextIncludingWord: rawContext,
                    isAtDocumentStart: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil,
                    validWordChecker: { $0 == "what" }
                ),
                "What",
                "Expected capitalization for raw NBSP context: \(rawContext.debugDescription)"
            )
        }

        // 4. Mid-sentence NBSP stays lowercase
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "what",
                lineContextIncludingWord: "tell\u{00A0}me\u{00A0}what",
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil,
                validWordChecker: { $0 == "what" }
            )
        )

        // 5. CLI-to-prose promotion with NBSP at document start
        XCTAssertEqual(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "is",
                lineContextIncludingWord: "git\u{00A0}is",
                isAtDocumentStart: false,
                sliceStartsAtDocumentZero: true,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            SpaceTransformResult(replacedSourceSpan: "git\u{00A0}is", replacementText: "Git\u{00A0}is")
        )
    }

    func testRichEditorOrderedListFlattenedBoundaryCapitalization() {
        // 1. Exact screenshot regression (> 120 chars, <= 240 chars): `<p>...suggestions.</p><ol><li>there</li></ol>`
        //    flattened without `\n` into `"...suggestions.1. there"`
        let screenshotFlattened = "Yes, the blind points are pretty solid, so whatare you going to do next? You should let other agents to continue optimizing while I've got a few suggestions.1. there"
        let expectedScreenshotReconciled = "Yes, the blind points are pretty solid, so whatare you going to do next? You should let other agents to continue optimizing while I've got a few suggestions.\n1. there"
        XCTAssertTrue(
            ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(
                inFullSlice: screenshotFlattened,
                forWord: "there"
            )
        )
        for paraSlice in ["1. there", "there"] {
            let reconciled = ObviousTypoCorrector.reconcileParagraphBoundaryInFullSlice(
                fullSlice: screenshotFlattened,
                paragraphSlice: paraSlice,
                firstWord: "there"
            )
            XCTAssertEqual(reconciled, expectedScreenshotReconciled, "paraSlice=\(paraSlice)")
            XCTAssertEqual(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: "there",
                    lineContextIncludingWord: String(reconciled.suffix(120)),
                    isAtDocumentStart: false,
                    sliceStartsAtDocumentZero: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                "There",
                "Expected capitalization after reconciling screenshot slice with paraSlice=\(paraSlice)"
            )
        }

        // 2. Flattened `<ol><li>` variants
        let flattenedCases: [(full: String, para: String, word: String, expected: String, sliceZero: Bool)] = [
            ("...suggestions. 1. there", "1. there", "there", "There", false),
            ("...suggestions. 1. there", "there", "there", "There", false),
            ("Heading1. there", "1. there", "there", "There", false),
            ("Heading1. there", "there", "there", "There", false),
            ("1. First item2. second", "2. second", "second", "Second", false),
            ("1. First item2. second", "second", "second", "Second", false),
            ("...suggestions.1.there", "1. there", "there", "There", false),
            ("...suggestions.1.there", "there", "there", "There", false),
            ("...suggestions.there", "1. there", "there", "There", false),
            ("Yes.1) there", "1) there", "there", "There", false),
            ("Yes.1) there", "there", "there", "There", false),
            ("...suggestions.1.\u{00A0}there", "1.\u{00A0}there", "there", "There", false)
        ]
        for testCase in flattenedCases {
            let cleanedFull = ObviousTypoCorrector.cleanAccessibilityText(testCase.full)
            let cleanedPara = ObviousTypoCorrector.cleanAccessibilityText(testCase.para)
            let reconciled = ObviousTypoCorrector.reconcileParagraphBoundaryInFullSlice(
                fullSlice: cleanedFull,
                paragraphSlice: cleanedPara,
                firstWord: testCase.word
            )
            XCTAssertEqual(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: testCase.word,
                    lineContextIncludingWord: String(reconciled.suffix(120)),
                    isAtDocumentStart: false,
                    sliceStartsAtDocumentZero: testCase.sliceZero,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                testCase.expected,
                "Expected \(testCase.expected) for full='\(testCase.full)', para='\(testCase.para)'"
            )
        }

        // 3. Long-document `sentenceContext(forFirstWord:paragraphPrefix:readPreviousTail:)`
        for prevTail in ["...suggestions.1.", "...suggestions.\n1."] {
            let ctx = ObviousTypoCorrector.sentenceContext(
                forFirstWord: "there",
                paragraphPrefix: "there",
                readPreviousTail: { prevTail }
            )
            XCTAssertEqual(ctx, "...suggestions.\n1. there")
            XCTAssertEqual(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: "there",
                    lineContextIncludingWord: ctx,
                    isAtDocumentStart: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                "There"
            )
        }
        let midLineTailCtx = ObviousTypoCorrector.sentenceContext(
            forFirstWord: "there",
            paragraphPrefix: "there",
            readPreviousTail: { "Item 1." }
        )
        XCTAssertEqual(midLineTailCtx, "Item 1.\nthere")
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "there",
                lineContextIncludingWord: midLineTailCtx,
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            )
        )

        // 4. Buffer-assisted fallback `sentenceContext(forWord:liveContext:bufferedContext:)`
        for live in ["...suggestions.1. there", "...suggestions.there", "...suggestions.1.there"] {
            let recovered = ObviousTypoCorrector.sentenceContext(
                forWord: "there",
                liveContext: live,
                bufferedContext: "...suggestions.\n1. there"
            )
            XCTAssertEqual(recovered, "...suggestions.\n1. there", "live='\(live)'")
            XCTAssertEqual(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: "there",
                    lineContextIncludingWord: recovered,
                    isAtDocumentStart: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                "There"
            )
        }
        for live in ["Heading1. there", "Headingthere", "Heading1.there"] {
            let recovered = ObviousTypoCorrector.sentenceContext(
                forWord: "there",
                liveContext: live,
                bufferedContext: "\n1. there"
            )
            XCTAssertEqual(recovered, "\n1. there", "live='\(live)'")
            XCTAssertEqual(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: "there",
                    lineContextIncludingWord: recovered,
                    isAtDocumentStart: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                "There"
            )
        }

        // 5. Full pipeline: `<p>Heading</p><ol><li>there</li></ol>` where AX drops marker (`"Headingthere"` / `"there"`)
        //    reconciles to `"Heading\nthere"` and then `sentenceContext` recovers `"\n1. there"` from rollingBuffer!
        let headingReconciled = ObviousTypoCorrector.reconcileParagraphBoundaryInFullSlice(
            fullSlice: "Headingthere",
            paragraphSlice: "there",
            firstWord: "there"
        )
        XCTAssertEqual(headingReconciled, "Heading\nthere")
        let headingRecovered = ObviousTypoCorrector.sentenceContext(
            forWord: "there",
            liveContext: headingReconciled,
            bufferedContext: "\n1. there"
        )
        XCTAssertEqual(headingRecovered, "\n1. there")
        XCTAssertEqual(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "there",
                lineContextIncludingWord: headingRecovered,
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            ),
            "There"
        )

        // 6. False-positive guards & ignored-Return / dotted-token / version-digit regressions
        let untouchedGuards: [(full: String, para: String, word: String, expectedReconciled: String)] = [
            ("See item 1. below", "See item 1. below", "below", "See item 1. below"),
            ("Read chapter 2. now", "Read chapter 2. now", "now", "Read chapter 2. now"),
            ("3.14 is", "3.14 is", "is", "3.14 is"),
            ("Item 1.there", "there", "there", "Item 1.\nthere"),
            ("v1.2.there", "there", "there", "v1.2.\nthere"),
            ("Use version2.now", "now", "now", "Use version2.\nnow"),
            ("1.example", "1.example", "example", "1.example"),
            ("notes.md", "notes.md", "md", "notes.md")
        ]
        for guardCase in untouchedGuards {
            let reconciled = ObviousTypoCorrector.reconcileParagraphBoundaryInFullSlice(
                fullSlice: guardCase.full,
                paragraphSlice: guardCase.para,
                firstWord: guardCase.word
            )
            XCTAssertEqual(reconciled, guardCase.expectedReconciled, "full='\(guardCase.full)'")
            XCTAssertNil(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: guardCase.word,
                    lineContextIncludingWord: reconciled,
                    isAtDocumentStart: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                "Expected NO capitalization for '\(guardCase.full)'"
            )
        }

        // Version digit at previous paragraph tail (`"Use version2."`) must NOT be split into `"Use version\n2. now"`
        let versionTailCtx = ObviousTypoCorrector.sentenceContext(
            forFirstWord: "now",
            paragraphPrefix: "now",
            readPreviousTail: { "Use version2." }
        )
        XCTAssertEqual(versionTailCtx, "Use version2.\nnow")
        XCTAssertNil(
            ObviousTypoCorrector.spaceReplacement(
                forWord: "now",
                lineContextIncludingWord: versionTailCtx,
                isAtDocumentStart: false,
                autoCorrectTypos: true,
                autoCapitalizeSentences: true,
                adaptiveStore: nil,
                habitTracker: nil,
                historyStore: nil
            )
        )

        XCTAssertTrue(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "...suggestions.1. there", forWord: "there"))
        XCTAssertTrue(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "...suggestions. 1. there", forWord: "there"))
        XCTAssertTrue(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "Heading1. there", forWord: "there"))
        XCTAssertTrue(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "1. First item2. second", forWord: "second"))

        XCTAssertFalse(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "See item 1. below", forWord: "below"))
        XCTAssertFalse(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "Read chapter 2. now", forWord: "now"))
        XCTAssertFalse(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "Yes, the blind", forWord: "blind"))
        XCTAssertFalse(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "Yes, the blind ", forWord: "there"))
        XCTAssertFalse(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "Steps:\n1. there", forWord: "there"))
        XCTAssertFalse(ObviousTypoCorrector.mayNeedParagraphBoundaryReconciliation(inFullSlice: "1. there", forWord: "there"))

        for ignoredReturnCase in [
            (word: "below", live: "See item 1. below", buffer: "\n1. below"),
            (word: "below", live: "See item 1.below", buffer: "\n1. below"),
            (word: "below", live: "See item. 1. below", buffer: "See item. \n1. below"),
            (word: "below", live: "See item. 1. below", buffer: "See item.\n1. below"),
            (word: "below", live: "See item. 1.below", buffer: "See item. \n1. below"),
            (word: "there", live: "See item there", buffer: "\n1. there"),
            (word: "below", live: "See item 1. below", buffer: "1. below")
        ] {
            let resolved = ObviousTypoCorrector.sentenceContext(
                forWord: ignoredReturnCase.word,
                liveContext: ignoredReturnCase.live,
                bufferedContext: ignoredReturnCase.buffer
            )
            XCTAssertEqual(resolved, ignoredReturnCase.live, "live='\(ignoredReturnCase.live)'")
            XCTAssertNil(
                ObviousTypoCorrector.spaceReplacement(
                    forWord: ignoredReturnCase.word,
                    lineContextIncludingWord: resolved,
                    isAtDocumentStart: false,
                    autoCorrectTypos: true,
                    autoCapitalizeSentences: true,
                    adaptiveStore: nil,
                    habitTracker: nil,
                    historyStore: nil
                ),
                "Expected NO capitalization for ignored Return case '\(ignoredReturnCase.live)'"
            )
        }
    }

    func testPlainSpaceDefaultsNeverRewriteWordsWhileTabInlineFixesRemainAvailable() {
        XCTAssertFalse(ObviousTypoCorrector.defaultAutoCorrectOnSpace)
        XCTAssertFalse(ObviousTypoCorrector.defaultAutoCapitalizeSentences)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wordtail-plain-space-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let adaptiveStore = AdaptiveCorrectionStore(fileURL: dir.appendingPathComponent("adaptive.json"))
        adaptiveStore.recordObservedCorrection(mistype: "rea", corrected: "related", persistAsync: false)
        adaptiveStore.recordObservedCorrection(mistype: "rea", corrected: "related", persistAsync: false)

        let historyStore = UserHistoryStore(fileURL: dir.appendingPathComponent("history.json"))
        let completer = WordCompleter(
            spellCompleter: MockSpellCompleter { _, _ in [] },
            historyStore: historyStore,
            adaptiveStore: adaptiveStore
        )

        // Default Space settings keep Space purely a normal space: no learned replacements, typos, brands, or sentence caps.
        let spaceCases: [(word: String, context: String, atDocStart: Bool)] = [
            ("rea", "use rea", false),
            ("teh", "fix teh", false),
            ("im", "im", true),
            ("iphone", "my iphone", false),
            ("monday", "on monday", false),
            ("hello", "hello", true),
            ("i", "so i", false),
            ("is", "git is", true)
        ]

        for c in spaceCases {
            XCTAssertFalse(
                ObviousTypoCorrector.needsLiveSentenceContextOnSpace(
                    forWord: c.word,
                    rollingBuffer: c.context,
                    autoCorrectTypos: ObviousTypoCorrector.defaultAutoCorrectOnSpace,
                    autoCapitalizeSentences: ObviousTypoCorrector.defaultAutoCapitalizeSentences,
                    adaptiveStore: adaptiveStore
                ),
                "Space should not require live AX context when defaults are off for '\(c.word)'"
            )
            XCTAssertNil(
                ObviousTypoCorrector.evaluateSpaceTransform(
                    forWord: c.word,
                    lineContextIncludingWord: c.context,
                    isAtDocumentStart: c.atDocStart,
                    sliceStartsAtDocumentZero: c.atDocStart,
                    autoCorrectTypos: ObviousTypoCorrector.defaultAutoCorrectOnSpace,
                    autoCapitalizeSentences: ObviousTypoCorrector.defaultAutoCapitalizeSentences,
                    adaptiveStore: adaptiveStore,
                    habitTracker: nil,
                    historyStore: historyStore
                ),
                "Space should stay plain by default for '\(c.word)'"
            )
        }

        // Tab inline typo fixes and normal completions remain active even while Space auto-correct is off by default.
        XCTAssertTrue(completer.enableInlineTypoFix)
        let tehFix = completer.complete(textBeforeCursor: "teh")
        XCTAssertEqual(tehFix?.fullWord, "the")
        XCTAssertEqual(tehFix?.isTypoCorrection, true)

        let definatelyFix = completer.complete(textBeforeCursor: "definately")
        XCTAssertEqual(definatelyFix?.fullWord, "definitely")
        XCTAssertEqual(definatelyFix?.isTypoCorrection, true)

        let prefixCompletion = completer.complete(textBeforeCursor: "im")
        XCTAssertEqual(prefixCompletion?.fullWord, "imessage")
        XCTAssertEqual(prefixCompletion?.isTypoCorrection, false)

        let learnedFix = completer.complete(textBeforeCursor: "rea")
        XCTAssertEqual(learnedFix?.fullWord, "related")
        XCTAssertEqual(learnedFix?.isTypoCorrection, true)

        // Opting into Space auto-correct explicitly still works as before.
        XCTAssertEqual(
            ObviousTypoCorrector.evaluateSpaceTransform(
                forWord: "teh",
                lineContextIncludingWord: "fix teh",
                autoCorrectTypos: true,
                autoCapitalizeSentences: false,
                adaptiveStore: adaptiveStore,
                habitTracker: nil,
                historyStore: historyStore
            )?.replacementText,
            "the"
        )
    }
}
