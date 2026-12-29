// Assertions and benchmarks for SieveCore.
//   swift run -c release sieve-check            correctness checks on a temporary tree
//   swift run -c release sieve-check --bench     also index and search your home folder
import Foundation
import SieveCore

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition() { return }
    failures += 1
    print("FAIL \(message) (line \(line))")
}
func time<T>(_ label: String, _ body: () throws -> T) rethrows -> T {
    let start = CFAbsoluteTimeGetCurrent()
    let result = try body()
    print(String(format: "  %-44@ %8.2f ms", label as NSString, (CFAbsoluteTimeGetCurrent() - start) * 1000))
    return result
}

// Prompt tuning: swift run sieve-check --expand "rechnung" "vertrag" …
if let i = CommandLine.arguments.firstIndex(of: "--expand") {
    let model = LocalModel()
    for query in CommandLine.arguments[(i + 1)...] {
        let start = CFAbsoluteTimeGetCurrent()
        let semaphore = DispatchSemaphore(value: 0)
        Task {
            do { print("\(query) => \(try await model.expand(query)) (\(Int((CFAbsoluteTimeGetCurrent() - start) * 1000)) ms)") }
            catch { print("\(query) => error: \(error)") }
            semaphore.signal()
        }
        semaphore.wait()
    }
    exit(0)
}

// Timing and tuning on the real home folder: swift run -c release sieve-check --describe "video from yesterday" …
if let i = CommandLine.arguments.firstIndex(of: "--describe") {
    let index = FileIndex(roots: IndexManager.defaultRoots, exclusions: .standard())
    if index.load(from: IndexManager.defaultCacheURL) == nil { index.build() }
    for text in CommandLine.arguments[(i + 1)...] {
        let matches = time("describe \"\(text)\"") { Description(text).matches(in: index, limit: 5) }
        for m in matches { print(String(format: "    %.2f  %@  %@", m.score, m.via ?? "", m.entry.path)) }
    }
    exit(0)
}

// MARK: Folding and natural order
check(TextFold.fold("Résumé.PDF") == Array("resume.pdf".utf8), "fold strips case and accents")
check(TextFold.fold("ÄÖÜ ß") == TextFold.fold("aou ß"), "fold umlauts")
let natural = ["file10.txt", "file2.txt", "File1.txt", "file02.txt", "a", "B"].sorted {
    TextFold.naturalCompare(TextFold.fold($0), TextFold.fold($1)) < 0
}
check(natural == ["a", "B", "File1.txt", "file2.txt", "file02.txt", "file10.txt"], "natural order: \(natural)")

// MARK: Query parsing and scoring
let q = SearchQuery("Report  \"Q3 final\" report")
check(q.tokens.count == 2, "dedupe tokens and keep quoted phrase: \(q.tokens.map { String(decoding: $0, as: UTF8.self) })")
check(SearchQuery("inv").matches("Rechnung_INVOICE_2024.pdf"), "contains matches mid-word, any case")
check(!SearchQuery("invoice 2023").matches("invoice_2024.pdf"), "all tokens must match")
check(SearchQuery("2024 invoice").matches("invoice_2024.pdf"), "token order does not matter")
check(SearchQuery("café").matches("CAFE menu.txt"), "accent-insensitive")
func score(_ q: String, _ name: String, depth: Int = 1) -> Int32 {
    let f = TextFold.fold(name)
    return f.withUnsafeBufferPointer { SearchQuery(q).score($0, depth: depth, isDirectory: false, ageDays: 400) }
}
check(score("budget", "budget.xlsx") > score("budget", "old budget.xlsx"), "stem-exact beats word match")
check(score("budget", "old budget.xlsx") > score("budget", "superbudgetary.xlsx"), "word boundary beats mid-word")
check(score("budget", "budget.xlsx", depth: 1) > score("budget", "budget.xlsx", depth: 8), "shallow beats deep")
let hl = SearchQuery("resume").highlightRanges(in: "My Résumé.pdf")
check(hl.count == 1 && String("My Résumé.pdf"[hl[0]]) == "Résumé", "highlight ranges are accent-insensitive")

