import Foundation

/// What the command bar understands: a path, a few shell-style commands, or a description in plain words.
public enum CommandInput: Equatable, Sendable {
    case empty
    /// An existing or typed path, absolute.
    case path(String)
    case makeFolder(String)
    case makeFile(String)
    case describe(String)

    public static func parse(_ text: String, directory: String, home: String = NSHomeDirectory(),
                             exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> CommandInput {
        let input = text.trimmingCharacters(in: .whitespaces)
        if input.isEmpty { return .empty }
        let split = input.split(separator: " ", maxSplits: 1).map(String.init)
        let argument = split.count > 1 ? unquoted(split[1]) : ""
        switch split[0] {
        case "mkdir" where !argument.isEmpty: return .makeFolder(resolve(argument, in: directory, home: home))
        case "touch" where !argument.isEmpty: return .makeFile(resolve(argument, in: directory, home: home))
        case "cd" where argument.isEmpty: return .path(home)
        case "cd", "open", "ls":
            // "open the invoice from last week" is a description, "open notes.md" a path.
            if argument.isEmpty { break }
            let target = resolve(argument, in: directory, home: home)
            if exists(target) || looksLikePath(argument) { return .path(target) }
            return .describe(argument)
        default: break
        }
        if looksLikePath(input) { return .path(resolve(unquoted(input), in: directory, home: home)) }
        let relative = resolve(input, in: directory, home: home)
        return exists(relative) ? .path(relative) : .describe(input)
    }

    static func looksLikePath(_ text: String) -> Bool {
        text.hasPrefix("/") || text == "~" || text.hasPrefix("~/") || text == "." || text == ".." || text.hasPrefix("./") || text.hasPrefix("../")
    }

    /// Names keep their spaces (`mkdir Client Work` makes one folder), quotes around the whole name are optional.
    private static func unquoted(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespaces)
        for quote in ["\"", "'"] where t.count > 1 && t.hasPrefix(quote) && t.hasSuffix(quote) { return String(t.dropFirst().dropLast()) }
        return t
    }

    public static func resolve(_ path: String, in directory: String, home: String = NSHomeDirectory()) -> String {
        let full: String
        if path == "~" { full = home }
        else if path.hasPrefix("~/") { full = home + path.dropFirst() }
        else if path.hasPrefix("/") { full = path }
        else { full = (directory as NSString).appendingPathComponent(path) }
        // Lexical only: standardizingPath would also rewrite /private/tmp.
        var parts: [Substring] = []
        for part in full.split(separator: "/") where part != "." { if part == ".." { _ = parts.popLast() } else { parts.append(part) } }
        return "/" + parts.joined(separator: "/")
    }
}
