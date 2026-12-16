import Foundation

/// Named passenger-service branding and route-source classification.
///
/// Service identity is catalog data, while the classifiers below only use
/// fields recorded on the itinerary. In particular, no decision is inferred
/// from the lines underneath solved route geometry.
public enum TrainServiceBranding {
    public struct LogoVersion: Codable, Sendable, Equatable {
        public let path: String
        public let validFrom: String?
        public let validUntil: String?

        public init(path: String, validFrom: String? = nil, validUntil: String? = nil) {
            self.path = path
            self.validFrom = validFrom
            self.validUntil = validUntil
        }
    }

    public struct Service: Codable, Sendable {
        public let id: String
        public let region: String
        public let names: [String]
        public let logoPath: String?
        public let logos: [LogoVersion]?

        public init(
            id: String, region: String, names: [String], logoPath: String? = nil,
            logos: [LogoVersion]? = nil
        ) {
            self.id = id
            self.region = region
            self.names = names
            self.logoPath = logoPath
            self.logos = logos
        }

        /// Returns the dated service mark when one covers the trip date, or
        /// the service's default mark when no dated version applies.
        public func logoPath(on date: String?) -> String? {
            guard let date, date.count >= 10,
                  let normalizedDate = Self.normalizedDate(String(date.prefix(10)), endOfPeriod: false)
            else { return logoPath }

            var selected: (path: String, validFrom: String?)?
            for version in logos ?? [] {
                let validFrom: String?
                if let raw = version.validFrom {
                    guard let normalized = Self.normalizedDate(raw, endOfPeriod: false) else { continue }
                    validFrom = normalized
                } else {
                    validFrom = nil
                }

                let validUntil: String?
                if let raw = version.validUntil {
                    guard let normalized = Self.normalizedDate(raw, endOfPeriod: true) else { continue }
                    validUntil = normalized
                } else {
                    validUntil = nil
                }

                guard validFrom.map({ normalizedDate >= $0 }) ?? true,
                      validUntil.map({ normalizedDate <= $0 }) ?? true
                else { continue }

                if selected == nil
                    || (validFrom ?? "0000-01-01") > (selected?.validFrom ?? "0000-01-01")
                {
                    selected = (version.path, validFrom)
                }
            }
            return selected?.path ?? logoPath
        }

        private static func normalizedDate(_ value: String, endOfPeriod: Bool) -> String? {
            let parts = value.split(separator: "-", omittingEmptySubsequences: false)
            guard (1...3).contains(parts.count), parts[0].count == 4,
                  parts[0].allSatisfy(\.isNumber), let year = Int(parts[0]),
                  (1...9999).contains(year)
            else { return nil }

            var month = endOfPeriod ? 12 : 1
            if parts.count >= 2 {
                guard parts[1].count == 2, parts[1].allSatisfy(\.isNumber),
                      let parsedMonth = Int(parts[1]), (1...12).contains(parsedMonth)
                else { return nil }
                month = parsedMonth
            }

            let maximumDay = CivilDate.daysInMonth(year: year, month: month)
            var day = endOfPeriod ? maximumDay : 1
            if parts.count == 3 {
                guard parts[2].count == 2, parts[2].allSatisfy(\.isNumber),
                      let parsedDay = Int(parts[2]), (1...maximumDay).contains(parsedDay)
                else { return nil }
                day = parsedDay
            }
            return String(format: "%04d-%02d-%02d", year, month, day)
        }

    }

    /// The bundled service catalog. A missing or malformed resource is a
    /// packaging error and fails at first use rather than silently disabling
    /// service branding.
    public static let services: [Service] = {
        guard let url = Bundle.module.url(
            forResource: "train-service-branding", withExtension: "json")
        else {
            fatalError("RailCore is missing train-service-branding.json")
        }
        do {
            return try JSONDecoder().decode([Service].self, from: Data(contentsOf: url))
        } catch {
            fatalError("RailCore could not decode train-service-branding.json: \(error)")
        }
    }()

    public static let servicesByID = Dictionary(uniqueKeysWithValues: services.map { ($0.id, $0) })
    public static let namesByRegion = Dictionary(grouping: services, by: \.region)
        .mapValues { Set($0.flatMap(\.names)).sorted() }

    public static func prepareIndexes() {
        _ = catalog
        _ = servicesByID
        _ = namesByRegion
    }

