import CoreGraphics
import Foundation

/// Snapshot of the rendered inline/pill ghost overlay's text and AX caret anchor
/// used to detect external editor mutations that bypassed the key event tap
/// (e.g. remote-desktop synthetic injection, IME commits, voice dictation, or tap recovery).
public struct RenderedOverlayAnchor: Equatable, Sendable {
    public let textBeforeCursor: String
    public let isFallbackText: Bool
    public let caretLocation: Int?
    public let rawAXRect: CGRect

    public init(
        textBeforeCursor: String,
        isFallbackText: Bool,
        caretLocation: Int?,
        rawAXRect: CGRect
    ) {
        self.textBeforeCursor = textBeforeCursor
        self.isFallbackText = isFallbackText
        self.caretLocation = caretLocation
        self.rawAXRect = rawAXRect
    }
}

/// Live Accessibility state probed from the currently focused element while a ghost overlay is visible.
public struct ObservedOverlayAXState: Equatable, Sendable {
    public let focusLost: Bool
    public let textBeforeCursor: String?
    public let caretLocation: Int?
    public let selectionLength: Int?
    public let axRect: CGRect?

    public init(
        focusLost: Bool,
        textBeforeCursor: String?,
        caretLocation: Int?,
        selectionLength: Int?,
        axRect: CGRect?
    ) {
        self.focusLost = focusLost
        self.textBeforeCursor = textBeforeCursor
        self.caretLocation = caretLocation
        self.selectionLength = selectionLength
        self.axRect = axRect
    }
}

/// Pure drift detector deciding whether a visible ghost overlay has gone stale relative to
/// the host editor's live Accessibility state.
public enum OverlayDriftGuard {
    public static let maxAllowedCaretDriftXPt: CGFloat = 2.5
    public static let maxAllowedCaretDriftYPt: CGFloat = 3.0

    public static func shouldDismiss(
        rendered: RenderedOverlayAnchor,
        observed: ObservedOverlayAXState
    ) -> Bool {
        if observed.focusLost {
            return true
        }
        if let selLen = observed.selectionLength, selLen != 0 {
            return true
        }
        if let renderedLoc = rendered.caretLocation,
           let observedLoc = observed.caretLocation,
           renderedLoc != observedLoc {
            return true
        }
        if !rendered.isFallbackText,
           let rawObservedText = observed.textBeforeCursor {
            let renderedLine = lastNormalizedLine(from: rendered.textBeforeCursor)
            let observedLine = lastNormalizedLine(from: rawObservedText)
            if observedLine.isEmpty {
                if !renderedLine.isEmpty {
                    return true
                }
            } else if renderedLine.isEmpty {
                return true
            } else {
                // `observedLine` may come from a single visual line (`AXLineTextMarkerRangeForTextMarker`)
                // while `renderedLine` came from a multi-line soft-wrapped paragraph: allow a strict suffix
                // match only at a plausible soft-wrap boundary (whitespace/punctuation), while catching
                // appended, deleted (including repeated trailing chars like "aaaa" -> "aaa"), or replaced text.
                let compareWindow = min(32, min(renderedLine.count, observedLine.count))
                if observedLine.count == renderedLine.count {
                    if String(renderedLine.suffix(compareWindow)) != String(observedLine.suffix(compareWindow)) {
                        return true
                    }
                } else if observedLine.count < renderedLine.count {
                    let obsTail = String(observedLine.suffix(compareWindow))
                    if !renderedLine.hasSuffix(obsTail) {
                        return true
                    }
                    // Guard against trailing deletion on repeated characters (e.g. "aaaa" -> "aaa"):
                    // a shorter visual-line slice from a soft wrap must sit after a non-alphanumeric boundary.
                    if observedLine.count < renderedLine.count,
                       let boundaryIdx = renderedLine.index(renderedLine.endIndex, offsetBy: -observedLine.count, limitedBy: renderedLine.startIndex),
                       boundaryIdx > renderedLine.startIndex {
                        let charBeforeSlice = renderedLine[renderedLine.index(before: boundaryIdx)]
                        if charBeforeSlice.isLetter || charBeforeSlice.isNumber {
                            return true
                        }
                    }
                } else {
                    if !observedLine.hasSuffix(String(renderedLine.suffix(compareWindow))) {
                        return true
                    }
                    // If `renderedLine` was not truncated at the 80–120 char window, a longer observed
                    // line means characters were inserted earlier on the same line.
                    if renderedLine.count < 80 {
                        return true
                    }
                }
            }
        }
        if let obsRect = observed.axRect,
           obsRect.origin.x.isFinite,
           obsRect.origin.y.isFinite,
           obsRect.width.isFinite,
           obsRect.height.isFinite,
           obsRect.height >= 9 {
            if abs(obsRect.maxX - rendered.rawAXRect.maxX) > maxAllowedCaretDriftXPt
                || abs(obsRect.origin.y - rendered.rawAXRect.origin.y) > maxAllowedCaretDriftYPt {
                return true
            }
        }
        return false
    }

    private static func lastNormalizedLine(from raw: String) -> String {
        let cleaned = ObviousTypoCorrector.cleanAccessibilityText(raw)
        let lastLine = cleaned.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last
        return lastLine.map(String.init) ?? cleaned
    }
}
