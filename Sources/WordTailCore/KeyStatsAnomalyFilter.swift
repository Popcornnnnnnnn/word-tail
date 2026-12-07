import Foundation

public struct KeyStatsAnomalyBaseline: Equatable, Sendable {
    public let clickDayCount: Int
    public let medianClicks: Int
    public let p90Clicks: Int
    public let keyDayCount: Int
    public let medianKeys: Int
    public let p90Keys: Int

    public init(days: [DailyKeyStatsRecord]) {
        let clickValues = days.map { max(0, $0.totalClicks) }.filter { $0 > 0 }.sorted()
        let keyValues = days.map { max(0, $0.keyPresses) }.filter { $0 > 0 }.sorted()
        self.clickDayCount = clickValues.count
        self.medianClicks = Self.percentile(sorted: clickValues, p: 0.50)
        self.p90Clicks = Self.percentile(sorted: clickValues, p: 0.90)
        self.keyDayCount = keyValues.count
        self.medianKeys = Self.percentile(sorted: keyValues, p: 0.50)
        self.p90Keys = Self.percentile(sorted: keyValues, p: 0.90)
    }

    public static func percentile(sorted: [Int], p: Double) -> Int {
        guard !sorted.isEmpty else { return 0 }
        let clamped = min(1.0, max(0.0, p))
        let idx = Int((Double(sorted.count - 1) * clamped).rounded())
        return sorted[min(sorted.count - 1, max(0, idx))]
    }
}

public struct SanitizedDailyKeyStats: Equatable, Sendable {
    public let record: DailyKeyStatsRecord
    public let filteredAbnormalClicks: Int
    public let filteredAbnormalKeys: Int
    public let hadDistanceAnomaly: Bool

    public var hadAnyAnomaly: Bool {
        filteredAbnormalClicks > 0 || filteredAbnormalKeys > 0 || hadDistanceAnomaly
    }
}

/// Non-destructive telemetry sanitizer that filters physically implausible single-day spikes
/// (such as autoclicker floods, stuck-button loops, or corrupted external imports like 600k clicks/day)
/// without deleting raw stored records or breaking streaks.
public enum KeyStatsAnomalyFilter {
    /// Over 100,000 clicks in a single day (~1.15 clicks/sec for 24h straight) is synthetic/corrupt.
    public static let maxPlausibleDailyClicks = 100_000
    /// Minimum daily click count before relative spike checks can trigger.
    public static let relativeClickAnomalyFloor = 25_000
    /// Extreme click-to-key ratio floor (e.g., 4,312 keys with 618,089 clicks).
    public static let clickToKeyRatioFloor = 40_000

    /// Over 250,000 keystrokes in a single day is physically implausible.
    public static let maxPlausibleDailyKeys = 250_000
    public static let relativeKeyAnomalyFloor = 80_000

    /// Physically implausible single-day mouse (200 km) and scroll (100 km) distances.
    public static let maxPlausibleDailyMouseMeters = 200_000.0
    public static let maxPlausibleDailyScrollMeters = 100_000.0

    /// Synthetic burst ceilings for peak KPS / CPS.
    public static let maxPlausiblePeakKPS = 80
    public static let maxPlausiblePeakCPS = 60

    public static func isAbnormalClicks(
        clicks: Int,
        keys: Int,
        baseline: KeyStatsAnomalyBaseline
    ) -> Bool {
        guard clicks > 0 else { return false }
        if clicks > maxPlausibleDailyClicks {
            return true
        }
        let clicksD = Double(clicks)
        let safeKeysD = Double(max(0, keys))
        if clicks >= clickToKeyRatioFloor && clicksD > max(Double(clickToKeyRatioFloor), safeKeysD * 20.0) {
            return true
        }
        if baseline.clickDayCount >= 7,
           clicks >= relativeClickAnomalyFloor,
           clicksD > max(Double(baseline.p90Clicks) * 10.0, Double(baseline.medianClicks) * 20.0) {
            return true
        }
        return false
    }

    public static func isAbnormalKeys(
        keys: Int,
        baseline: KeyStatsAnomalyBaseline
    ) -> Bool {
        guard keys > 0 else { return false }
        if keys > maxPlausibleDailyKeys {
            return true
        }
        let keysD = Double(keys)
        if baseline.keyDayCount >= 7,
           keys >= relativeKeyAnomalyFloor,
           keysD > max(Double(baseline.p90Keys) * 8.0, Double(baseline.medianKeys) * 15.0) {
            return true
        }
        return false
    }