// MARK: Sorting and filtering
func item(_ name: String, dir: Bool = false, size: Int64 = 0, modified: Double = 0) -> FileItem {
    FileItem(path: "/x/" + name, name: name, type: dir ? .directory : .file, isContainer: dir, isPackage: false,
             isHidden: name.hasPrefix("."), size: size, created: modified, modified: modified, added: 0)
}
let items = [item("b.txt", size: 5, modified: 30), item("Zeta", dir: true, modified: 10), item("a10.txt", size: 50, modified: 20),
             item("a2.txt", size: 1, modified: 40), item(".hidden")]
check(SortRule().sorted(items).map(\.name) == ["a2.txt", "b.txt", "a10.txt", "Zeta", ".hidden"], "default: most recent first, folders mixed in")
var order = SortRule(key: .name, ascending: true, foldersFirst: true)
check(order.sorted(items).map(\.name) == ["Zeta", ".hidden", "a2.txt", "a10.txt", "b.txt"], "name sort, folders first")
order.select(.modified)
check(!order.ascending, "dates default to newest first")
check(order.sorted(items).map(\.name).dropFirst() == ["a2.txt", "b.txt", "a10.txt", ".hidden"], "modified newest first")
order.select(.modified)
check(order.ascending, "picking the active key flips direction")
order = SortRule(key: .size, ascending: false, foldersFirst: false)
check(order.sorted(items).first?.name == "a10.txt", "size largest first")
var filter = FilterOptions()
check(!filter.matches(item(".hidden"), browsing: true), "hidden files hidden by default")
filter.categories = [.image]
check(filter.matches(item("Zeta", dir: true), browsing: true), "folders stay visible while browsing")
check(!filter.matches(item("Zeta", dir: true), browsing: false), "folders drop out of filtered search")
check(filter.matches(item("pic.HEIC"), browsing: true) && !filter.matches(item("notes.txt"), browsing: true), "image filter")
check(FileCategory.categories(forExtension: "ts") == [.code], "ts is TypeScript, not video")
check(FileCategory.categories(forExtension: "mp4").contains(.video), "mp4 is video")
check(item("Movie.final.MP4").displayParts == ("Movie.final", ".MP4"), "extension always split off for display")
check(item("my.folder", dir: true).displayParts == ("my.folder", ""), "folders keep their dots")

// MARK: Directory reader and index on a temporary tree
let root = NSTemporaryDirectory() + "sieve-check-\(getpid())"
let fm = FileManager.default
try? fm.removeItem(atPath: root)
let layout = [
    "Invoices/2024/Rechnung Jänner.pdf", "Invoices/2024/invoice-march.PDF", "Invoices/old/inv_2019.pdf",
    "Photos/Urlaub Kroatien/IMG_0001.HEIC", "Photos/Urlaub Kroatien/IMG_0002.HEIC", "Photos/.thumbs/x.jpg",
    "Code/app/node_modules/left-pad/index.js", "Code/app/src/invoiceService.ts", "Code/App.app/Contents/Info.plist",
    "notes/meeting notes.md", "notes/Résumé.pdf",
]
for path in layout {
    let full = root + "/" + path
    try! fm.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    fm.createFile(atPath: full, contents: Data(repeating: 1, count: path.count))
}
var listed: [String] = []
try! DirectoryReader.scan(root + "/Invoices/2024") { listed.append(String(decoding: $0.name, as: UTF8.self)) }
check(Set(listed) == ["Rechnung Jänner.pdf", "invoice-march.PDF"], "reader lists entries: \(listed)")
let fmCount = try! fm.contentsOfDirectory(atPath: NSHomeDirectory()).count
var readerCount = 0
try! DirectoryReader.scan(NSHomeDirectory()) { _ in readerCount += 1 }
check(fmCount == readerCount, "reader matches FileManager on home (\(readerCount) vs \(fmCount))")
let listing = try! DirectoryListing.load(root + "/Code")
check(listing.first { $0.name == "App.app" }?.isPackage == true, "App.app is a package")

