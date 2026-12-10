import Foundation
import SwiftUI
import CoreText
import CryptoKit
import os

// MARK: - Subtitle Processor (Arabic RTL & Punctuation Fixes)

final class SubtitleProcessor {

    // MARK: Unicode Directional Constants
    static let RLM: Character = "\u{200F}" // Right-to-Left Mark
    static let RLE: Character = "\u{202B}" // Right-to-Left Embedding
    static let PDF: Character = "\u{202C}" // Pop Directional Formatting
    static let ALM: Character = "\u{061C}" // Arabic Letter Mark

    // MARK: - Process Cue Text

    /// Process cue text according to sync settings (Arabic RTL fixes, punctuation reordering)
    static func process(
        text: String,
        isArabic: Bool,
        fixRTL: Bool = true,
        fixReversedPunctuation: Bool = true
    ) -> String {
        guard isArabic else { return text }

        let lines = text.components(separatedBy: "\n")
        let processedLines = lines.map { line in
            processLine(
                line: line,
                fixRTL: fixRTL,
                fixReversedPunctuation: fixReversedPunctuation
            )
        }

        return processedLines.joined(separator: "\n")
    }

    // MARK: - Process Single Line

    private static func processLine(
        line: String,
        fixRTL: Bool,
        fixReversedPunctuation: Bool
    ) -> String {
        var str = ArabicSubtitleSanitizer.stripBidiControlCharacters(line)
            .trimmingCharacters(in: .whitespaces)
        guard !str.isEmpty else { return "" }
        // Preserve pure Latin/English lines in bilingual cues untouched
        guard ArabicSubtitleSanitizer.containsArabic(str) else { return str }

        // 1. Independently fix reversed punctuation & inverted brackets without leaking RTL marks
        if fixReversedPunctuation {
            str = fixPunctuationForArabic(str)
        }

        // 2. Independently anchor RTL flow & line-edge marks without altering punctuation choices
        if fixRTL {
            str = ArabicSubtitleSanitizer.normalizeRTLPunctuation(
                str,
                fixRTL: true,
                fixPunctuation: false
            )
            // Prepend RLE + ALM and terminate with PDF + RLM so CoreText/SwiftUI renders strict RTL flow
            str = "\(RLE)\(ALM)\(str)\(PDF)\(RLM)"
        }

        return str
    }

    // MARK: - Punctuation Fixes

    private static func fixPunctuationForArabic(_ line: String) -> String {
        var text = ArabicSubtitleSanitizer.normalizeRTLPunctuation(
            line,
            fixRTL: false,
            fixPunctuation: true
        )
        text = fixInvertedBracketsOnly(text)
        return text
    }

    /// Fixes genuinely inverted bracket pairs (e.g. `)007(` -> `(007)` or `]موسيقى[` -> `[موسيقى]`)
    /// without corrupting already-balanced parentheses/brackets and remains strictly idempotent.
    static func fixInvertedBracketsOnly(_ text: String) -> String {
        var chars = Array(text)
        let pairs: [(open: Character, close: Character)] = [
            ("(", ")"),
            ("[", "]"),
            ("{", "}")
        ]

        for pair in pairs {
            var openStack: [Int] = []
            var unmatchedClosers: [Int] = []

            for idx in chars.indices {
                if chars[idx] == pair.open {
                    openStack.append(idx)
                } else if chars[idx] == pair.close {
                    if !openStack.isEmpty {
                        openStack.removeLast()
                    } else {
                        unmatchedClosers.append(idx)
                    }
                }
            }

            // Pair each leading unmatched closer with a following unmatched opener (e.g. `)text(` -> `(text)`)
            var openCursor = 0
            for closeIdx in unmatchedClosers {
                while openCursor < openStack.count && openStack[openCursor] < closeIdx {
                    openCursor += 1
                }
                guard openCursor < openStack.count else { break }
                let openIdx = openStack[openCursor]
                chars[closeIdx] = pair.open
                chars[openIdx] = pair.close
                openCursor += 1
            }
        }

        return String(chars)
    }

    // MARK: - Arabic Characters Check

    static func containsArabicCharacters(_ text: String) -> Bool {
        ArabicSubtitleSanitizer.containsArabic(text)
    }

    // MARK: - Supported Arabic & System Fonts (Bundled OFL + Native tvOS Fonts)

    static var availableFonts: [String] { bundledFonts + ImportedSubtitleFonts.names }

    private static let bundledFonts: [String] = [
        "The Year of The Camel",
        "System",
        "IBM Plex Sans Arabic",
        "Tajawal",
        "GeezaPro",
        "Damascus",
        "AlBayan",
        "Baghdad",
        "DecoTypeNaskh",
        "Farah",
        "KufiStandardGK"
    ]
}

enum ImportedSubtitleFonts {
    static let maximumBytes = 6 * 1024 * 1024
    private static let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SubtitleFonts", isDirectory: true)
    private static let registeredLock: OSAllocatedUnfairLock<[String: String]> = {
        var initial = [String: String]()
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "font" {
            guard let data = try? Data(contentsOf: file), data.count <= maximumBytes,
                  let font = makeFont(data), let name = font.postScriptName as String? else { continue }
            if CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) {
                initial[name] = file.lastPathComponent
            }
        }
        return OSAllocatedUnfairLock(initialState: initial)
    }()

    static func restore() { _ = registeredLock }

    static var names: [String] {
        restore()
        return registeredLock.withLock { $0.keys.sorted() }
    }

    static func install(_ data: Data) throws -> String {
        restore()
        guard !data.isEmpty, data.count <= maximumBytes, let font = makeFont(data),
              let name = font.postScriptName as String? else {
            throw FontImportError.invalidFont
        }
        let filename = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() + ".font"
        return try registeredLock.withLock { registered in
            if registered[name] == filename { return name }
            guard registered.count < 24 else { throw FontImportError.limit }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent(filename)
            try data.write(to: file, options: .atomic)
            guard CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) else {
                try? FileManager.default.removeItem(at: file)
                throw FontImportError.conflict
            }
            registered[name] = filename
            return name
        }
    }

    private static func makeFont(_ data: Data) -> CGFont? {
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGFont(provider)
    }

    private enum FontImportError: LocalizedError {
        case invalidFont, limit, conflict
        var errorDescription: String? {
            switch self {
            case .invalidFont: return "Choose a valid TTF or OTF file up to 6 MB."
            case .limit: return "The imported font limit has been reached."
            case .conflict: return "A different font with that name is already registered."
            }
        }
    }
}
