import CoreGraphics
import XCTest
@testable import WordTailCore

final class OverlayDriftGuardTests: XCTestCase {
    func testDismissesWhenExternalCharacterAppendedOverAfterSpaceGhost() {
        // Regression: after typing "how to use " (showing phrase prediction "this"),
        // an external/remote-desktop insertion of "Z" must immediately dismiss the ghost overlay.
        let rendered = RenderedOverlayAnchor(
            textBeforeCursor: "how to use ",
            isFallbackText: false,
            caretLocation: nil,
            rawAXRect: CGRect(x: 710, y: 540, width: 4, height: 16)
        )
        let observed = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: "how to use Z",
            caretLocation: nil,
            selectionLength: 0,
            axRect: CGRect(x: 714, y: 540, width: 8.5, height: 16)
        )
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: observed))
    }

    func testDoesNotFlickerOnDelayedIdenticalAXNotification() {
        let rendered = RenderedOverlayAnchor(
            textBeforeCursor: "how to use ",
            isFallbackText: false,
            caretLocation: nil,
            rawAXRect: CGRect(x: 710, y: 540, width: 4, height: 16)
        )
        let observed = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: "how to use ",
            caretLocation: nil,
            selectionLength: 0,
            axRect: CGRect(x: 710, y: 540, width: 4, height: 16)
        )
        XCTAssertFalse(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: observed))
    }

    func testAllowsVisualLineSuffixMatchOnSoftWrappedParagraphWithoutFalseDismiss() {
        let rendered = RenderedOverlayAnchor(
            textBeforeCursor: "first visual line wraps cleanly onto how to use ",
            isFallbackText: false,
            caretLocation: nil,
            rawAXRect: CGRect(x: 710, y: 563, width: 4, height: 16)
        )
        let observedSame = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: "how to use ",
            caretLocation: nil,
            selectionLength: 0,
            axRect: CGRect(x: 710, y: 563, width: 4, height: 16)
        )
        XCTAssertFalse(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: observedSame))

        let observedMutated = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: "how to use Z",
            caretLocation: nil,
            selectionLength: 0,
            axRect: CGRect(x: 714, y: 563, width: 8.5, height: 16)
        )
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: observedMutated))
    }

    func testDismissesOnDeletionOrClearedLine() {
        let rendered = RenderedOverlayAnchor(
            textBeforeCursor: "how to use ",
            isFallbackText: false,
            caretLocation: nil,
            rawAXRect: CGRect(x: 710, y: 540, width: 4, height: 16)
        )
        let deletedSpace = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: "how to use",
            caretLocation: nil,
            selectionLength: 0,
            axRect: CGRect(x: 702, y: 540, width: 8, height: 16)
        )
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: deletedSpace))

        let clearedLine = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: "",
            caretLocation: nil,
            selectionLength: 0,
            axRect: nil
        )
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: clearedLine))

        // Repeated trailing character deletion ("aaaa" -> "aaa") must still be detected even when axRect is nil.
        let repeatedRendered = RenderedOverlayAnchor(
            textBeforeCursor: "aaaa",
            isFallbackText: false,
            caretLocation: nil,
            rawAXRect: CGRect(x: 300, y: 400, width: 8, height: 16)
        )
        let repeatedDeleted = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: "aaa",
            caretLocation: nil,
            selectionLength: 0,
            axRect: nil
        )
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(rendered: repeatedRendered, observed: repeatedDeleted))
    }

    func testDoesNotFalseDismissAtSoftWrappedLineStartOrTransientAXMiss() {
        // When caret sits at the start of a soft-wrapped visual line, paragraph fallback or nil text
        // with unchanged caret rect must NOT falsely dismiss the overlay.
        let rendered = RenderedOverlayAnchor(
            textBeforeCursor: "how to use ",
            isFallbackText: false,
            caretLocation: nil,
            rawAXRect: CGRect(x: 646, y: 563, width: 0, height: 16)
        )
        let softWrapUnknownLineText = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: nil,
            caretLocation: nil,
            selectionLength: 0,
            axRect: CGRect(x: 646, y: 563, width: 0, height: 16)
        )
        XCTAssertFalse(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: softWrapUnknownLineText))

        let transientAXMiss = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: nil,
            caretLocation: nil,
            selectionLength: nil,
            axRect: nil
        )
        XCTAssertFalse(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: transientAXMiss))
    }

    func testLongUnchangedLinesAcrossAllLengthsNeverFalseDismiss() {
        // Regression for matched 120-char rendered/probed windows across native Path 1 and Chromium Path 2,
        // including soft-wrapped paragraphs exceeding 80 and 120 characters.
        let baseWords = "the quick brown fox jumps over the lazy dog while typing a very long paragraph inside a rich composer editor window with soft wrapping enabled "
        for len in 1...160 {
            let full = String(baseWords.prefix(len))
            let renderedText = String(full.suffix(OverlayDriftGuard.maxProbeWindowChars))
            let observedText = String(full.suffix(OverlayDriftGuard.maxProbeWindowChars))
            let rendered = RenderedOverlayAnchor(
                textBeforeCursor: renderedText,
                isFallbackText: false,
                caretLocation: nil,
                rawAXRect: CGRect(x: 646, y: 540, width: 8, height: 16)
            )
            let observed = ObservedOverlayAXState(
                focusLost: false,
                textBeforeCursor: observedText,
                caretLocation: nil,
                selectionLength: 0,
                axRect: CGRect(x: 646, y: 540, width: 8, height: 16)
            )
            XCTAssertFalse(
                OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: observed),
                "Unexpected false dismiss for unchanged line of length \(len)"
            )
        }

        // Long soft-wrapped paragraph (> 120 chars) where Path 2 probes only the current visual line.
        let longParagraph = baseWords
        let visualLine = "editor window with soft wrapping enabled "
        XCTAssertGreaterThan(longParagraph.count, OverlayDriftGuard.maxProbeWindowChars)
        XCTAssertTrue(longParagraph.hasSuffix(visualLine))
        let renderedLong = RenderedOverlayAnchor(
            textBeforeCursor: String(longParagraph.suffix(OverlayDriftGuard.maxProbeWindowChars)),
            isFallbackText: false,
            caretLocation: nil,
            rawAXRect: CGRect(x: 820, y: 563, width: 4, height: 16)
        )
        let observedVisualLine = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: visualLine,
            caretLocation: nil,
            selectionLength: 0,
            axRect: CGRect(x: 820, y: 563, width: 4, height: 16)
        )
        XCTAssertFalse(OverlayDriftGuard.shouldDismiss(rendered: renderedLong, observed: observedVisualLine))
    }

    func testDismissesOnFocusLossNonEmptySelectionCaretIndexOrRectDrift() {
        let rendered = RenderedOverlayAnchor(
            textBeforeCursor: "config",
            isFallbackText: false,
            caretLocation: 6,
            rawAXRect: CGRect(x: 300, y: 400, width: 8, height: 16)
        )
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(
            rendered: rendered,
            observed: ObservedOverlayAXState(focusLost: true, textBeforeCursor: nil, caretLocation: nil, selectionLength: nil, axRect: nil)
        ))
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(
            rendered: rendered,
            observed: ObservedOverlayAXState(focusLost: false, textBeforeCursor: "config", caretLocation: 6, selectionLength: 2, axRect: nil)
        ))
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(
            rendered: rendered,
            observed: ObservedOverlayAXState(focusLost: false, textBeforeCursor: "config", caretLocation: 7, selectionLength: 0, axRect: nil)
        ))
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(
            rendered: rendered,
            observed: ObservedOverlayAXState(focusLost: false, textBeforeCursor: nil, caretLocation: nil, selectionLength: 0, axRect: CGRect(x: 308, y: 400, width: 8, height: 16))
        ))
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(
            rendered: rendered,
            observed: ObservedOverlayAXState(focusLost: false, textBeforeCursor: nil, caretLocation: nil, selectionLength: 0, axRect: CGRect(x: 300, y: 422, width: 8, height: 16))
        ))
    }

    func testFallbackTextModeReliesOnCaretGeometryAndSurvivesTransientNilProbe() {
        let rendered = RenderedOverlayAnchor(
            textBeforeCursor: "config",
            isFallbackText: true,
            caretLocation: nil,
            rawAXRect: CGRect(x: 300, y: 400, width: 8, height: 16)
        )
        let transientTimeout = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: nil,
            caretLocation: nil,
            selectionLength: nil,
            axRect: nil
        )
        XCTAssertFalse(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: transientTimeout))

        let rectMoved = ObservedOverlayAXState(
            focusLost: false,
            textBeforeCursor: "some prefix config",
            caretLocation: nil,
            selectionLength: 0,
            axRect: CGRect(x: 310, y: 400, width: 8, height: 16)
        )
        XCTAssertTrue(OverlayDriftGuard.shouldDismiss(rendered: rendered, observed: rectMoved))
    }

    func testRemoteDesktopClientsExcludedByDefaultInInputGuard() {
        let suiteName = "WordTailInputGuardTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let guardInstance = InputGuard(defaults: defaults)

        for bundleID in [
            "com.youqu.todesk.mac",
            "com.apple.ScreenSharing",
            "com.carriez.flutter_hbb",
            "tv.parsec.www",
            "com.philandro.anydesk"
        ] {
            XCTAssertTrue(guardInstance.isBundleDisabled(bundleID), "Expected \(bundleID) to be excluded by default")
            XCTAssertFalse(guardInstance.shouldAllowPrediction(frontmostBundleID: bundleID, cachedRomanLayout: true))
        }
    }
}
