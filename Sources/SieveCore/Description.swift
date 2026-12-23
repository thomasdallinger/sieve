import Foundation

/// What someone means by "the invoice pdf from last month": words to look for, a kind, a time and a place.
/// Read with plain rules (English and German), so results show while typing; the local model only adds other
/// words for the same things.
public struct Description: Sendable, Equatable {
    public struct Concept: Sendable, Equatable {
        public var word: String
        public var also: [String]
    }

    public var concepts: [Concept] = []
    public var kind: FileCategory?
    /// Modified at or after / before these times (seconds since 1970).
    public var after: Double?
    public var before: Double?
    /// Folder named in the text ("downloaded", "on my desktop").
    public var place: String?
    /// "latest", "newest": recency decides between otherwise equal matches.
    public var newest = false
    /// Words from the local model for the whole phrase.
    public var suggested: [String] = []

    public var isEmpty: Bool { concepts.isEmpty && kind == nil && after == nil && before == nil && place == nil }
    /// The telling words, without filler, kinds, times and places. This is what the model is asked about.
    public var phrase: String { concepts.map(\.word).joined(separator: " ") }

    private static let kinds: [String: FileCategory] = {
        let words: [FileCategory: String] = [
            .folder: "folder folders directory directories ordner verzeichnis",
            .pdf: "pdf pdfs",
            .image: "photo photos picture pictures image images foto fotos bild bilder png jpg jpeg heic",
            .video: "video videos movie movies film filme clip clips mp4 mov",
            .audio: "audio song songs music recording recordings musik lied lieder aufnahme mp3 wav",
            .archive: "zip archive archives archiv dmg",
            .code: "code script source skript quellcode",
            .app: "app apps programm program",
            .document: "document documents dokument dokumente word excel spreadsheet spreadsheets tabelle docx xlsx",
        ]
        return words.reduce(into: [:]) { out, pair in pair.value.split(separator: " ").forEach { out[String($0)] = pair.key } }
    }()

