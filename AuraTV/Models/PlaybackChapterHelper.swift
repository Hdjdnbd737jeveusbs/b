import Foundation

// MARK: - Container Chapter Model & Skip Window Resolution (Pure, Sendable, Testable)

struct AuraMediaChapter: Equatable, Hashable, Sendable {
    let id: Int
    let title: String
    let startSeconds: Double
    let endSeconds: Double
}

struct AuraSkipWindow: Equatable, Sendable {
    let startSeconds: Double
    let endSeconds: Double
    let targetSeconds: Double
    let isChapterBacked: Bool

    func contains(_ time: Double) -> Bool {
        guard time.isFinite, endSeconds > startSeconds else { return false }
        return time >= startSeconds && time < (endSeconds - 0.5)
    }
}

enum PlaybackChapterHelper {
    static let fallbackIntroStartSeconds: Double = 5.0
    static let fallbackIntroEndSeconds: Double = 180.0
    static let fallbackIntroJumpSeconds: Double = 85.0
    static let fallbackIntroMinimumTargetSeconds: Double = 95.0
    static let fallbackCreditsLeadSeconds: Double = 75.0
    static let minimumMediaDurationForFallback: Double = 180.0

    /// Sorts chapters chronologically and infers any missing/zero end timestamps
    /// from the following chapter's start time or `totalDuration`.
    static func normalize(_ chapters: [AuraMediaChapter], totalDuration: Double) -> [AuraMediaChapter] {
        let validDuration = (totalDuration.isFinite && totalDuration > 0) ? totalDuration : 0
        let sorted = chapters
            .filter { $0.startSeconds.isFinite && $0.startSeconds >= 0 }
            .sorted { lhs, rhs in
                if lhs.startSeconds != rhs.startSeconds {
                    return lhs.startSeconds < rhs.startSeconds
                }
                return lhs.id < rhs.id
            }

        var normalized: [AuraMediaChapter] = []
        normalized.reserveCapacity(sorted.count)

        for index in sorted.indices {
            let current = sorted[index]
            let nextStart: Double? = (index + 1 < sorted.count) ? sorted[index + 1].startSeconds : nil
            let rawEnd: Double
            if current.endSeconds.isFinite && current.endSeconds > current.startSeconds {
                rawEnd = current.endSeconds
            } else if let nextStart, nextStart > current.startSeconds {
                rawEnd = nextStart
            } else if validDuration > current.startSeconds {
                rawEnd = validDuration
            } else {
                rawEnd = current.startSeconds
            }

            let clampedEnd = validDuration > 0 ? min(rawEnd, validDuration) : rawEnd
            normalized.append(
                AuraMediaChapter(
                    id: current.id,
                    title: current.title,
                    startSeconds: current.startSeconds,
                    endSeconds: max(current.startSeconds, clampedEnd)
                )
            )
        }

        return normalized
    }

    static func isIntroChapterTitle(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return false }

        let tokens = tokenizedWords(trimmed)
        if tokens.isEmpty { return false }

        // Exclude closing/outro/recap chapters, while keeping "Opening Credits".
        let hasOpeningWord = tokens.contains("opening") || tokens.contains("intro") || tokens.contains("introduction")
        if !hasOpeningWord && (tokens.contains("credits") || tokens.contains("outro") || tokens.contains("ending") || tokens.contains("closing")) {
            return false
        }
        if tokens.contains("recap") || tokens.contains("previously") {
            return false
        }

        let introPhrases = [
            "intro",
            "introduction",
            "opening",
            "opening credits",
            "opening theme",
            "title sequence",
            "main title",
            "main titles",
            "theme song"
        ]
        let joined = tokens.joined(separator: " ")
        if introPhrases.contains(where: { phrase in
            joined == phrase || joined.hasPrefix("\(phrase) ") || joined.hasSuffix(" \(phrase)") || joined.contains(" \(phrase) ")
        }) {
            return true
        }

