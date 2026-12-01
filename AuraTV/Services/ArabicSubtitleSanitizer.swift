import Foundation

// MARK: - Arabic Subtitle Encoding, Markup & RTL Punctuation Sanitizer

/// Pure, Swift-6 Sendable utility for decoding Windows-1256 / ISO-8859-6 / UTF-8 subtitle payloads,
/// stripping inline HTML and ASS formatting markup from dialogue lines, and normalizing bidirectional
/// Arabic punctuation cleanly and idempotently.
enum ArabicSubtitleSanitizer: Sendable {

    private static let brTagRegex = try? NSRegularExpression(
        pattern: #"(?i)<\s*br\s*/?\s*>"#,
        options: []
    )
    private static let assOverrideTagRegex = try? NSRegularExpression(
        pattern: #"\{[^}]*\}"#,
        options: []
    )
    private static let htmlTagRegex = try? NSRegularExpression(
        pattern: #"</?(?:i|b|u|s|em|strong|font|c|ruby|rt|span|v|lang)\b[^>]*>|<[^>]+>"#,
        options: [.caseInsensitive]
    )

    private static let bidiScalarValues: Set<UInt32> = [
        0x200E, // LRM
        0x200F, // RLM
        0x202A, // LRE
        0x202B, // RLE
        0x202C, // PDF
        0x202D, // LRO
        0x202E, // RLO
        0x2066, // LRI
        0x2067, // RLI
        0x2068, // FSI
        0x2069, // PDI
        0x061C  // ALM
    ]

    // MARK: - Encoding Detection & UTF-8 Transcoding