// Packages: added up in the background, unknown until then.
let app = listing.first { $0.name == "App.app" }!
let plist = "Code/App.app/Contents/Info.plist"
try! fm.createSymbolicLink(atPath: root + "/Code/App.app/Contents/loop", withDestinationPath: root)
check(PackageSizes.measure(app.path) == Int64(plist.count), "package size adds up its files and follows no links")
check(PackageSizes.measure(root + "/nope.app") == nil, "a package that can't be read has no size")
check(app.knownSize == nil, "package size is unknown before it is measured")
var small = FilterOptions(); small.size = .under1MB
check(!small.matches(app, browsing: true), "an unknown size matches no size filter")
PackageSizes.shared.request(listing, for: SortRule(key: .size), FilterOptions())
let deadline = Date().addingTimeInterval(5)
while app.knownSize == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
check(app.size == Int64(plist.count) && small.matches(app, browsing: true), "measured size is used by items and filters")

// .DS_Store is Finder's business; other hidden files are listed.
fm.createFile(atPath: root + "/notes/.DS_Store", contents: nil)
fm.createFile(atPath: root + "/notes/.env", contents: nil)
let notes = try! DirectoryListing.load(root + "/notes").map(\.name)
check(!notes.contains(".DS_Store") && notes.contains(".env"), ".DS_Store is never listed: \(notes)")

let index = FileIndex(roots: [root], exclusions: IndexExclusions(names: ["node_modules"], paths: []))
index.build()
func names(_ query: String, scope: String? = nil, filter: FilterOptions = FilterOptions()) -> [String] {
    let outcome = index.search(SearchQuery(query), options: .init(scopePath: scope.map { root + "/" + $0 }, filter: filter))
    return outcome.entries.map(\.name)
}
check(names("inv").sorted() == ["Invoices", "inv_2019.pdf", "invoice-march.PDF", "invoiceService.ts"], "contains search: \(names("inv"))")
check(names("jänner") == ["Rechnung Jänner.pdf"] && names("JANNER") == ["Rechnung Jänner.pdf"], "accent-insensitive search")
check(names("img heic").count == 2, "multi-token search")
check(names("x.jpg").isEmpty, "hidden folders excluded by default")
var showHidden = FilterOptions(); showHidden.showHidden = true
check(names("x.jpg", filter: showHidden) == ["x.jpg"], "hidden folders included when asked")
check(names("left-pad").isEmpty && names("node_modules") == ["node_modules"], "excluded folders are listed but not descended")
check(names("info.plist").isEmpty, "packages are not descended")
check(names("inv", scope: "Invoices/2024").sorted() == ["invoice-march.PDF"], "scoped search: \(names("inv", scope: "Invoices/2024"))")
check(names("DS_Store", filter: showHidden).isEmpty && names(".env", filter: showHidden) == [".env"], ".DS_Store is not indexed")
check(names("App.app", filter: small) == ["App.app"], "size filter in search knows measured packages")
var pdfOnly = FilterOptions(); pdfOnly.categories = [.pdf]
check(names("inv", filter: pdfOnly).sorted() == ["inv_2019.pdf", "invoice-march.PDF"], "kind filter in search")
check(names("invoice").first == "invoice-march.PDF" || names("invoice").first == "Invoices", "best match first: \(names("invoice"))")
check(index.search(SearchQuery("résumé"), options: .init()).entries.first?.path == root + "/notes/Résumé.pdf", "path reconstruction")
check(index.recentFiles(limit: 0).isEmpty && index.recentFiles(limit: 3).count == 3, "recent files, including limit 0")

// A folder we can't read keeps its contents (only ENOENT means gone).
chmod(root + "/Photos/Urlaub Kroatien", 0)
index.applyChanges([(root + "/Photos/Urlaub Kroatien", false)])
check(names("img heic").count == 2, "unreadable folder keeps its entries")
chmod(root + "/Photos/Urlaub Kroatien", 0o755)