        return tokens.contains { token in
            token == "op" || isPrefixedOrdinalTag(token, prefix: "op")
        }
    }

    static func isCreditsChapterTitle(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return false }

        let tokens = tokenizedWords(trimmed)
        if tokens.isEmpty { return false }

        if tokens.contains("opening") || tokens.contains("intro") || tokens.contains("introduction") {
            return false
        }

        let creditsPhrases = [
            "credits",
            "end credits",
            "closing credits",
            "closing",
            "outro",
            "ending",
            "end titles",
            "end title",
            "staff roll",
            "end roll"
        ]
        let joined = tokens.joined(separator: " ")
        if creditsPhrases.contains(where: { phrase in
            joined == phrase || joined.hasPrefix("\(phrase) ") || joined.hasSuffix(" \(phrase)") || joined.contains(" \(phrase) ")
        }) {
            return true
        }

        return tokens.contains { token in
            token == "ed" || isPrefixedOrdinalTag(token, prefix: "ed")
        }
    }

    static func resolveIntroWindow(
        chapters: [AuraMediaChapter],
        mediaType: String,
        totalDuration: Double
    ) -> AuraSkipWindow? {
        let normalized = normalize(chapters, totalDuration: totalDuration)
        let validDuration = (totalDuration.isFinite && totalDuration > 0) ? totalDuration : 0

        if let chapter = normalized.first(where: { chapter in
            isIntroChapterTitle(chapter.title)
                && chapter.startSeconds <= 600.0
                && chapter.endSeconds > chapter.startSeconds + 2.0
        }) {
            let safeTarget: Double
            if validDuration > 10.0 {
                safeTarget = min(chapter.endSeconds, max(chapter.startSeconds + 1.0, validDuration - 10.0))
            } else {
                safeTarget = chapter.endSeconds
            }
            return AuraSkipWindow(
                startSeconds: chapter.startSeconds,
                endSeconds: chapter.endSeconds,
                targetSeconds: max(chapter.startSeconds + 1.0, safeTarget),
                isChapterBacked: true
            )
        }

        guard mediaType == "series", validDuration > minimumMediaDurationForFallback else {
            return nil
        }

        let fallbackEnd = min(fallbackIntroEndSeconds, max(fallbackIntroStartSeconds, validDuration - 60.0))
        guard fallbackEnd > fallbackIntroStartSeconds + 5.0 else {
            return nil
        }

        return AuraSkipWindow(
            startSeconds: fallbackIntroStartSeconds,
            endSeconds: fallbackEnd,
            targetSeconds: fallbackEnd,
            isChapterBacked: false
        )
    }

    static func introSkipTarget(
        for window: AuraSkipWindow,
        currentTime: Double,
        totalDuration: Double
    ) -> Double {
        let validDuration = (totalDuration.isFinite && totalDuration > 0) ? totalDuration : 0
        let rawTarget: Double
        if window.isChapterBacked {
            rawTarget = max(window.targetSeconds, currentTime + 1.0)
        } else {
            let forwardTarget = max(currentTime + fallbackIntroJumpSeconds, fallbackIntroMinimumTargetSeconds)
            rawTarget = min(window.endSeconds, forwardTarget)
        }

        if validDuration > 10.0 {
            return min(rawTarget, max(currentTime, validDuration - 10.0))
        }
        return rawTarget
    }

    static func resolveCreditsWindow(
        chapters: [AuraMediaChapter],
        totalDuration: Double
    ) -> AuraSkipWindow? {
        let normalized = normalize(chapters, totalDuration: totalDuration)
        let validDuration = (totalDuration.isFinite && totalDuration > 0) ? totalDuration : 0

        let minStartThreshold: Double = validDuration > 0
            ? min(validDuration * 0.50, max(60.0, validDuration - 900.0))
            : 60.0

        if let chapter = normalized.first(where: { chapter in
            isCreditsChapterTitle(chapter.title) && chapter.startSeconds >= minStartThreshold
        }) {
            let resolvedEnd = chapter.endSeconds > chapter.startSeconds
                ? chapter.endSeconds
                : (validDuration > chapter.startSeconds ? validDuration : chapter.startSeconds)
            guard resolvedEnd > chapter.startSeconds + 1.0 || validDuration == 0 else {
                return nil
            }
            return AuraSkipWindow(
                startSeconds: chapter.startSeconds,
                endSeconds: resolvedEnd,
                targetSeconds: resolvedEnd,
                isChapterBacked: true
            )
        }

        guard validDuration > minimumMediaDurationForFallback else {
            return nil
        }

        let fallbackStart = max(0, validDuration - fallbackCreditsLeadSeconds)
        return AuraSkipWindow(
            startSeconds: fallbackStart,
            endSeconds: validDuration,
            targetSeconds: validDuration,
            isChapterBacked: false
        )
    }

    static func isCreditsActive(
        _ window: AuraSkipWindow,
        at currentTime: Double,
        totalDuration: Double
    ) -> Bool {
        guard currentTime.isFinite, currentTime >= window.startSeconds else { return false }
        let validDuration = (totalDuration.isFinite && totalDuration > 0) ? totalDuration : window.endSeconds
        guard validDuration > window.startSeconds else { return false }

        if window.isChapterBacked {
            return currentTime < (min(window.endSeconds, validDuration) - 0.5)
        } else {
            return currentTime < (validDuration - 0.5)
        }
    }

    private static func tokenizedWords(_ lowercased: String) -> [String] {
        lowercased
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    private static func isPrefixedOrdinalTag(_ token: String, prefix: String) -> Bool {
        guard token.hasPrefix(prefix), token.count > prefix.count else { return false }
        let suffix = token.dropFirst(prefix.count)
        return suffix.allSatisfy(\.isNumber)
    }
}