    /// Decodes raw subtitle bytes (BOM UTF-8/16, UTF-8, Windows-1256, ISO-8859-6, or ISO-8859-1)
    /// into normalized UTF-8 Swift `String`, scoring Arabic letter fidelity to tell Windows-1256
    /// and ISO-8859-6 apart accurately.
    static func decodeText(from data: Data) -> String {
        guard !data.isEmpty else { return "" }

        // 1. Respect explicit Unicode Byte Order Marks first
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            let trimmed = data.dropFirst(3)
            if let str = String(data: trimmed, encoding: .utf8) {
                return stripLeadingBOM(str)
            }
        } else if data.starts(with: [0xFF, 0xFE]) {
            if let str = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) {
                return stripLeadingBOM(str)
            }
        } else if data.starts(with: [0xFE, 0xFF]) {
            if let str = String(data: data.dropFirst(2), encoding: .utf16BigEndian) {
                return stripLeadingBOM(str)
            }
        }

        // 2. Try strict UTF-8 (fails cleanly on legacy single-byte Windows-1256 / ISO-8859-6 payloads)
        if let utf8 = String(data: data, encoding: .utf8) {
            return stripLeadingBOM(utf8)
        }

        // 3. Score Arabic legacy single-byte encodings (Windows-1256 vs ISO-8859-6)
        let win1256 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)
            )
        )
        let iso8859_6 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.isoLatinArabic.rawValue)
            )
        )

        let winCandidate = String(data: data, encoding: win1256)
        let isoCandidate = String(data: data, encoding: iso8859_6)

        switch (winCandidate, isoCandidate) {
        case let (win?, iso?):
            let winScore = arabicDecodingScore(win)
            let isoScore = arabicDecodingScore(iso)
            return stripLeadingBOM(isoScore > winScore ? iso : win)
        case let (win?, nil):
            if arabicDecodingScore(win) > 0 {
                return stripLeadingBOM(win)
            }
        case let (nil, iso?):
            if arabicDecodingScore(iso) > 0 {
                return stripLeadingBOM(iso)
            }
        case (nil, nil):
            break
        }

        if let latin1 = String(data: data, encoding: .isoLatin1) {
            return stripLeadingBOM(latin1)
        }
        return stripLeadingBOM(String(decoding: data, as: UTF8.self))
    }

    private static func arabicDecodingScore(_ text: String) -> Int {
        var baseLetters = 0
        var diacritics = 0
        var unexpectedLatinExtended = 0
        var replacementCount = 0

        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x0621...0x064A).contains(v) || v == 0x0671 {
                baseLetters += 1
            } else if (0x064B...0x0652).contains(v) {
                diacritics += 1
            } else if v == 0x060C || v == 0x061B || v == 0x061F {
                baseLetters += 1
            } else if (0x00C0...0x00FF).contains(v) && v != 0x00D7 && v != 0x00F7 {
                // ISO-8859-6 bytes (0xE7..0xEA) misread under Windows-1256 turn Arabic letters into French accented characters
                unexpectedLatinExtended += 1
            } else if v == 0xFFFD {
                replacementCount += 1
            }
        }

        // Unnaturally high standalone harakat density usually means Windows-1256 Ya (0xED) was misdecoded as ISO-8859-6 Kasra
        let excessDiacriticPenalty = diacritics > max(4, baseLetters / 3) ? (diacritics * 3) : 0
        return (baseLetters * 4)
            - excessDiacriticPenalty
            - (unexpectedLatinExtended * 6)
            - (replacementCount * 20)
    }

    // MARK: - Inline Markup & HTML Stripping

    /// Removes inline HTML (`<i>`, `</i>`, `<b>`, `<font ...>`) and optionally `{...}` ASS override tags,
    /// converting `<br>` and ASS `\N`/`\n`/`\h` tokens into clean newlines/spaces.
    static func stripInlineFormattingTags(_ text: String, preserveASSOverrides: Bool = false) -> String {
        guard !text.isEmpty else { return "" }

        var str = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\h", with: " ")

        if let brTagRegex {
            let range = NSRange(str.startIndex..., in: str)
            str = brTagRegex.stringByReplacingMatches(in: str, options: [], range: range, withTemplate: "\n")
        }

        if !preserveASSOverrides, let assOverrideTagRegex {
            let range = NSRange(str.startIndex..., in: str)
            str = assOverrideTagRegex.stringByReplacingMatches(in: str, options: [], range: range, withTemplate: "")
        }

        if let htmlTagRegex {
            let range = NSRange(str.startIndex..., in: str)
            str = htmlTagRegex.stringByReplacingMatches(in: str, options: [], range: range, withTemplate: "")
        }

        str = decodeCommonHTMLEntities(str)

        let cleanedLines = str
            .components(separatedBy: "\n")
            .map { line -> String in
                var compact = line.trimmingCharacters(in: .whitespaces)
                while compact.contains("  ") {
                    compact = compact.replacingOccurrences(of: "  ", with: " ")
                }
                return compact
            }

        // Drop leading/trailing blank lines while preserving internal breaks
        var start = 0
        var end = cleanedLines.count
        while start < end && cleanedLines[start].isEmpty { start += 1 }
        while end > start && cleanedLines[end - 1].isEmpty { end -= 1 }
        guard start < end else { return "" }
        return cleanedLines[start..<end].joined(separator: "\n")
    }

    // MARK: - Bidirectional Punctuation Normalization

    /// Idempotently normalizes Arabic punctuation (`؟`, `،`), dialogue dashes, and RTL mark anchors
    /// without double-wrapping existing directional control characters.
    static func normalizeRTLPunctuation(
        _ text: String,
        fixRTL: Bool = true,
        fixPunctuation: Bool = true
    ) -> String {
        guard !text.isEmpty else { return "" }

        let lines = text.components(separatedBy: "\n")
        let normalizedLines = lines.map { rawLine -> String in
            let strippedLine = stripBidiControlCharacters(rawLine).trimmingCharacters(in: .whitespaces)
            guard !strippedLine.isEmpty else { return "" }
            guard containsArabic(strippedLine) else { return strippedLine }

            var line = strippedLine

            if fixPunctuation {
                if line.contains("?") {
                    line = line.replacingOccurrences(of: "?", with: "؟")
                }
                line = replaceWesternCommasAdjacentToArabic(in: line)

                // Fix inverted leading punctuation typed backwards (e.g. "!مرحبا" -> "مرحبا!")
                let leadingPunct: Set<Character> = ["!", "؟", ".", ":", "…"]
                if let first = line.first, leadingPunct.contains(first), line.count > 1 {
                    let tail = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                    if containsArabic(tail) {
                        line = "\(tail)\(first)"
                    }
                }
            }

            if fixRTL {
                let rlm = "\u{200F}"
                // Anchor leading dialogue dash so it remains on the RTL right margin
                if line.hasPrefix("- ") || line.hasPrefix("-\u{00A0}") {
                    let body = String(line.dropFirst(2))
                    line = "\(rlm)-\u{00A0}\(body)"
                } else if line.hasPrefix("-") && line.count > 1 {
                    let body = String(line.dropFirst(1))
                    line = "\(rlm)-\u{00A0}\(body)"
                }

                // Anchor trailing sentence punctuation on RTL line end
                let trailingPunct: Set<Character> = [".", "!", "؟", ":", "…", "»", ")", "]"]
                if let last = line.last, trailingPunct.contains(last) {
                    line = "\(line)\(rlm)"
                }
            }

            return line
        }

        return normalizedLines
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Full sanitization pipeline for SRT/VTT/embedded dialogue cues.
    static func sanitize(
        _ text: String,
        isArabicHint: Bool = false,
        fixRTL: Bool = true,
        fixPunctuation: Bool = true,
        preserveASSOverrides: Bool = false
    ) -> String {
        let stripped = stripInlineFormattingTags(text, preserveASSOverrides: preserveASSOverrides)
        guard !stripped.isEmpty else { return "" }
        guard isArabicHint || containsArabic(stripped) else { return stripped }
        return normalizeRTLPunctuation(stripped, fixRTL: fixRTL, fixPunctuation: fixPunctuation)
    }

    /// Strips accidental HTML tags inside external ASS scripts while keeping ASS headers and `{...}` overrides intact for libass.
    static func sanitizeExternalASSContent(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        let normalized = stripLeadingBOM(
            raw.replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
        )
        return normalized
            .components(separatedBy: "\n")
            .map { line -> String in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.lowercased().hasPrefix("dialogue:") else { return line }
                let fields = line.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false)
                guard fields.count == 10 else { return line }
                var dialogueText = String(fields[9])
                if let brTagRegex {
                    let range = NSRange(dialogueText.startIndex..., in: dialogueText)
                    dialogueText = brTagRegex.stringByReplacingMatches(in: dialogueText, options: [], range: range, withTemplate: "\\\\N")
                }
                if let htmlTagRegex {
                    let range = NSRange(dialogueText.startIndex..., in: dialogueText)
                    dialogueText = htmlTagRegex.stringByReplacingMatches(in: dialogueText, options: [], range: range, withTemplate: "")
                }
                dialogueText = decodeCommonHTMLEntities(dialogueText)
                var rebuilt = fields.dropLast().map { String($0) }
                rebuilt.append(dialogueText)
                return rebuilt.joined(separator: ",")
            }
            .joined(separator: "\n")
    }

    static func containsArabic(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x0600...0x06FF).contains(v)
                || (0x0750...0x077F).contains(v)
                || (0x08A0...0x08FF).contains(v)
                || (0xFB50...0xFDFF).contains(v)
                || (0xFE70...0xFEFF).contains(v) {
                return true
            }
        }
        return false
    }

    static func stripBidiControlCharacters(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        result.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars where !bidiScalarValues.contains(scalar.value) {
            result.append(scalar)
        }
        return String(result)
    }

    // MARK: - Helpers

    private static func stripLeadingBOM(_ text: String) -> String {
        text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    private static func decodeCommonHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
    }

    private static func replaceWesternCommasAdjacentToArabic(in text: String) -> String {
        guard text.contains(",") else { return text }
        let scalars = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        out.reserveCapacity(scalars.count)
        for idx in scalars.indices {
            let s = scalars[idx]
            if s == "," {
                let prevIsDigit = idx > 0 && CharacterSet.decimalDigits.contains(scalars[idx - 1])
                let nextIsDigit = idx + 1 < scalars.count && CharacterSet.decimalDigits.contains(scalars[idx + 1])
                if !(prevIsDigit && nextIsDigit), let arabicComma = UnicodeScalar(0x060C) {
                    out.append(arabicComma)
                    continue
                }
            }
            out.append(s)
        }
        return String(out)
    }
}
