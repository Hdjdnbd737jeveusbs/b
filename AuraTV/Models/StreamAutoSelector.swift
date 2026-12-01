import Foundation

// MARK: - Smart Stream Auto-Selector (4K 60Hz HDR10+ / HLG Display Ladder)

enum StreamDynamicRangeTier: Int, Comparable, Hashable, Sendable {
    case hdr10Plus = 0
    case hdr10 = 1
    case hlg = 2
    case sdr = 3
    case incompatibleDolbyVisionOnly = 99

    static func < (lhs: StreamDynamicRangeTier, rhs: StreamDynamicRangeTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var displayName: String {
        switch self {
        case .hdr10Plus: return "HDR10+"
        case .hdr10: return "HDR10"
        case .hlg: return "HLG"
        case .sdr: return "SDR"
        case .incompatibleDolbyVisionOnly: return "Dolby Vision"
        }
    }
}

enum StreamSourceQuality: Int, Comparable, Hashable, Sendable {
    case remux = 0
    case bluRay = 1
    case webDL = 2
    case webRip = 3
    case other = 4

    static func < (lhs: StreamSourceQuality, rhs: StreamSourceQuality) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var displayName: String? {
        switch self {
        case .remux: return "REMUX"
        case .bluRay: return "BluRay"
        case .webDL: return "WEB-DL"
        case .webRip: return "WEBRip"
        case .other: return nil
        }
    }
}

enum StreamCacheAvailability: Int, Comparable, Hashable, Sendable {
    case cached = 0
    case neutral = 1
    case uncachedOrP2P = 2

    static func < (lhs: StreamCacheAvailability, rhs: StreamCacheAvailability) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct StreamEvaluation: Sendable, Equatable {
    let isPlayable: Bool
    let cacheAvailability: StreamCacheAvailability
    let resolution: StreamResolution
    let dynamicRangeTier: StreamDynamicRangeTier
    let sourceQuality: StreamSourceQuality
    let estimatedBitrateKbps: Int
    let estimatedSizeBytes: Int64
    let isIncompatibleDolbyVisionOnly: Bool
    let originalIndex: Int

    /// Ladder priority matching:
    /// 1. 4K + HDR10+ (including hybrid DV + HDR10+)
    /// 2. 4K + HDR10 (including hybrid DV + HDR10 and DV Profile 7/8)
    /// 3. 4K + HLG
    /// 4. 4K + SDR
    /// 5. 1080p (HDR10+ > HDR10 > HLG > SDR)
    /// 6. Best remaining compatible playable stream (720p > 480p > Unknown)
    /// 999. Incompatible Dolby Vision-only (Profile 5 / DV without HDR10 fallback)
    var displayTierRank: Int {
        guard !isIncompatibleDolbyVisionOnly else { return 999 }
        switch resolution {
        case .uhd4k:
            return dynamicRangeTier.rawValue // 0..3
        case .fhd1080p:
            return 10 + dynamicRangeTier.rawValue // 10..13
        case .hd720p:
            return 20 + dynamicRangeTier.rawValue // 20..23
        case .sd480p:
            return 30 + dynamicRangeTier.rawValue // 30..33
        case .unknown:
            return 40 + dynamicRangeTier.rawValue // 40..43
        }
    }
}

struct StreamAutoSelector: Sendable {