// Live updates
try! fm.moveItem(atPath: root + "/notes/meeting notes.md", toPath: root + "/notes/standup notes.md")
try! fm.createDirectory(atPath: root + "/notes/new/deeper", withIntermediateDirectories: true)
fm.createFile(atPath: root + "/notes/new/deeper/fresh-invoice.txt", contents: nil)
try! fm.removeItem(atPath: root + "/Invoices/old")
index.applyChanges([(root + "/notes", false), (root + "/Invoices", false)])
check(names("meeting").isEmpty && names("standup") == ["standup notes.md"], "rename picked up")
check(names("fresh-invoice") == ["fresh-invoice.txt"], "new nested folder walked")
check(names("inv_2019").isEmpty, "deleted folder contents gone")
let fresh = index.search(SearchQuery("fresh-invoice"), options: .init()).entries.first
check(fresh?.path == root + "/notes/new/deeper/fresh-invoice.txt", "new entry path: \(fresh?.path ?? "nil")")

// Repeated full re-walks (FSEvents MustScanSubDirs) must not grow the index.
let before = index.count
for _ in 0..<3 { index.applyChanges([(root, true)]) }
check(index.count == before, "subtree rescans keep the entry count (\(before) → \(index.count))")
check(names("standup") == ["standup notes.md"] && names("fresh-invoice") == ["fresh-invoice.txt"], "search after subtree rescans")

// Cache round trip
let cacheURL = URL(fileURLWithPath: root + ".cache")
index.lastEventID = 4242
try! index.save(to: cacheURL)
let loaded = FileIndex(roots: [root], exclusions: IndexExclusions(names: ["node_modules"], paths: []))
check(loaded.load(from: cacheURL) != nil, "cache loads")
check(loaded.lastEventID == 4242 && loaded.count == index.count, "cache keeps entries and event id")
check(loaded.id(forDirectory: root + "/notes/new/deeper") != nil, "cache rebuilds directory map")
let goodCache = try! Data(contentsOf: cacheURL)
let other = FileIndex(roots: [root], exclusions: IndexExclusions(names: [], paths: []))
check(other.load(from: cacheURL) == nil, "cache with other exclusions is rejected")
// Corrupt caches are rejected (and deleted) instead of crashing.
func rejects(_ data: Data, _ label: String) {
    try! data.write(to: cacheURL)
    let probe = FileIndex(roots: [root], exclusions: IndexExclusions(names: ["node_modules"], paths: []))
    check(probe.load(from: cacheURL) == nil && !fm.fileExists(atPath: cacheURL.path), "corrupt cache rejected: \(label)")
}
rejects(goodCache.prefix(goodCache.count / 2), "truncated")
var huge = goodCache
let fpOffset = 4 + 8 + 8
huge.replaceSubrange(fpOffset..<fpOffset + 8, with: withUnsafeBytes(of: UInt64.max) { Data($0) })
rejects(huge, "absurd length")
// Flip bytes deep inside the arrays (parent ids, offsets): validation must catch every one.
for position in stride(from: goodCache.count / 5, to: goodCache.count - 16, by: goodCache.count / 7) {
    var bad = goodCache
    bad[position] ^= 0x5A; bad[position + 1] ^= 0x7F
    try! bad.write(to: cacheURL)
    let probe = FileIndex(roots: [root], exclusions: IndexExclusions(names: ["node_modules"], paths: []))
    _ = probe.load(from: cacheURL) // must not crash; a flip in sizes/dates may legitimately pass
    _ = probe.search(SearchQuery("e"), options: .init())
}
try! goodCache.write(to: cacheURL)
index.compact()
check(names("standup") == ["standup notes.md"] && names("fresh-invoice") == ["fresh-invoice.txt"], "search after compaction")
let afterCompaction = index.search(SearchQuery("inv"), options: .init())
check(afterCompaction.entries.allSatisfy { SearchQuery("inv").matches($0.name) }, "resolved entries match the query")
try? fm.removeItem(atPath: root)
try? fm.removeItem(at: cacheURL)