// MARK: - Startup Loading Gate (Eliminates Premature Overlay Teardown & Black Flicker)

struct StartupPlaybackGate: Equatable, Sendable {
    private(set) var targetResumeTime: Double = 0
    private(set) var didCompleteInitialSeek: Bool = true
    private(set) var hasConfirmedFrameOrAdvance: Bool = false
    private(set) var firstClockSampleAfterSeek: Double? = nil
    private(set) var lastClockSample: Double? = nil

    mutating func reset(resumeFromTime: Double) {
        let cleanResume = (resumeFromTime.isFinite && resumeFromTime > 0) ? resumeFromTime : 0
        targetResumeTime = cleanResume
        didCompleteInitialSeek = cleanResume <= 0
        hasConfirmedFrameOrAdvance = false
        firstClockSampleAfterSeek = nil
        lastClockSample = nil
    }

    mutating func markInitialSeekCompleted() {
        didCompleteInitialSeek = true
    }

    mutating func recordClockSample(_ time: Double, isTransportPlaying: Bool) {
        guard time.isFinite, time >= 0 else { return }

        if !didCompleteInitialSeek, targetResumeTime > 0 {
            let targetFloor = max(0, targetResumeTime - 15.0)
            if time >= targetFloor {
                didCompleteInitialSeek = true
            }
        }

        guard didCompleteInitialSeek else { return }

        // Ignore pre-seek zero/near-zero samples while recovering into a distant resume position.
        if targetResumeTime > 25.0 && time < max(0, targetResumeTime - 25.0) {
            return
        }

        if firstClockSampleAfterSeek == nil {
            firstClockSampleAfterSeek = time
        }
        lastClockSample = time

        if isTransportPlaying {
            let anchor = firstClockSampleAfterSeek ?? time
            if (time - anchor) >= 0.05 || (targetResumeTime <= 0 && time >= 0.15) {
                hasConfirmedFrameOrAdvance = true
            }
        }
    }

    func canDismissLoadingOverlay(
        hasFirstFrameReady: Bool,
        isTransportPlaying: Bool,
        timedOut: Bool = false
    ) -> Bool {
        if timedOut {
            return true
        }
        guard isTransportPlaying, didCompleteInitialSeek else {
            return false
        }
        if targetResumeTime > 0 {
            let targetFloor = max(0, targetResumeTime - 15.0)
            let sampleNearTarget = (lastClockSample ?? -1) >= targetFloor
            return hasConfirmedFrameOrAdvance || (hasFirstFrameReady && sampleNearTarget)
        }
        return hasFirstFrameReady || hasConfirmedFrameOrAdvance
    }
}

// MARK: - Double-Press Menu/Back Exit Confirmation State Machine

enum ExitMenuDecision: Equatable, Sendable {
    case armedToast
    case confirmExit
}

struct ExitConfirmationState: Equatable, Sendable {
    static let confirmationWindowSeconds: TimeInterval = 2.5

    private(set) var armedTimestamp: TimeInterval? = nil

    func isArmed(at now: TimeInterval) -> Bool {
        guard let armedTimestamp else { return false }
        let elapsed = now - armedTimestamp
        return elapsed >= 0 && elapsed <= Self.confirmationWindowSeconds
    }

    mutating func evaluateMenuPress(now: TimeInterval, canExitImmediately: Bool) -> ExitMenuDecision {
        if canExitImmediately {
            disarm()
            return .confirmExit
        }

        if isArmed(at: now) {
            disarm()
            return .confirmExit
        }

        armedTimestamp = now
        return .armedToast
    }

    mutating func disarm() {
        armedTimestamp = nil
    }
}
