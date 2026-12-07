import Foundation

public enum WordHeatmapMetric: String, CaseIterable, Identifiable, Sendable {
    case allWords = "Typed"
    case tabAccepted = "Tab"
    case charsSaved = "Saved"

    public var id: String { rawValue }

    public var supportsAppFilter: Bool {
        self == .allWords
    }
}

public struct WordHeatmapAppUsage: Equatable, Identifiable, Sendable {
    public var id: String { bundleID }
    public let bundleID: String
    public let displayName: String
    public let count: Int

    public init(bundleID: String, displayName: String, count: Int) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.count = count
    }
}

public struct WordHeatmapEntry: Equatable, Identifiable, Sendable {
    public var id: String { lowercasedWord }
    public let lowercasedWord: String
    public let word: String
    public let heatValue: Int
    public let totalUses: Int
    public let tabAccepts: Int
    public let charsSaved: Int
    public let isCustom: Bool
    public let intensity: Double
    public let sharePercent: Double
    public let topApps: [WordHeatmapAppUsage]

    public init(
        lowercasedWord: String,
        word: String,
        heatValue: Int,
        totalUses: Int,
        tabAccepts: Int,
        charsSaved: Int,
        isCustom: Bool,
        intensity: Double,
        sharePercent: Double,
        topApps: [WordHeatmapAppUsage] = []
    ) {
        self.lowercasedWord = lowercasedWord
        self.word = word
        self.heatValue = heatValue
        self.totalUses = totalUses
        self.tabAccepts = tabAccepts
        self.charsSaved = charsSaved
        self.isCustom = isCustom
        self.intensity = intensity
        self.sharePercent = sharePercent
        self.topApps = topApps
    }
}

public struct WordHeatmapAppOption: Equatable, Identifiable, Sendable {
    public var id: String { bundleID }
    public let bundleID: String
    public let displayName: String
    public let totalUses: Int
    public let uniqueWordCount: Int

    public init(bundleID: String, displayName: String, totalUses: Int, uniqueWordCount: Int) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.totalUses = totalUses
        self.uniqueWordCount = uniqueWordCount
    }
}

public struct WordHeatmapSnapshot: Equatable, Sendable {
    public let metric: WordHeatmapMetric
    public let selectedBundleID: String?
    public let hideCommonWords: Bool
    public let entries: [WordHeatmapEntry]
    public let totalHeatValue: Int
    public let totalUniqueWords: Int
    public let filteredCommonWordCount: Int
    public let availableApps: [WordHeatmapAppOption]

    public var isEmpty: Bool { entries.isEmpty }

    public init(
        metric: WordHeatmapMetric = .allWords,
        selectedBundleID: String? = nil,
        hideCommonWords: Bool = true,
        entries: [WordHeatmapEntry] = [],
        totalHeatValue: Int = 0,
        totalUniqueWords: Int = 0,
        filteredCommonWordCount: Int = 0,
        availableApps: [WordHeatmapAppOption] = []
    ) {
        self.metric = metric
        self.selectedBundleID = selectedBundleID
        self.hideCommonWords = hideCommonWords
        self.entries = entries
        self.totalHeatValue = totalHeatValue
        self.totalUniqueWords = totalUniqueWords
        self.filteredCommonWordCount = filteredCommonWordCount
        self.availableApps = availableApps
    }

    public static let empty = WordHeatmapSnapshot()
}

public struct WordUsageSnapshot: Equatable, Sendable {
    public let acceptedCounts: [String: Int]
    public let appVocabulary: [String: [String: Int]]
    public let customWords: Set<String>
    public let customCasing: [String: String]

    public init(
        acceptedCounts: [String: Int] = [:],
        appVocabulary: [String: [String: Int]] = [:],
        customWords: Set<String> = [],
        customCasing: [String: String] = [:]
    ) {
        self.acceptedCounts = acceptedCounts
        self.appVocabulary = appVocabulary
        self.customWords = customWords
        self.customCasing = customCasing
    }
}