// MARK: Descriptions, on names a description could be about
let library = root + "-library"
let calendar = Calendar.current
let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
func put(_ path: String, daysAgo: Double) {
    let full = library + "/" + path
    try! fm.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    fm.createFile(atPath: full, contents: Data([1]))
    try! fm.setAttributes([.modificationDate: noon.addingTimeInterval(-daysAgo * 86400)], ofItemAtPath: full)
}
put("Finance/Rechnung 0042.pdf", daysAgo: 10)
put("Finance/invoice draft.docx", daysAgo: 400)
put("Finance/Kontoauszug März.pdf", daysAgo: 40)
put("Trips/Urlaub Kroatien/IMG_0001.HEIC", daysAgo: 200)
put("Trips/Urlaub Kroatien/packing.txt", daysAgo: 200)
put("Brand/export/logo.svg", daysAgo: 90)
put("Brand/logo ideas.txt", daysAgo: 90)
put("Clips/screen.mp4", daysAgo: 1)
put("Clips/older.mp4", daysAgo: 30)
put("Misc/bonanza.txt", daysAgo: 1)
put("Misc/Lebenslauf.pdf", daysAgo: 300)
let shelf = FileIndex(roots: [library], exclusions: IndexExclusions(names: [], paths: []))
shelf.build()
func found(_ text: String, suggested: [String] = []) -> [String] {
    var description = Description(text)
    description.suggested = suggested
    return description.matches(in: shelf).map(\.entry.name)
}
let parsed = Description("the invoice pdf from last month")
check(parsed.phrase == "invoice" && parsed.kind == .pdf && parsed.after != nil, "description parts: \(parsed)")
check(Description("das heruntergeladene Video von gestern").kind == .video, "German kind")
check(Description("folder with the vacation photos").kind == .folder, "a folder of photos is a folder")
check(Description("tax returns").concepts.map(\.word) == ["tax return"], "known pairs stay together: \(Description("tax returns").concepts)")
check(found("the invoice pdf from last month").first == "Rechnung 0042.pdf", "translated, right kind and time: \(found("the invoice pdf from last month"))")
check(found("bank statement").first == "Kontoauszug März.pdf", "two-word synonym: \(found("bank statement"))")
check(found("photos from the vacation in croatia", suggested: ["kroatien"]) == ["Urlaub Kroatien", "IMG_0001.HEIC"], "the folder, then the files inside a matching folder: \(found("photos from the vacation in croatia", suggested: ["kroatien"]))")
check(found("logo in the brand export folder").contains("logo.svg"), "folder names count: \(found("logo in the brand export folder"))")
check(found("video from yesterday") == ["screen.mp4"], "kind and day alone: \(found("video from yesterday"))")
check(found("audio from yesterday").isEmpty && Set(found("pdf from today")) == ["Rechnung 0042.pdf", "Kontoauszug März.pdf", "Lebenslauf.pdf"], "a wrong date still finds the kind: \(found("pdf from today"))")
check(!found("receipt").contains("bonanza.txt"), "short synonyms only match whole words: \(found("receipt"))")
check(found("my cv").first == "Lebenslauf.pdf", "cv finds Lebenslauf: \(found("my cv"))")
check(found("zzqx").isEmpty, "nothing for nonsense")
check(found("zzqx blueprint logo").isEmpty, "one word out of three is a coincidence: \(found("zzqx blueprint logo"))")
check(found("zzqx blueprint", suggested: ["reen", "nanza"]) == ["bonanza.txt"], "short guesses only match whole words: \(found("zzqx blueprint", suggested: ["reen", "nanza"]))")
try? fm.removeItem(atPath: library)

// MARK: Command bar input
let known: Set<String> = ["/w/notes.md", "/w/src"]
func parse(_ text: String) -> CommandInput { CommandInput.parse(text, directory: "/w", home: "/h") { known.contains($0) } }
check(parse("  ") == .empty && parse("~") == .path("/h") && parse("~/a b") == .path("/h/a b"), "home paths")
check(parse("..") == .path("/") && parse("../x/./y") == .path("/x/y") && parse("src") == .path("/w/src"), "relative paths")
check(parse("cd src") == .path("/w/src") && parse("cd") == .path("/h") && parse("cd /nope") == .path("/nope"), "cd")
check(parse("open notes.md") == .path("/w/notes.md"), "open a file")
check(parse("open the invoice") == .describe("the invoice"), "open + description")
check(parse("mkdir Client Work") == .makeFolder("/w/Client Work") && parse("touch 'a b.txt'") == .makeFile("/w/a b.txt"), "mkdir and touch")
check(parse("the video from yesterday") == .describe("the video from yesterday"), "plain words")