    /// Index once by region and first character. Rank preserves longest-name
    /// priority and the catalog's original order for ties across both captions.
    private struct Candidate: Sendable {
        let name: String
        let service: Service
        let rank: Int
    }

    private static let catalog: [String: [Character: [Candidate]]] = {
        let names = services
            .flatMap { service in service.names.map { (service: service, name: normalizedText($0)) } }
            .filter { !$0.name.isEmpty }
            .sorted { $0.name.count > $1.name.count }
        var result: [String: [Character: [Candidate]]] = [:]
        for (rank, entry) in names.enumerated() {
            guard let first = entry.name.first else { continue }
            let region = normalizedRegion(entry.service.region)
            result[region, default: [:]][first, default: []].append(
                Candidate(name: entry.name, service: entry.service, rank: rank))
        }
        return result
    }()

    // Only immutable caption evidence belongs in this cache. The ride date,
    // route sections and the currently installed badge package are evaluated separately.
    private struct Caption: Hashable {
        let region: String?
        let type: String?
        let number: String
        let english: String?
    }

    private struct Classification {
        let service: Service?
        let limitedExpress: Bool
    }

    private final class CaptionCache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [Caption: Classification] = [:]

        func resolve(_ train: Train) -> Classification {
            let key = Caption(region: train.region, type: train.trainType,
                              number: train.number, english: train.numberEn)
            if let hit = lock.withLock({ entries[key] }) { return hit }
            // Never hold the lock during catalog loading or text matching.
            let service = matchService(train)
            let value = Classification(service: service, limitedExpress:
                service != nil || limitedExpressText(classificationText(train), country: train.region))
            lock.withLock {
                if entries.count >= 2048 { entries.removeAll(keepingCapacity: true) }
                entries[key] = value
            }
            return value
        }
    }
    private static let captions = CaptionCache()

    public static func service(for train: Train) -> Service? {
        captions.resolve(train).service
    }

    private static func matchService(_ train: Train) -> Service? {
        guard let index = catalog[normalizedRegion(train.region)] else { return nil }
        var best: Candidate?
        for raw in [train.number, train.numberEn].compactMap({ $0 }) {
            let caption = stripDirectionalBrackets(normalizedText(raw))
            var seen = Set<Character>()
            for first in caption {
                guard let entries = index[first], seen.insert(first).inserted else { continue }
                for candidate in entries {
                    if let best, best.rank <= candidate.rank { break }
                    if containsServiceName(candidate.name, in: caption) {
                        best = candidate
                        break
                    }
                }
            }
        }
        return best?.service
    }

    public static func isLimitedExpress(_ train: Train) -> Bool {
        captions.resolve(train).limitedExpress
    }

    /// Classifies a type without requiring an empty journey. Named services
    /// are resolved only by the full-Train overload from its actual captions.
    public static func isLimitedExpress(trainType: String?, country: String) -> Bool {
        limitedExpressText(normalizedText(trainType ?? ""), country: country)
    }

    private static func limitedExpressText(_ text: String, country: String?) -> Bool {
        let region = normalizedRegion(country)
        let regionAllowsTekkuai = ["tw", "hk", "mo"].contains(region)
        return text.contains("特急")
            || (regionAllowsTekkuai && text.contains("特快"))
            || text.contains("limited express")
            || text.contains("limited-express")
            || text.contains("limitedexpress")
            || text.contains("ltd express")
            || text.contains("ltd. express")
    }

    /// Whether a journey should use line identities detected along its solved
    /// route. The answer comes from recorded service/type/cross-line evidence;
    /// callers must not turn incidental geometric overlap into such evidence.
    public static func usesDetectedLines(_ train: Train) -> Bool {
        if isLimitedExpress(train) { return true }

        let type = normalizedText(train.trainType ?? "")
        let expressMarkers = [
            "急行", "快速", "新幹線", "ライナー", "寝台",
            "自強", "自强", "普悠瑪", "普悠玛", "太魯閣", "太鲁阁", "莒光",
            "高鐵", "高铁", "ktx", "srt", "itx", "새마을", "무궁화",
            "express", "rapid", "intercity", "acela", "corridor",
        ]
        if expressMarkers.contains(where: type.contains) { return true }

        let text = classificationText(train)
        let throughMarkers = [
            "直通", "直通運転", "跨線", "跨线",
            "through service", "through-service", "through running", "through-running",
        ]
        if throughMarkers.contains(where: text.contains) { return true }

        // Cross-line evidence comes only from recorded route sections: policy
        // alternatives are corridors that may never have been ridden, and
        // `train.company` is not a per-leg operator record.
        let sectionLines = recordedValues(in: train.routeSections, keyPath: \.lineNames)
        if distinctCount(sectionLines, normalizing: canonicalRecordedValue) > 1 { return true }

        let sectionOperators = recordedValues(in: train.routeSections, keyPath: \.operatorNames)
        return distinctCount(sectionOperators, normalizing: canonicalOperator) > 1
    }

    private static func normalizedRegion(_ value: String?) -> String {
        let normalized = normalizedText(value ?? "")
        return normalized.isEmpty ? "jp" : normalized
    }

    private static func normalizedText(_ value: String) -> String {
        let compatible = value.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .lowercased()
        return compatible.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func classificationText(_ train: Train) -> String {
        [train.trainType, train.number, train.numberEn]
            .compactMap { $0 }
            .map(normalizedText)
            .joined(separator: " ")
    }

    /// A Latin-leading name (e.g. "Haruka") needs a train-number context and
    /// a word boundary on both sides, so it does not match inside an unrelated
    /// station or line name ("Kinosaki-Onsen", "Fuji Kyuko Line") or a longer
    /// Latin word ("Musashi" inside "Musashino"). CJK-leading names keep the
    /// original word-boundary rule.
    private static func containsServiceName(_ name: String, in caption: String) -> Bool {
        var searchStart = caption.startIndex
        while searchStart < caption.endIndex,
              let range = caption.range(of: name, range: searchStart..<caption.endIndex) {
            let startsWithLatinWord = name.first?.isASCIIWord == true
            let beforeCharacter = range.lowerBound > caption.startIndex
                ? caption[caption.index(before: range.lowerBound)] : nil
            let beforeIsWord = beforeCharacter?.isLetterOrNumber == true

            if startsWithLatinWord {
                let beforeIsWordOrHyphen = beforeIsWord || beforeCharacter == "-"
                let nextCharacter = range.upperBound < caption.endIndex ? caption[range.upperBound] : nil
                // Immediate Latin letters continue the word — Musashi inside
                // Musashino. Without this, "no " train-number context matches
                // the "no…" tail. Digits and 号 stay context; "no." / "no "
                // count only as a separate token after the name.
                let latinRunContinues = nextCharacter?.isASCIILetter == true
                if beforeIsWordOrHyphen == false && latinRunContinues == false
                    && hasTrainNumberContext(before: range.lowerBound, after: range.upperBound, in: caption) {
                    return true
                }
            } else {
                // CJK-leading names keep the original rule: the preceding
                // character is not checked, only what follows the match —
                // except that a name found straddling an arrow (station-list
                // brackets such as `宇都宮→日光` that survived because they
                // did not end in 行/方面) is a route segment, not the service.
                let endsWithWord = name.last?.isLetter == true
                let nextCharacter = range.upperBound < caption.endIndex ? caption[range.upperBound] : nil
                let afterExtendsName = nextCharacter?.isLetter == true && nextCharacter != "号"
                let adjacentToArrow = beforeCharacter == "→" || beforeCharacter == "←"
                    || nextCharacter == "→" || nextCharacter == "←"
                // A kana-leading name found right after more kana is the tail
                // of a longer word — かもめ inside ゆりかもめ — not the service.
                // Longer catalog names (リレーかもめ) are tried first, so a
                // genuine prefix still wins through its own entry. The
                // prolonged-sound mark ("ー") is excluded from this check so
                // old-style captions like スーパーやくも / スーパーしおかぜ /
                // スーパーいしづち / スーパーいなほ still resolve to their
                // base service.
                let kanaRunContinues = name.first?.isKana == true && beforeCharacter?.isKana == true
                    && beforeCharacter != "ー"
                if adjacentToArrow == false && kanaRunContinues == false
                    && (endsWithWord == false || afterExtendsName == false) {
                    return true
                }
            }
            searchStart = caption.index(after: range.lowerBound)
        }
        return false
    }

    /// True when the text following a Latin-leading name reads as a train
    /// number rather than the continuation of an unrelated name: a digit,
    /// "号", "no."/"no ", or an opening parenthesis. Nothing following (the
    /// name ends the caption) also counts, unless the word immediately
    /// before the name is "for", "to", or "bound" — "Local for Aso" names a
    /// destination, not the train.
    private static func hasTrainNumberContext(
        before start: String.Index, after index: String.Index, in caption: String
    ) -> Bool {
        var remainder = Substring(caption[index...])
        while let first = remainder.first, first.isWhitespace {
            remainder = remainder.dropFirst()
        }
        guard let first = remainder.first else {
            return precededByBoundMarker(before: start, in: caption) == false
        }
        if first.isNumber || first == "(" || first == "（" { return true }
        return remainder.hasPrefix("号") || remainder.hasPrefix("no.") || remainder.hasPrefix("no ")
    }

    /// True when the word immediately before `start` (skipping whitespace)
    /// is "for", "to", or "bound".
    private static func precededByBoundMarker(before start: String.Index, in caption: String) -> Bool {
        var end = start
        while end > caption.startIndex, caption[caption.index(before: end)].isWhitespace {
            end = caption.index(before: end)
        }
        var begin = end
        while begin > caption.startIndex, caption[caption.index(before: begin)].isLetter {
            begin = caption.index(before: begin)
        }
        guard begin < end else { return false }
        let word = caption[begin..<end]
        return word == "for" || word == "to" || word == "bound"
    }

    /// Removes every bracketed segment whose content is a station-to-station
    /// or destination hint (`（宇都宮→日光）`, `(Tokyo-Nikko)`, `（新橋方面）`)
    /// before matching, so a service name that only appears inside such a
    /// segment — as part of a route description rather than the caption's
    /// own service name — cannot match. Brackets are ASCII by the time this
    /// runs: `normalizedText`'s NFKC pass already folds full-width
    /// `（…）` to `(…)`.
    private static func stripDirectionalBrackets(_ text: String) -> String {
        guard text.contains("(") else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "(", let close = text[index...].firstIndex(of: ")") {
                let content = text[text.index(after: index)..<close]
                if isDirectionalBracketContent(content) {
                    index = text.index(after: close)
                    continue
                }
            }
            result.append(character)
            index = text.index(after: index)
        }
        return result
    }

    private static func isDirectionalBracketContent(_ content: Substring) -> Bool {
        let markers = ["→", "->", "～", "〜"]
        if markers.contains(where: content.contains) { return true }
        return content.hasSuffix("行") || content.hasSuffix("方面")
    }

    /// Trims, NFKC-normalizes, and folds a trailing 本線 to 線 so that
    /// recorded and detected forms of the same line compare equal.
    public static func canonicalLineName(_ value: String) -> String {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCompatibilityMapping
        return normalized.hasSuffix("本線") ? String(normalized.dropLast(2)) + "線" : normalized
    }

    private static func recordedValues(
        in sections: [RouteSection]?, keyPath: KeyPath<RouteSection, [String]?>
    ) -> [String] {
        (sections ?? []).flatMap { $0[keyPath: keyPath] ?? [] }
    }

    private static func distinctCount(
        _ values: [String], normalizing: (String) -> String
    ) -> Int {
        Set(values.map(normalizing).filter { $0.isEmpty == false }).count
    }

    private static func canonicalRecordedValue(_ value: String) -> String {
        normalizedText(canonicalLineName(value))
    }

    private static func canonicalOperator(_ value: String) -> String {
        normalizedText(OperatorBranding.companyLabel(value))
    }
}

private extension Character {
    var isLetterOrNumber: Bool { isLetter || isNumber }
    /// Hiragana, katakana, or the prolonged-sound mark — the characters
    /// that continue a kana word. Excludes the katakana middle dot (・) and
    /// the katakana-hiragana double hyphen (゠), which separate words rather
    /// than continue them.
    var isKana: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        if scalar.value == 0x30FB || scalar.value == 0x30A0 { return false }
        switch scalar.value {
        case 0x3041...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return true
        default: return false
        }
    }


    var isASCIIWord: Bool {
        unicodeScalars.count == 1
            && unicodeScalars.first.map { $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil) }
                == true
    }

    /// ASCII letter. Digits and 号 are train-number context, so they do not
    /// continue a Latin service name the way kana continues a kana word.
    var isASCIILetter: Bool {
        unicodeScalars.count == 1
            && unicodeScalars.first.map { $0.isASCII && $0.properties.isAlphabetic } == true
    }
}