    private static let filler = Set("""
    a an the like my our your his her their this that these those which who whom whose what where when how is are was were be been \
    i we you he she it they me us him them of for from in on at to with about by as and or but not nothing into inside under some any \
    file files find show open get give go goto take look looking search locate need want have has had did do does put saved save \
    made make called named something one ones there here please can could last past recent recently latest newest new week month \
    year today yesterday days ago since edited changed modified created wrote written sent received got \
    der die das den dem des ein eine einen einem einer eines mein meine meinen meinem meiner unser unsere dein deine ist sind war \
    waren sein ich wir du er sie es ihr mir mich uns von vom für fuer aus im am an auf in mit zu zum zur bei über ueber und oder \
    nicht nichts wo was wer wann wie welche welcher welches datei dateien finde finden zeig zeige öffne oeffne such suche habe hab hat \
    hatte letzte letzten letzter letztes vorige neueste neuesten neue neuer neues woche monat jahr heute gestern tage tagen vor \
    diese dieser dieses bearbeitet geändert erstellt gespeichert
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    public init() {}

    public init(_ text: String, now: Date = Date(), home: String = NSHomeDirectory(), calendar: Calendar = .current) {
        let words = text.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }.map(String.init)
        let set = Set(words)
        func has(_ options: String...) -> Bool { options.contains { set.contains($0) } }

        // Time: "yesterday", "last week", "letzten Monat", "today".
        let startOfToday = calendar.startOfDay(for: now)
        func daysAgo(_ n: Int) -> Double { calendar.date(byAdding: .day, value: -n, to: startOfToday)!.timeIntervalSince1970 }
        if has("today", "heute") { after = daysAgo(0) }
        else if has("yesterday", "gestern") { after = daysAgo(1); before = daysAgo(0) }
        else if has("week", "woche") { after = daysAgo(has("last", "letzte", "letzten", "letzter", "vorige") ? 14 : 7) }
        else if has("month", "monat") { after = daysAgo(has("last", "letzter", "letzten", "letztes", "vorige") ? 62 : 31) }
        else if has("year", "jahr") {
            let thisYear = calendar.component(.year, from: now)
            func start(_ year: Int) -> Double { calendar.date(from: DateComponents(year: year))!.timeIntervalSince1970 }
            if has("last", "letztes", "letzten", "voriges") { after = start(thisYear - 1); before = start(thisYear) } else { after = start(thisYear) }
        }
        newest = has("latest", "newest", "recent", "recently", "neueste", "neuesten", "neuestes", "zuletzt")

        // Place: only when it reads like one ("downloads", "on my desktop"), not every mention of a document.
        var placeWords = Set<String>()
        if has("download", "downloads", "downloaded", "heruntergeladen") {
            place = home + "/Downloads"
            placeWords = ["download", "downloads", "downloaded", "heruntergeladen"]
        } else if has("desktop", "schreibtisch") {
            place = home + "/Desktop"
            placeWords = ["desktop", "schreibtisch"]
        }

        // Kind: a specific one wins over a loose one ("folder with the photos" is a folder).
        let mentioned = words.compactMap { Self.kinds[$0] }
        kind = mentioned.first { $0 == .folder } ?? mentioned.first { $0 != .document } ?? mentioned.first

        // What remains are the words to look for. Known two-word terms ("tax return") stay together.
        let telling = words.filter { !Self.filler.contains($0) && !placeWords.contains($0) && Self.kinds[$0] == nil && $0.count > 1 }
        var i = 0
        while i < telling.count, concepts.count < 5 {
            if i + 1 < telling.count {
                let pair = telling[i] + " " + telling[i + 1]
                let known = Synonyms.of(pair)
                if !known.isEmpty { concepts.append(Concept(word: pair.allSatisfy(\.isASCII) ? Synonyms.key(pair) : pair, also: known)); i += 2; continue }
            }
            // "invoices" also has to find "invoice": search the singular, which the plural contains.
            let word = Synonyms.key(telling[i]).count >= 4 && telling[i].allSatisfy(\.isASCII) ? Synonyms.key(telling[i]) : telling[i]
            if !concepts.contains(where: { $0.word == word }) { concepts.append(Concept(word: word, also: Synonyms.of(word))) }
            i += 1
        }
        // "the documents folder", "my music": nothing but a kind can also be the name itself.
        if concepts.isEmpty, after == nil, place == nil, mentioned.count > 1 || (kind == .folder && mentioned.count == 1 && words.count > 1),
           let name = words.first(where: { Self.kinds[$0] != nil && Self.kinds[$0] != .folder }) {
            concepts = [Concept(word: name, also: [])]
            kind = .folder
        }
    }

    // MARK: Ranking

    public struct Match: Sendable {
        public let entry: FileIndex.Entry
        /// Roughly 0…1.5; higher fits the description better.
        public let score: Double
        /// The other word that matched the name, when it wasn't the typed one ("rechnung" for "invoice").
        public let via: String?
    }

    private struct Term {
        let query: SearchQuery
        let text: String
        let weight: Double
        /// The concept it stands for; nil means the whole phrase.
        let concept: Int?
        /// The typed word itself (never shown as "≈ word").
        let typed: Bool
        /// From the local model, which is the least certain source.
        var guessed = false
        /// Two or three letters ("cv", "bon") only count as whole words, or they match everything. The model's
        /// guesses need five ("rien" is in "Serien").
        var wholeWord: Bool { text.count <= (guessed ? 4 : 3) }
    }

    /// Entries that fit the description, best first. A name or any folder above it can satisfy a word, so
    /// "logo in the brand folder" finds `Brand/export/logo.svg`.
    public func matches(in index: FileIndex, scopePath: String? = nil, filter: FilterOptions = FilterOptions(),
                        limit: Int = 40, now: Double = Date().timeIntervalSince1970) -> [Match] {
        guard !isEmpty else { return [] }
        var scope = scopePath
        if let place, index.id(forDirectory: place) != nil { scope = place }

        var terms: [Term] = []
        for (i, concept) in concepts.enumerated() {
            terms.append(Term(query: SearchQuery(concept.word), text: concept.word, weight: 1, concept: i, typed: true))
            for word in concept.also.prefix(9) { terms.append(Term(query: SearchQuery(word), text: word, weight: 0.85, concept: i, typed: false)) }
        }
        for (rank, word) in suggested.prefix(8).enumerated() {
            terms.append(Term(query: SearchQuery(word), text: word, weight: 0.7 - Double(rank) * 0.02, concept: concepts.count == 1 ? 0 : nil, typed: false, guessed: true))
        }

        var candidates: [String: FileIndex.Entry] = [:]
        for term in terms where !term.query.isEmpty {
            let outcome = index.search(term.query, options: .init(scopePath: scope, filter: filter, limit: 500))
            // A suggested word that matches thousands of names says little about this file.
            let keep = !term.typed && outcome.total > 2000 ? 60 : 500
            for entry in outcome.entries.prefix(keep) where !term.wholeWord || Self.containsWord(entry.name, term.query) {
                candidates[entry.path] = entry
            }
        }
        if let kind, kind != .folder {
            // The files of that kind inside the best matching folders ("photos from croatia" → Croatia/IMG_0001.heic).
            let folders = candidates.values.filter { $0.isDirectory && !$0.isPackage }
                .sorted { ($0.name.count, $0.path) < ($1.name.count, $1.path) }.prefix(6)
            for folder in folders {
                for entry in index.recentFiles(limit: 200, scopePath: folder.path) where Self.isKind(entry, kind) { candidates[entry.path] = entry }
            }
        }
        if concepts.isEmpty {
            for entry in index.recentFiles(limit: 4000, scopePath: scope) { candidates[entry.path] = entry }
        }

        var folderScores: [String: [Double]] = [:]
        func scores(_ name: String) -> (perConcept: [Double], phrase: Double, via: [Int: Term]) {
            var per = [Double](repeating: 0, count: concepts.count), phrase = 0.0
            var via: [Int: Term] = [:]
            for term in terms where term.query.matches(name) {
                let whole = Self.containsWord(name, term.query)
                if term.wholeWord && !whole { continue }
                let value = term.weight * (whole ? 1 : 0.8)
                if let c = term.concept { if value > per[c] { per[c] = value; via[c] = term } }
                else if value > phrase { phrase = value; via[-1] = term }
            }
            return (per, phrase, via)
        }
        /// Best score per concept over all folders above `path`.
        func above(_ path: String) -> [Double] {
            let parent = (path as NSString).deletingLastPathComponent
            if parent == path || parent == "/" || parent == scope || parent == NSHomeDirectory() { return [Double](repeating: 0, count: concepts.count) }
            if let hit = folderScores[parent] { return hit }
            let own = scores((parent as NSString).lastPathComponent).perConcept
            let result = zip(own, above(parent)).map { max($0, $1) }
            folderScores[parent] = result
            return result
        }

        var out: [Match] = []
        for entry in candidates.values {
            let own = scores(entry.name)
            var score = 0.0
            if !concepts.isEmpty {
                let folders = above(entry.path)
                // A folder that already carries the word is the better answer than everything inside it.
                let combined = zip(own.perConcept, folders).map { max($0, $1 * (kind == nil ? 0.45 : 0.7)) }
                // One word out of three or more is a coincidence, not an answer.
                if own.phrase == 0, combined.filter({ $0 > 0 }).count * 2 < concepts.count { continue }
                score = max(combined.reduce(0, +) / Double(concepts.count), own.phrase)
                if combined.contains(0), own.phrase == 0 { score *= 0.75 }
                // Short names around the match beat long ones that merely contain it.
                let typedLength = Double(max(4, phrase.count))
                score += 0.12 * min(1, typedLength / Double(max(1, entry.name.count)))
            } else { score = 0.5 }
            if let kind { score += Self.isKind(entry, kind) ? 0.35 : (entry.isDirectory && kind != .folder ? -0.12 : -0.45) }
            if after != nil || before != nil {
                let inside = entry.modified >= (after ?? 0) && entry.modified < (before ?? .infinity)
                if concepts.isEmpty && !inside { continue }
                score += inside ? 0.25 : -0.3
            }
            let days = max(0, (now - entry.modified) / 86400)
            score += (newest || concepts.isEmpty ? 0.3 : 0.08) / (1 + days / 30)
            score -= min(0.12, Double(entry.path.utf8.lazy.filter { $0 == UInt8(ascii: "/") }.count) * 0.01)
            guard score > 0.3 else { continue }
            let strongest = own.via.values.max { $0.weight < $1.weight }
            out.append(Match(entry: entry, score: score, via: strongest.flatMap { $0.typed ? nil : $0.text }))
        }
        if concepts.isEmpty, let kind { out.removeAll { !Self.isKind($0.entry, kind) } }
        out.sort { $0.score != $1.score ? $0.score > $1.score : ($0.entry.modified, $1.entry.path) > ($1.entry.modified, $0.entry.path) }
        if out.isEmpty, after != nil || before != nil {
            // Nothing from that time: people misremember dates, so show what fits otherwise.
            var anyTime = self
            anyTime.after = nil
            anyTime.before = nil
            return anyTime.matches(in: index, scopePath: scopePath, filter: filter, limit: limit, now: now)
        }
        return Array(out.prefix(limit))
    }

    static func isKind(_ entry: FileIndex.Entry, _ kind: FileCategory) -> Bool {
        if entry.isDirectory && !entry.isPackage { return kind == .folder }
        return FileCategory.categories(forExtension: FileCategory.pathExtension(of: entry.name)).contains(kind)
    }

    /// Whether every token of `query` starts and ends at a word boundary somewhere in `name`.
    static func containsWord(_ name: String, _ query: SearchQuery) -> Bool {
        let folded = TextFold.fold(name)
        func isWord(_ byte: UInt8) -> Bool { !TextFold.isWordBoundary(byte) }
        return !query.tokens.isEmpty && query.tokens.allSatisfy { token in
            guard token.count <= folded.count else { return false }
            return (0...(folded.count - token.count)).contains { i in
                folded[i..<i + token.count].elementsEqual(token)
                    && (i == 0 || !isWord(folded[i - 1])) && (i + token.count == folded.count || !isWord(folded[i + token.count]))
            }
        }
    }
}