    private static let fileSizeBytesRegex = try? NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*(TB|GB|MB|TIB|GIB|MIB)\b"#,
        options: .caseInsensitive
    )
    private static let bitrateMbpsRegex = try? NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*MBPS\b"#,
        options: .caseInsensitive
    )
    private static let bitrateKbpsRegex = try? NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*KBPS\b"#,
        options: .caseInsensitive
    )

    // MARK: - Evaluation

    static func evaluate(_ stream: StremioStream, originalIndex: Int = 0) -> StreamEvaluation {
        let rawPieces = [stream.name, stream.title, stream.description, stream.behaviorHints?.filename]
            .compactMap { $0 }
        let combinedOriginal = rawPieces.joined(separator: " ")
        let upper = combinedOriginal.uppercased()

        let trimmedURL = stream.url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parsedURL = URL(string: trimmedURL)
        let scheme = parsedURL?.scheme?.lowercased()
        let isPlayable = !trimmedURL.isEmpty && (scheme == "http" || scheme == "https")

        // 1. Resolution
        let resolution: StreamResolution
        if upper.contains("2160") || upper.contains("4K") || upper.contains("UHD") {
            resolution = .uhd4k
        } else if upper.contains("1080") {
            resolution = .fhd1080p
        } else if upper.contains("720") {
            resolution = .hd720p
        } else if upper.contains("480") {
            resolution = .sd480p
        } else {
            resolution = .unknown
        }

        // 2. Source Quality (Remux > BluRay > WEB-DL > WEBRip > Other)
        let sourceQuality: StreamSourceQuality
        if upper.contains("REMUX") || upper.contains("BDREMUX") || upper.contains("UHD REMUX") {
            sourceQuality = .remux
        } else if upper.contains("BLURAY")
            || upper.contains("BLU-RAY")
            || upper.contains("BDRIP")
            || upper.contains("BRRIP")
            || upper.contains("BDMV") {
            sourceQuality = .bluRay
        } else if upper.contains("WEB-DL") || upper.contains("WEBDL") || upper.contains("WEB.DL") {
            sourceQuality = .webDL
        } else if upper.contains("WEBRIP") || upper.contains("WEB-RIP") || upper.contains("WEB.RIP") {
            sourceQuality = .webRip
        } else {
            sourceQuality = .other
        }

        // 3. HDR / Dolby Vision compatibility analysis for HDR10+ / HLG display
        let hasHDR10Plus = containsRegex(#"HDR10\+|HDR10PLUS|HDR10\s*\+"#, in: upper)
        let strippedHDR10Plus = upper.replacingOccurrences(of: "HDR10+", with: " ")
            .replacingOccurrences(of: "HDR10PLUS", with: " ")
        let hasHDR10 = containsRegex(#"\bHDR10\b|\bHDR\b"#, in: strippedHDR10Plus)
        let hasHLG = containsRegex(#"\bHLG\b"#, in: upper)
        let hasDolbyVision = containsRegex(#"\bDOLBY\s*VISION\b|\bDOLBYVISION\b|\bDOVI\b|\bDV\b|\bDVHE\b|\bDVH1\b"#, in: upper)

        let isExplicitProfile5 = containsRegex(#"\b(?:DV|DOVI|DOLBY\s*VISION)?[\s.\-_]*(?:PROFILE[\s.\-_]*5|P5)\b|\bDV5\b"#, in: upper)
        let isExplicitProfile7 = containsRegex(#"\b(?:DV|DOVI|DOLBY\s*VISION)?[\s.\-_]*(?:PROFILE[\s.\-_]*7|P7)\b|\bDV7\b"#, in: upper)
        let isExplicitProfile8 = containsRegex(#"\b(?:DV|DOVI|DOLBY\s*VISION)?[\s.\-_]*(?:PROFILE[\s.\-_]*8(?:\.[0-9]+)?|P8)\b|\bDV8\b"#, in: upper)

        let dynamicRangeTier: StreamDynamicRangeTier
        let incompatibleDVOnly: Bool

        if isExplicitProfile5 && !hasHDR10Plus && !hasHDR10 {
            dynamicRangeTier = .incompatibleDolbyVisionOnly
            incompatibleDVOnly = true
        } else if hasHDR10Plus {
            // Hybrid DV + HDR10+ or native HDR10+ plays in HDR10+ on HDR10+ displays
            dynamicRangeTier = .hdr10Plus
            incompatibleDVOnly = false
        } else if hasHDR10 {
            // Hybrid DV + HDR10 or HDR10 base plays in HDR10
            dynamicRangeTier = .hdr10
            incompatibleDVOnly = false
        } else if hasDolbyVision {
            if isExplicitProfile5 {
                dynamicRangeTier = .incompatibleDolbyVisionOnly
                incompatibleDVOnly = true
            } else if isExplicitProfile7 || isExplicitProfile8 {
                // BluRay DV Profile 7 / 8 falls back cleanly to HDR10 base layer
                dynamicRangeTier = .hdr10
                incompatibleDVOnly = false
            } else {
                // Bare DV / Profile 5 without HDR10 or HDR10+ fallback -> exclude/penalize
                dynamicRangeTier = .incompatibleDolbyVisionOnly
                incompatibleDVOnly = true
            }
        } else if hasHLG {
            dynamicRangeTier = .hlg
            incompatibleDVOnly = false
        } else {
            dynamicRangeTier = .sdr
            incompatibleDVOnly = false
        }

        // 4. Cache & Availability classification (NEVER confused by non-cached debrid download markers)
        let hasPositiveCacheMarker = upper.contains("⚡")
            || containsRegex(#"\bCACHED\b|\bINSTANT\b|\[RD\+\]|\[AD\+\]|\[PM\+\]|\[TB\+\]|\[DL\+\]|\[OC\+\]|\[ED\+\]|\[DEBRID\+\]"#, in: upper)
        let hasNegativeCacheMarker = upper.contains("⏳")
            || upper.contains("🐢")
            || containsRegex(#"\bUNCACHED\b|\bNOT\s*CACHED\b|\bNON[\s-]*CACHED\b|\bP2P\b|\bTORRENT\b|\bDOWNLOADING\b|\[RD\s+DOWNLOAD\]|\[(?:RD|AD|PM|TB|DL)\]"#, in: upper)
            || (!isPlayable && stream.infoHash != nil)

        let cacheAvailability: StreamCacheAvailability
        if hasPositiveCacheMarker && !upper.contains("UNCACHED") && !upper.contains("P2P") {
            cacheAvailability = .cached
        } else if hasNegativeCacheMarker {
            cacheAvailability = .uncachedOrP2P
        } else if isPlayable {
            cacheAvailability = .neutral
        } else {
            cacheAvailability = .uncachedOrP2P
        }

        // 5. File size & bitrate (for tie-breaking in favor of higher bitrate/larger Remux; ZERO cap/penalty)
        let parsedSizeBytes = parseSizeBytes(from: combinedOriginal)
        let hintSizeBytes = Int64(max(0, stream.behaviorHints?.videoSize ?? 0))
        let estimatedSizeBytes = max(hintSizeBytes, parsedSizeBytes)
        let estimatedBitrateKbps = parseBitrateKbps(from: upper)

        return StreamEvaluation(
            isPlayable: isPlayable,
            cacheAvailability: cacheAvailability,
            resolution: resolution,
            dynamicRangeTier: dynamicRangeTier,
            sourceQuality: sourceQuality,
            estimatedBitrateKbps: estimatedBitrateKbps,
            estimatedSizeBytes: estimatedSizeBytes,
            isIncompatibleDolbyVisionOnly: incompatibleDVOnly,
            originalIndex: originalIndex
        )
    }

    // MARK: - Selection & Ranking

    /// Returns ranked playable streams matching the 4K HDR10+ / HLG display ladder.
    /// When `includeIncompatibleDVFallback` is `false` (default for Auto-Play), DV-only streams
    /// (Profile 5 / bare DV without HDR10 fallback) are excluded so they cannot produce tinted playback.
    static func rankedCandidates(
        from streams: [StremioStream],
        includeIncompatibleDVFallback: Bool = false
    ) -> [StremioStream] {
        var evaluated: [(stream: StremioStream, eval: StreamEvaluation)] = []
        evaluated.reserveCapacity(streams.count)

        for (index, stream) in streams.enumerated() {
            let eval = evaluate(stream, originalIndex: index)
            guard eval.isPlayable else { continue }
            if !includeIncompatibleDVFallback && eval.isIncompatibleDolbyVisionOnly {
                continue
            }
            evaluated.append((stream, eval))
        }

        return evaluated
            .sorted { lhs, rhs in
                compareEvaluations(lhs.eval, rhs.eval)
            }
            .map(\.stream)
    }

    /// Selects the single highest-ranked compatible stream for auto-play.
    static func selectBestStream(from streams: [StremioStream]) -> StremioStream? {
        rankedCandidates(from: streams, includeIncompatibleDVFallback: false).first
    }

    /// Returns the next ranked fallback candidate after failed stream IDs/URLs are excluded.
    static func nextFallbackCandidate(
        from rankedCandidates: [StremioStream],
        excludingIds: Set<String>,
        currentStream: StremioStream?
    ) -> StremioStream? {
        let currentURL = currentStream?.url?.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentID = currentStream?.id
        return rankedCandidates.first { candidate in
            let url = candidate.url?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let currentID, candidate.id == currentID { return false }
            if let currentURL, !currentURL.isEmpty, url == currentURL { return false }
            if excludingIds.contains(candidate.id) { return false }
            if let url, !url.isEmpty, excludingIds.contains(url) { return false }
            return url != nil && !(url?.isEmpty ?? true)
        }
    }

    private static func compareEvaluations(_ a: StreamEvaluation, _ b: StreamEvaluation) -> Bool {
        // 1. Compatible streams always precede DV-only incompatible streams
        if a.isIncompatibleDolbyVisionOnly != b.isIncompatibleDolbyVisionOnly {
            return !a.isIncompatibleDolbyVisionOnly
        }

        // 2. Strongly prefer cached/instant streams over uncached/P2P
        if a.cacheAvailability != b.cacheAvailability {
            return a.cacheAvailability < b.cacheAvailability
        }

        // 3. Resolution + Display HDR Ladder (4K HDR10+ > HDR10 > HLG > SDR > 1080p > remaining)
        if a.displayTierRank != b.displayTierRank {
            return a.displayTierRank < b.displayTierRank
        }

        // 4. Source Quality within tier (Remux > BluRay > WEB-DL > WEBRip > Other)
        if a.sourceQuality != b.sourceQuality {
            return a.sourceQuality < b.sourceQuality
        }

        // 5. Tie-breaker: prefer higher bitrate, then larger file size (NO cap on Remux!)
        if a.estimatedBitrateKbps != b.estimatedBitrateKbps {
            return a.estimatedBitrateKbps > b.estimatedBitrateKbps
        }
        if a.estimatedSizeBytes != b.estimatedSizeBytes {
            return a.estimatedSizeBytes > b.estimatedSizeBytes
        }

        // 6. Preserve AIOStreams' returned order
        return a.originalIndex < b.originalIndex
    }

    // MARK: - Regex & Metric Parsing Helpers

    private static func containsRegex(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func parseSizeBytes(from text: String) -> Int64 {
        guard let regex = fileSizeBytesRegex else { return 0 }
        let range = NSRange(text.startIndex..., in: text)
        var maxBytes: Int64 = 0
        for match in regex.matches(in: text, range: range) {
            guard let numRange = Range(match.range(at: 1), in: text),
                  let unitRange = Range(match.range(at: 2), in: text),
                  let value = Double(text[numRange]),
                  value.isFinite, value > 0 else { continue }
            let unit = text[unitRange].uppercased()
            let multiplier: Double
            if unit.hasPrefix("T") {
                multiplier = 1_099_511_627_776.0
            } else if unit.hasPrefix("G") {
                multiplier = 1_073_741_824.0
            } else {
                multiplier = 1_048_576.0
            }
            let bytes = Int64((value * multiplier).rounded())
            if bytes > maxBytes { maxBytes = bytes }
        }
        return maxBytes
    }

    private static func parseBitrateKbps(from upper: String) -> Int {
        var bestKbps = 0
        let range = NSRange(upper.startIndex..., in: upper)
        if let regex = bitrateMbpsRegex {
            for match in regex.matches(in: upper, range: range) {
                guard let numRange = Range(match.range(at: 1), in: upper),
                      let mbps = Double(upper[numRange]),
                      mbps.isFinite, mbps > 0 else { continue }
                bestKbps = max(bestKbps, Int((mbps * 1000.0).rounded()))
            }
        }
        if let regex = bitrateKbpsRegex {
            for match in regex.matches(in: upper, range: range) {
                guard let numRange = Range(match.range(at: 1), in: upper),
                      let kbps = Double(upper[numRange]),
                      kbps.isFinite, kbps > 0 else { continue }
                bestKbps = max(bestKbps, Int(kbps.rounded()))
            }
        }
        return bestKbps
    }
}