public enum WordHeatmapBuilder {
    /// High-frequency English function words hidden when "Hide common" is active in Typed mode
    /// so domain vocabulary and personal writing habits stand out cleanly.
    public static let commonStopWords: Set<String> = [
        "the", "and", "for", "that", "this", "with", "you", "are", "not", "but",
        "from", "have", "has", "had", "was", "were", "will", "would", "could", "should",
        "can", "all", "any", "one", "two", "out", "our", "your", "their", "them",
        "they", "then", "than", "there", "here", "when", "what", "which", "where", "who",
        "how", "why", "into", "onto", "about", "just", "more", "some", "very", "also",
        "only", "like", "make", "get", "got", "use", "used", "using", "been", "being",
        "its", "his", "her", "she", "him", "did", "does", "done", "still", "even",
        "much", "most", "such", "over", "after", "before", "other", "each", "now", "way",
        "too", "well", "may", "might", "must", "let", "see", "need", "want", "know",
        "think", "going", "don't", "can't", "won't", "i'm", "it's", "that's", "you're",
        "we're", "they're", "didn't", "doesn't", "isn't", "aren't", "wasn't", "weren't",
        "because", "while", "through", "between", "without", "within", "under", "again",
        "same", "both", "these", "those", "back", "down", "first", "good", "new"
    ]