    public static func sanitizeDay(
        _ day: DailyKeyStatsRecord,
        baseline: KeyStatsAnomalyBaseline
    ) -> SanitizedDailyKeyStats {
        var clean = day
        var filteredClicks = 0
        var filteredKeys = 0
        var hadDistanceAnomaly = false

        // Clamp any negative imported component counters so sums never go negative.
        clean.keyPresses = max(0, clean.keyPresses)
        clean.autoRepeatPresses = max(0, clean.autoRepeatPresses)
        clean.romanKeyPresses = max(0, clean.romanKeyPresses)
        clean.nonRomanKeyPresses = max(0, clean.nonRomanKeyPresses)
        clean.backspacePresses = max(0, clean.backspacePresses)
        clean.leftHandPresses = max(0, clean.leftHandPresses)
        clean.rightHandPresses = max(0, clean.rightHandPresses)
        clean.leftClicks = max(0, clean.leftClicks)
        clean.rightClicks = max(0, clean.rightClicks)
        clean.middleClicks = max(0, clean.middleClicks)
        clean.sideBackClicks = max(0, clean.sideBackClicks)
        clean.sideForwardClicks = max(0, clean.sideForwardClicks)
        clean.peakKPS = max(0, clean.peakKPS)
        clean.peakCPS = max(0, clean.peakCPS)
        clean.tabsAccepted = max(0, clean.tabsAccepted)
        clean.charactersSaved = max(0, clean.charactersSaved)
        clean.hourlyKeys = clean.hourlyKeys.map { max(0, $0) }
        clean.hourlyClicks = clean.hourlyClicks.map { max(0, $0) }
        for bid in Array(clean.appStats.keys) {
            guard var app = clean.appStats[bid] else { continue }
            app.keyPresses = max(0, app.keyPresses)
            app.leftClicks = max(0, app.leftClicks)
            app.rightClicks = max(0, app.rightClicks)
            app.otherClicks = max(0, app.otherClicks)
            app.tabsAccepted = max(0, app.tabsAccepted)
            app.charactersSaved = max(0, app.charactersSaved)
            clean.appStats[bid] = app
        }

        let rawClicks = clean.totalClicks
        let rawKeys = clean.keyPresses

        if isAbnormalClicks(clicks: rawClicks, keys: rawKeys, baseline: baseline) {
            filteredClicks = rawClicks
            clean.leftClicks = 0
            clean.rightClicks = 0
            clean.middleClicks = 0
            clean.sideBackClicks = 0
            clean.sideForwardClicks = 0
            clean.hourlyClicks = Array(repeating: 0, count: 24)
            clean.peakCPS = 0
            for bid in clean.appStats.keys {
                clean.appStats[bid]?.leftClicks = 0
                clean.appStats[bid]?.rightClicks = 0
                clean.appStats[bid]?.otherClicks = 0
            }
        } else if clean.peakCPS > maxPlausiblePeakCPS {
            clean.peakCPS = 0
        }

        if isAbnormalKeys(keys: rawKeys, baseline: baseline) {
            filteredKeys = rawKeys
            clean.keyPresses = 0
            clean.autoRepeatPresses = 0
            clean.romanKeyPresses = 0
            clean.nonRomanKeyPresses = 0
            clean.backspacePresses = 0
            clean.leftHandPresses = 0
            clean.rightHandPresses = 0
            clean.keyHeatmapCounts = [:]
            clean.shortcutCounts = [:]
            clean.hourlyKeys = Array(repeating: 0, count: 24)
            clean.peakKPS = 0
            for bid in clean.appStats.keys {
                clean.appStats[bid]?.keyPresses = 0
                clean.appStats[bid]?.keyHeatmapCounts = nil
            }
        } else if clean.peakKPS > maxPlausiblePeakKPS {
            clean.peakKPS = 0
        }

        let maxMousePx = maxPlausibleDailyMouseMeters / KeyStatsAggregateSnapshot.metersPerPixel
        if !clean.mouseDistancePx.isFinite || clean.mouseDistancePx < 0 || clean.mouseDistancePx > maxMousePx {
            clean.mouseDistancePx = 0
            hadDistanceAnomaly = true
        }

        let maxScrollPx = maxPlausibleDailyScrollMeters / KeyStatsAggregateSnapshot.metersPerPixel
        if !clean.scrollDistancePx.isFinite || clean.scrollDistancePx < 0 || clean.scrollDistancePx > maxScrollPx {
            clean.scrollDistancePx = 0
            for bid in clean.appStats.keys {
                clean.appStats[bid]?.scrollDistancePx = 0
            }
            hadDistanceAnomaly = true
        }

        return SanitizedDailyKeyStats(
            record: clean,
            filteredAbnormalClicks: filteredClicks,
            filteredAbnormalKeys: filteredKeys,
            hadDistanceAnomaly: hadDistanceAnomaly
        )
    }

    /// Computes a robust upper scale cap (95th percentile when >= 14 active days exist)
    /// so one unusually high-volume day does not flatten color contrast across a 53-week calendar heatmap.
    public static func robustHeatmapScaleCap(for days: [CalendarActivityDay]) -> Int {
        let activeTotals = days.map(\.totalActions).filter { $0 > 0 }.sorted()
        guard let maxVal = activeTotals.last else { return 50 }
        guard activeTotals.count >= 14 else { return max(50, maxVal) }
        return max(50, KeyStatsAnomalyBaseline.percentile(sorted: activeTotals, p: 0.95))
    }
}
