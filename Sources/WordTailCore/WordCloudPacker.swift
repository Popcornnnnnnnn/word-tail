import AppKit
import CoreGraphics
import Foundation

public struct PlacedCloudWord: Equatable, Identifiable, Sendable {
    public var id: String { entry.id }
    public let entry: WordHeatmapEntry
    public let frame: CGRect
    public let fontSize: CGFloat
    public let isBold: Bool
    public let isVertical: Bool

    public init(
        entry: WordHeatmapEntry,
        frame: CGRect,
        fontSize: CGFloat,
        isBold: Bool,
        isVertical: Bool
    ) {
        self.entry = entry
        self.frame = frame
        self.fontSize = fontSize
        self.isBold = isBold
        self.isVertical = isVertical
    }
}

/// Deterministic, non-overlapping tight rectangular word cloud packer using a full-canvas
/// elliptical spiral plus center-outward pocket scan with real AppKit glyph metrics.
public enum WordCloudPacker {
    public static func pack(
        entries: [WordHeatmapEntry],
        in canvasSize: CGSize,
        seed: UInt64 = 0x574F_5244_5441_494C,
        minFontSize: CGFloat = 9.5,
        maxFontSize: CGFloat = 38.0,
        verticalRatio: Double = 0.20
    ) -> [PlacedCloudWord] {
        guard !entries.isEmpty, canvasSize.width >= 120, canvasSize.height >= 80 else {
            return []
        }

        var rng = SeededGenerator(state: seed == 0 ? 1 : seed)
        let inset: CGFloat = 4.0
        let bounds = CGRect(
            x: inset,
            y: inset,
            width: max(40, canvasSize.width - inset * 2),
            height: max(40, canvasSize.height - inset * 2)
        )
        let maxRx = bounds.width * 0.52
        let maxRy = bounds.height * 0.52

        var placed: [PlacedCloudWord] = []
        var occupiedRects: [CGRect] = []
        placed.reserveCapacity(entries.count)
        occupiedRects.reserveCapacity(entries.count)

        var verticalPlacedCount = 0
        let total = entries.count

        for (index, entry) in entries.enumerated() {
            let rankRatio = total > 1 ? 1.0 - (Double(index) / Double(total - 1)) : 1.0
            let visualWeight = min(1.0, max(0.0, 0.68 * entry.intensity + 0.32 * pow(rankRatio, 1.45)))
            let baseFontSize = minFontSize + CGFloat(pow(visualWeight, 1.55)) * (maxFontSize - minFontSize)
            let isBold = (index < 6) || (entry.intensity >= 0.58)

            let allowVertical = index >= 3
                && entry.word.count <= 13
                && verticalPlacedCount < max(4, total / 5)
            let preferVertical = allowVertical && rng.nextUnitDouble() < verticalRatio

            var placedThisWord = false
            for shrinkAttempt in 0..<4 where !placedThisWord {
                let candidateSize = max(minFontSize * 0.92, baseFontSize * pow(0.84, CGFloat(shrinkAttempt)))
                let orientations: [Bool] = allowVertical
                    ? (preferVertical ? [true, false] : [false, true])
                    : [false]

                for isVertical in orientations where !placedThisWord {
                    if isVertical && candidateSize > bounds.height * 0.20 {
                        continue
                    }

                    let measured = measureWord(entry.word, fontSize: candidateSize, isBold: isBold)
                    let boxW = isVertical ? measured.height : measured.width
                    let boxH = isVertical ? measured.width : measured.height

                    if boxW > bounds.width * 0.86 || boxH > bounds.height * 0.86 {
                        continue
                    }

                    if let rect = findPlacement(
                        boxW: boxW,
                        boxH: boxH,
                        bounds: bounds,
                        maxRx: maxRx,
                        maxRy: maxRy,
                        index: index,
                        occupiedRects: occupiedRects,
                        rng: &rng
                    ) {
                        occupiedRects.append(rect)
                        if isVertical {
                            verticalPlacedCount += 1
                        }
                        placed.append(
                            PlacedCloudWord(
                                entry: entry,
                                frame: rect,
                                fontSize: candidateSize,
                                isBold: isBold,
                                isVertical: isVertical
                            )
                        )
                        placedThisWord = true
                    }
                }
            }
        }

        // Optically center the packed bounding box inside the canvas.
        guard let firstFrame = placed.first?.frame else { return placed }
        var unionRect = firstFrame
        for item in placed.dropFirst() {
            unionRect = unionRect.union(item.frame)
        }
        let dx = bounds.midX - unionRect.midX
        let dy = bounds.midY - unionRect.midY
        if abs(dx) > 0.5 || abs(dy) > 0.5 {
            placed = placed.map { item in
                PlacedCloudWord(
                    entry: item.entry,
                    frame: item.frame.offsetBy(dx: dx, dy: dy),
                    fontSize: item.fontSize,
                    isBold: item.isBold,
                    isVertical: item.isVertical
                )
            }
        }
        return placed
    }