// MARK: Recent list
var trail = RecentTrail()
for i in 1...8 { trail.opened("/r/\(i)", now: Double(i)) }
check(trail.entries.map(\.path) == (1...8).reversed().map { "/r/\($0)" }, "newest on top")
trail.touched("/r/1", now: 20)
check(trail.entries.last?.path == "/r/1", "showing an entry doesn't move it")
trail.opened("/r/9", now: 21)
check(trail.entries.count == 8 && trail.contains("/r/1") && !trail.contains("/r/2"), "the least recently used one leaves")
trail.opened("/r/1", now: 22)
check(trail.entries.first?.path == "/r/1", "opening again moves to the top")
trail.setPinned("/r/5", true)
trail.opened("/r/10", now: 23)
check(trail.entries.prefix(2).map(\.path) == ["/r/5", "/r/10"], "pinned stays above")
check(trail.neighbor(of: "/r/5", by: -1) == trail.entries.last?.path && trail.neighbor(of: nil, by: 1) == "/r/5", "cycling wraps")
trail.moved(from: "/r", to: "/s")
check(trail.contains("/s/5") && !trail.contains("/r/5"), "follows moved folders")
check(trail.remove("/s/5") == "/s/10", "removing shows the next one")
trail.setPinned("/s/9", true)
trail.tidy(startOfToday: 100) { _ in true }
check(trail.entries.map(\.path) == ["/s/9"], "only pinned entries survive the night")
trail.tidy(startOfToday: 0) { _ in false }
check(trail.entries.isEmpty, "missing files leave")

// MARK: Local model term cleanup
check(LocalModel.parseTerms(#"{"en": ["a b"], "de": ["c"}, {"es": "d", "fr": {"e"}}"#) == ["a b", "c", "d", "e"], "terms from broken JSON")
check(LocalModel.cleanTerms(["return", "steuer"], query: "tax return") == ["steuer"], "parts of the typed phrase are not suggestions")
check(LocalModel.cleanTerms(["Rechnung", "invoices", "file", "bill", "bill", "a"], query: "invoice") == ["rechnung", "bill"], "term cleanup")

print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")

// MARK: Benchmarks on the real home folder
if CommandLine.arguments.contains("--bench") {
    print("\nBenchmarks")
    let home = FileIndex(roots: IndexManager.defaultRoots, exclusions: .standard())
    time("index home + /Applications") { home.build() }
    print("  entries: \(home.count)")
    for query in ["e", "invoice", "png", "readme", "2024 pdf", "zzqx"] {
        let outcome = time("search \"\(query)\"") { home.search(SearchQuery(query), options: .init()) }
        print("    \(outcome.total) matches")
    }
    _ = time("recent files (200)") { home.recentFiles(limit: 200, scopePath: NSHomeDirectory()) }
    let url = URL(fileURLWithPath: NSTemporaryDirectory() + "sieve-bench.bin")
    time("save cache") { try! home.save(to: url) }
    let reload = FileIndex(roots: IndexManager.defaultRoots, exclusions: .standard())
    _ = time("load cache") { reload.load(from: url) }
    if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int { print("  cache size: \(size / 1_000_000) MB") }
    try? FileManager.default.removeItem(at: url)
    var list: [FileItem] = []
    for dir in ["/usr/bin", NSHomeDirectory() + "/Downloads", "/Applications", "/tmp/qplay/big"] where FileManager.default.fileExists(atPath: dir) {
        for _ in 0..<2 { time("list \(dir) (\(list.count))") { list = try! DirectoryListing.load(dir) } }
    }
    time("sort \(list.count) items by name") { _ = SortRule(key: .name, ascending: true).sorted(list) }
    time("filter \(list.count) items") { _ = list.filter { FilterOptions().matches($0, browsing: true) } }
    list = try! DirectoryListing.load("/usr/bin")
    time("sort \(list.count) items by name") { _ = SortRule(key: .name, ascending: true).sorted(list) }
    time("FileManager list /usr/bin with keys") {
        _ = try! FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: "/usr/bin"),
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey])
    }
}
exit(failures == 0 ? 0 : 1)
