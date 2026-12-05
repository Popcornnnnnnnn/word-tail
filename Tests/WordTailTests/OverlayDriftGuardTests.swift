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