    private static func findPlacement(
        boxW: CGFloat,
        boxH: CGFloat,
        bounds: CGRect,
        maxRx: CGFloat,
        maxRy: CGFloat,
        index: Int,
        occupiedRects: [CGRect],
        rng: inout SeededGenerator
    ) -> CGRect? {
        // Phase 1: Full-canvas elliptical Archimedean spiral from near center
        let jitterScale: CGFloat = index == 0 ? 0.03 : (index < 6 ? 0.12 : 0.24)
        let startX = bounds.midX + CGFloat(rng.nextUnitDouble() - 0.5) * bounds.width * jitterScale
        let startY = bounds.midY + CGFloat(rng.nextUnitDouble() - 0.5) * bounds.height * jitterScale
        let startAngle = rng.nextUnitDouble() * .pi * 2.0
        let direction: Double = rng.nextUnitDouble() < 0.5 ? 1.0 : -1.0

        let spiralSteps = 420
        let turns = 12.0
        let maxAngle = turns * .pi * 2.0

        for step in 0...spiralSteps {
            let progress = Double(step) / Double(spiralSteps)
            let theta = startAngle + direction * progress * maxAngle
            let cx = startX + CGFloat(cos(theta) * progress) * maxRx
            let cy = startY + CGFloat(sin(theta) * progress) * maxRy

            let rect = CGRect(x: cx - boxW * 0.5, y: cy - boxH * 0.5, width: boxW, height: boxH)
            guard bounds.contains(rect) else { continue }
            if !intersectsAny(rect.insetBy(dx: -1.2, dy: -1.0), in: occupiedRects) {
                return rect
            }
        }

        // Phase 2: Fast rectangular pocket scan across the full canvas (sorted by distance to center)
        let usableW = bounds.width - boxW
        let usableH = bounds.height - boxH
        guard usableW >= 0, usableH >= 0 else { return nil }

        let stepX: CGFloat = max(8.0, min(14.0, usableW / 24.0))
        let stepY: CGFloat = max(5.0, min(9.0, usableH / 18.0))
        var bestRect: CGRect?
        var bestDistSq: CGFloat = .greatestFiniteMagnitude
        let invW = 1.0 / max(1.0, bounds.width)
        let invH = 1.0 / max(1.0, bounds.height)

        var y = bounds.minY
        while y <= bounds.maxY - boxH + 0.5 {
            var x = bounds.minX
            while x <= bounds.maxX - boxW + 0.5 {
                let rect = CGRect(x: x, y: y, width: boxW, height: boxH)
                let nx = (rect.midX - bounds.midX) * invW
                let ny = (rect.midY - bounds.midY) * invH
                let distSq = nx * nx + ny * ny
                if distSq < bestDistSq && !intersectsAny(rect.insetBy(dx: -1.2, dy: -1.0), in: occupiedRects) {
                    bestDistSq = distSq
                    bestRect = rect
                }
                x += stepX
            }
            y += stepY
        }
        return bestRect
    }

    private static func measureWord(_ word: String, fontSize: CGFloat, isBold: Bool) -> CGSize {
        let weight: NSFont.Weight = isBold ? .bold : .semibold
        let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let raw = (word as NSString).size(withAttributes: attrs)
        let tightHeight = max(fontSize * 0.96, ceil(font.ascender - font.descender) * 0.92)
        return CGSize(
            width: ceil(raw.width) + 3.0,
            height: min(ceil(raw.height), tightHeight) + 1.0
        )
    }

    private static func intersectsAny(_ candidate: CGRect, in rects: [CGRect]) -> Bool {
        for r in rects {
            if candidate.intersects(r) {
                return true
            }
        }
        return false
    }

    private struct SeededGenerator {
        var state: UInt64

        mutating func nextUInt64() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func nextUnitDouble() -> Double {
            Double(nextUInt64() >> 11) * (1.0 / Double(1 << 53))
        }
    }
}