    public static func build(
        usageSnapshot: WordUsageSnapshot,
        savedByWord: [String: Int],
        appDisplayNames: [String: String] = [:],
        metric: WordHeatmapMetric = .allWords,
        selectedBundleID: String? = nil,
        hideCommonWords: Bool = true,
        limit: Int = 36
    ) -> WordHeatmapSnapshot {
        let clampedLimit = max(1, limit)

        // Build per-app index and available app list
        var availableApps: [WordHeatmapAppOption] = []
        var perWordApps: [String: [(bundleID: String, count: Int)]] = [:]
        var appTotalByWord: [String: Int] = [:]

        for (bundleID, words) in usageSnapshot.appVocabulary where !bundleID.isEmpty {
            var appSum = 0
            var appUnique = 0
            for (rawWord, rawCount) in words where rawCount > 0 {
                let lower = rawWord.lowercased()
                appSum += rawCount
                appUnique += 1
                appTotalByWord[lower, default: 0] += rawCount
                perWordApps[lower, default: []].append((bundleID, rawCount))
            }
            if appSum > 0 {
                availableApps.append(
                    WordHeatmapAppOption(
                        bundleID: bundleID,
                        displayName: resolveDisplayName(for: bundleID, lookup: appDisplayNames),
                        totalUses: appSum,
                        uniqueWordCount: appUnique
                    )
                )
            }
        }
        availableApps.sort { lhs, rhs in
            if lhs.totalUses != rhs.totalUses { return lhs.totalUses > rhs.totalUses }
            let cmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.bundleID < rhs.bundleID
        }

        let effectiveBundleID: String? = {
            guard metric.supportsAppFilter,
                  let selectedBundleID,
                  usageSnapshot.appVocabulary[selectedBundleID] != nil else {
                return nil
            }
            return selectedBundleID
        }()

        // Collect candidate words and compute metric value
        var candidateWords = Set<String>()
        switch metric {
        case .allWords:
            if let bid = effectiveBundleID, let bucket = usageSnapshot.appVocabulary[bid] {
                for (w, c) in bucket where c > 0 {
                    candidateWords.insert(w.lowercased())
                }
            } else {
                candidateWords.formUnion(appTotalByWord.keys)
                for (w, c) in usageSnapshot.acceptedCounts where c > 0 {
                    candidateWords.insert(w.lowercased())
                }
            }
        case .tabAccepted:
            for (w, c) in usageSnapshot.acceptedCounts where c > 0 {
                candidateWords.insert(w.lowercased())
            }
        case .charsSaved:
            for (w, c) in savedByWord where c > 0 {
                candidateWords.insert(w.lowercased())
            }
        }

        // Normalize accepted and saved lookups to lowercase safely
        var acceptedLower: [String: Int] = [:]
        for (w, c) in usageSnapshot.acceptedCounts where c > 0 {
            acceptedLower[w.lowercased(), default: 0] += c
        }
        var savedLower: [String: Int] = [:]
        for (w, c) in savedByWord where c > 0 {
            savedLower[w.lowercased(), default: 0] += c
        }

        // Build per-bundle normalized lookup if filtered
        var selectedAppCounts: [String: Int] = [:]
        if let bid = effectiveBundleID, let bucket = usageSnapshot.appVocabulary[bid] {
            for (w, c) in bucket where c > 0 {
                selectedAppCounts[w.lowercased(), default: 0] += c
            }
        }

        struct RawItem {
            let lower: String
            let display: String
            let heatValue: Int
            let totalUses: Int
            let tabAccepts: Int
            let charsSaved: Int
            let isCustom: Bool
        }

        var filteredCommonCount = 0
        var rawItems: [RawItem] = []
        rawItems.reserveCapacity(candidateWords.count)

        for lower in candidateWords {
            let isCustom = usageSnapshot.customWords.contains(lower)
            if hideCommonWords && metric == .allWords && !isCustom && commonStopWords.contains(lower) {
                filteredCommonCount += 1
                continue
            }

            let tabAccepts = acceptedLower[lower, default: 0]
            let charsSaved = savedLower[lower, default: 0]
            let appSum = appTotalByWord[lower, default: 0]
            let totalUses: Int
            if let _ = effectiveBundleID {
                totalUses = selectedAppCounts[lower, default: 0]
            } else {
                // `recordAcceptance` increments both `counts` and `appVocabulary[bundleID]` when a bundleID is known,
                // so taking max avoids double-counting while still capturing completions without a bundleID.
                totalUses = max(appSum, tabAccepts)
            }

            let heatValue: Int
            switch metric {
            case .allWords:
                heatValue = totalUses
            case .tabAccepted:
                heatValue = tabAccepts
            case .charsSaved:
                heatValue = charsSaved
            }
            guard heatValue > 0 else { continue }

            let display = usageSnapshot.customCasing[lower] ?? lower
            rawItems.append(
                RawItem(
                    lower: lower,
                    display: display,
                    heatValue: heatValue,
                    totalUses: totalUses,
                    tabAccepts: tabAccepts,
                    charsSaved: charsSaved,
                    isCustom: isCustom
                )
            )
        }

        rawItems.sort { lhs, rhs in
            if lhs.heatValue != rhs.heatValue { return lhs.heatValue > rhs.heatValue }
            if lhs.totalUses != rhs.totalUses { return lhs.totalUses > rhs.totalUses }
            return lhs.lower < rhs.lower
        }

        let totalHeatValue = rawItems.reduce(0) { $0 + $1.heatValue }
        let totalUniqueWords = rawItems.count
        let visibleItems = Array(rawItems.prefix(clampedLimit))
        let maxHeat = max(1, visibleItems.first?.heatValue ?? 1)
        let minHeat = visibleItems.last?.heatValue ?? maxHeat
        let heatSpan = maxHeat - minHeat

        let entries: [WordHeatmapEntry] = visibleItems.map { item in
            let intensity: Double
            if heatSpan > 0 {
                let normalized = Double(item.heatValue - minHeat) / Double(heatSpan)
                intensity = 0.08 + 0.92 * pow(normalized, 0.78)
            } else {
                intensity = 1.0
            }
            let share = totalHeatValue > 0 ? (Double(item.heatValue) / Double(totalHeatValue)) * 100.0 : 0.0
            let topApps: [WordHeatmapAppUsage] = (perWordApps[item.lower] ?? [])
                .sorted { lhs, rhs in
                    if lhs.count != rhs.count { return lhs.count > rhs.count }
                    return lhs.bundleID < rhs.bundleID
                }
                .prefix(3)
                .map { pair in
                    WordHeatmapAppUsage(
                        bundleID: pair.bundleID,
                        displayName: resolveDisplayName(for: pair.bundleID, lookup: appDisplayNames),
                        count: pair.count
                    )
                }

            return WordHeatmapEntry(
                lowercasedWord: item.lower,
                word: item.display,
                heatValue: item.heatValue,
                totalUses: item.totalUses,
                tabAccepts: item.tabAccepts,
                charsSaved: item.charsSaved,
                isCustom: item.isCustom,
                intensity: intensity,
                sharePercent: share,
                topApps: topApps
            )
        }

        return WordHeatmapSnapshot(
            metric: metric,
            selectedBundleID: effectiveBundleID,
            hideCommonWords: hideCommonWords,
            entries: entries,
            totalHeatValue: totalHeatValue,
            totalUniqueWords: totalUniqueWords,
            filteredCommonWordCount: filteredCommonCount,
            availableApps: availableApps
        )
    }

    public static func resolveDisplayName(for bundleID: String, lookup: [String: String]) -> String {
        if let mapped = lookup[bundleID], !mapped.isEmpty {
            return mapped
        }
        let last = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        if last.isEmpty { return bundleID }
        return last.prefix(1).uppercased() + last.dropFirst()
    }
}
