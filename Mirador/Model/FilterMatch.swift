import Foundation
import MiradorCore

/// What a filter looks for, as its page shows it: lines that must all match ("and"), or with
/// `any` one of them ("or"), each with values of which one is enough; and exceptions, none of
/// which may match. A line can ask the other way around too ("doesn't contain"): then none of
/// its values may be there. It is kept as the engine's search where one says it, else as one of its
/// rules, and read back from either (`docs/architecture.md`, Filters), so a filter made
/// elsewhere opens here too.
nonisolated struct FilterMatch: Equatable, Sendable {
    /// What a line looks at.
    enum Kind: CaseIterable, Sendable {
        case from, to, cc
        /// To or Cc.
        case recipient
        case subject
        /// The message's own words, and those or the subject's.
        case body, text
        /// An attachment's name.
        case file
        case attachment
        /// Words anywhere, and whatever fits no other line, as it was typed.
        case words

        var isPeople: Bool { [.from, .to, .cc, .recipient].contains(self) }

        /// Whether a filter can have several lines of it.
        var repeats: Bool { self != .attachment }

        /// The ways it is compared, the usual one first and each before its opposite, as the
        /// engine's `ruleHows` has them.
        var hows: [RuleHow] {
            let plain: [RuleHow] = switch self {
            case .from, .to, .cc, .recipient: [.has, .is, .at, .starts, .ends, .pattern]
            case .subject, .file: [.has, .is, .starts, .ends, .pattern]
            case .body, .text: [.has, .pattern]
            case .attachment, .words: [.has]
            }
            return plain.flatMap { [$0, $0.opposite] }
        }

        /// Whether its name says how it compares ("Has an attachment", "Has no attachment").
        var saysHow: Bool { self == .attachment || self == .words }

        /// The search's word for it, where it has one of its own.
        fileprivate var key: String? {
            switch self {
            case .from: "from"
            case .to: "to"
            case .cc: "cc"
            case .subject: "subject"
            case .file: "filename"
            case .recipient, .body, .text, .attachment, .words: nil
            }
        }

        /// What the engine's rules call it.
        var field: RuleField {
            switch self {
            case .from: .from
            case .to: .to
            case .cc: .cc
            case .recipient: .recipient
            case .subject: .subject
            case .body: .body
            case .text: .text
            case .file: .file
            case .attachment: .attachment
            case .words: .words
            }
        }

        init(_ field: RuleField) {
            self = Self.allCases.first { $0.field == field } ?? .words
        }
    }

    struct Line: Identifiable, Equatable, Sendable {
        let id: UUID
        let kind: Kind
        /// Mail that matches it is left alone.
        let isException: Bool
        /// How its values are compared: one of the kind's `hows`.
        var how: RuleHow
        var values: [String]
        /// Still in the field, not a value yet: it counts all the same.
        var typed = ""

        init(id: UUID = UUID(), kind: Kind, values: [String] = [], typed: String = "", how: RuleHow = .has, isException: Bool = false) {
            self.id = id
            self.kind = kind
            self.values = values
            self.typed = typed
            self.how = how
            self.isException = isException
        }

        /// Its values and what is typed, each once.
        var all: [String] {
            let all = values + FilterMatch.values(typed, for: kind, how: how)
            // Case can make another pattern: \d and \D.
            return how.plain == .pattern ? FilterMatch.unique(all, by: \.self) : FilterMatch.unique(all)
        }

        /// Makes what is typed a value.
        mutating func keep() {
            values = all
            typed = ""
        }

        /// A comma ends a value, unless it is inside quotes or a pattern.
        var endsValue: Bool { how.plain != .pattern && typed.contains(",") && !typed.contains("\"") }

        /// Whether it asks for anything yet.
        var isEmpty: Bool { kind != .attachment && all.isEmpty }

        /// Whether a search has a word for it; else only a rule does. What mail must not have
        /// is a rule too: a search would bring it back as an exception.
        fileprivate var isSearch: Bool { how == .has && kind != .body && kind != .text }

        /// The line as search terms, one of which is enough; nil where they do not say it.
        fileprivate var terms: [String]? {
            switch kind {
            case .attachment: return ["has:attachment"]
            case .words:
                // Several things at once (`tea is:unread`) are not one of several.
                let words = all.map(FilterMatch.word)
                return words.count == 1 || words.allSatisfy { FilterMatch.groups($0).count == 1 } ? words : nil
            case .recipient: return all.map(FilterMatch.quoted).flatMap { ["to:\($0)", "cc:\($0)"] }
            default: return all.map { "\(kind.key ?? ""):" + FilterMatch.quoted($0) }
            }
        }

        /// Its terms, each of which can stand in an OR with others, or be left out; nil when
        /// one cannot.
        fileprivate var singles: [String]? {
            guard kind == .words else { return terms }
            var singles: [String] = []
            for word in all.map(FilterMatch.word) {
                let groups = FilterMatch.groups(word)
                guard groups.count == 1, groups[0].allSatisfy({ !$0.not }) else { return nil }
                singles += groups[0].map(\.raw)
            }
            return singles
        }
    }

    /// A filter's words as the engine keeps them: a search, or a rule where no search says it.
    struct Kept: Equatable, Sendable {
        var query = ""
        var rule: MailRule?

        /// Whether it looks for nothing.
        var isEmpty: Bool { query.isEmpty && rule == nil }
    }

    var lines: [Line]
    /// One of the lines is enough; else all of them must match. Exceptions aside.
    var any = false

    init(lines: [Line] = [], any: Bool = false) {
        self.lines = lines
        self.any = any
    }

    /// What mail must match, and what leaves it alone.
    var wanted: [Line] { lines.filter { !$0.isException } }
    var exceptions: [Line] { lines.filter(\.isException) }

    // MARK: Writing

    /// The longest search the engine reads, in bytes (`query::MAX_LEN`).
    private static let longest = 500

    /// What these lines are for the engine: a search where one says it and is short enough,
    /// else a rule.
    var kept: Kept {
        let wanted = wanted.filter { !$0.isEmpty }, exceptions = exceptions.filter { !$0.isEmpty }
        guard !wanted.isEmpty || !exceptions.isEmpty else { return Kept() }
        let any = any && wanted.count > 1
        if let query = Self.search(wanted, any: any, without: exceptions), query.utf8.count <= Self.longest { return Kept(query: query) }
        func conditions(_ lines: [Line]) -> [RuleCondition] {
            lines.map { RuleCondition(field: $0.kind.field, how: $0.how, values: $0.kind == .words ? $0.all.map(Self.word) : $0.all) }
        }
        return Kept(rule: MailRule(any: any, when: conditions(wanted), unless: conditions(exceptions)))
    }

    /// The engine's search for these lines; empty when there is nothing in them, or only a
    /// rule says it.
    var query: String { kept.query }

    /// The lines side by side, as all of them must match, or with `any` joined by OR; then
    /// what is left out. Nil when no search says it.
    private static func search(_ wanted: [Line], any: Bool, without exceptions: [Line]) -> String? {
        guard (wanted + exceptions).allSatisfy(\.isSearch) else { return nil }
        let groups = wanted.compactMap { any ? $0.singles : $0.terms }
        let left = exceptions.compactMap(\.singles)
        guard groups.count == wanted.count, left.count == exceptions.count else { return nil }
        let search = any ? [groups.joined().joined(separator: " OR ")] : groups.map { $0.joined(separator: " OR ") }
        return (search + left.joined().map { "-" + $0 }).joined(separator: " ")
    }

    /// What was typed as values: one, or several with a comma or OR between them; trimmed, and
    /// without quotes, which only the search needs. In Has the words, search words
    /// (`is:unread`, `-draft`) stay as typed, and one typed in quotes to be found as it is
    /// ("-20%") keeps them. A pattern is one value, as it is.
    static func values(_ typed: String, for kind: Kind, how: RuleHow = .has) -> [String] {
        if how.plain == .pattern { return [typed.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty } }
        let line = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let isQuoted = line.contains("\"")
        return " \(line) ".components(separatedBy: " OR ")
            .flatMap { isQuoted ? [$0] : $0.components(separatedBy: ",") }
            .compactMap { part in
                let part = closed(part.trimmingCharacters(in: .whitespaces))
                if kind == .words, isSearch(part) { return part }
                let plain = part.replacing("\"", with: "").trimmingCharacters(in: .whitespaces)
                guard !plain.isEmpty else { return nil }
                return kind == .words ? literal(plain) : plain
            }
    }

    /// A word to find as it is, in Has the words: in quotes when it looks like a search word.
    private static func literal(_ plain: String) -> String {
        plain.hasPrefix("-") || isSearch(plain) ? "\"\(plain)\"" : plain
    }

    /// With the quote left open closed, so what follows stays out of it.
    private static func closed(_ text: String) -> String {
        text.count { $0 == "\"" }.isMultiple(of: 2) ? text : text + "\""
    }

    /// Each value once, whatever its case, in order.
    private static func unique(_ values: [String], by key: (String) -> String = { $0.lowercased() }) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert(key($0)).inserted }
    }

    /// A value of Has the words, in the search: as typed when it is one of search's own words
    /// (or was read as such), else quoted when it needs it.
    private static func word(_ value: String) -> String {
        value.hasPrefix("\"") || isSearch(value) ? value : quoted(value)
    }

    /// A value in the search: in quotes when it has a space or would read as something else.
    private static func quoted(_ value: String) -> String {
        let value = value.replacing("\"", with: "")
        return value.contains(where: \.isWhitespace) || misreads(value) ? "\"\(value)\"" : value
    }

    /// Whether the search language reads the value as more than a word.
    private static func misreads(_ value: String) -> Bool {
        value.hasPrefix("-") || value == "OR" || value == "AND" || key(of: value) != nil
            || value.contains { "(){}".contains($0) }
    }

    /// Whether it is one of search's own words, `is:unread`, one left out, `-from:ana` or
    /// `-draft` (a minus right before it, as the engine reads it), or several with AND between
    /// them, `tea AND milk`.
    private static func isSearch(_ value: String) -> Bool {
        if value.hasPrefix("-") { return value.dropFirst().first.map { !$0.isWhitespace } ?? false }
        return key(of: value) != nil || value.contains(" AND ")
    }

    /// The search word a value starts with (`from`), when it is one.
    private static func key(of value: String) -> String? {
        guard let colon = value.firstIndex(of: ":") else { return nil }
        let key = value[..<colon].lowercased()
        return keys.contains(key) ? key : nil
    }

    /// The words the engine reads before a colon (`query::is_key`).
    private static let keys: Set<String> = [
        "from", "to", "cc", "bcc", "with", "subject", "in", "label", "is", "has", "filename", "before", "after", "since",
        "older_than", "newer_than", "older", "newer",
        "category", "larger", "smaller", "size", "deliveredto", "list", "rfc822msgid", "around",
    ]

    // MARK: Reading

    /// What a filter looks for, whichever way it is kept.
    init(_ filter: MailFilter) {
        self = filter.rule.map(Self.init(rule:)) ?? Self.init(query: filter.query)
    }

    /// The lines of a search. Each group of it ("a OR b") is a line; the only one, of several
    /// kinds ("from:a OR subject:b"), is a line for each, any of them enough. One that fits no
    /// line of its own (mixed words beside more, a date, a mailbox) is a Has the words line
    /// that writes the same. What is left out comes last, as exceptions.
    init(query: String) {
        let groups = Self.groups(query)
        let isLeftOut = { (group: [Term]) in group.count == 1 && group[0].not }
        let wanted = groups.filter { !isLeftOut($0) }
        let kinds = wanted.count == 1 ? Self.kinds(wanted[0]) ?? [] : []
        if kinds.count > 1 {
            self.init(lines: kinds, any: true)
        } else {
            self.init()
            for line in wanted.map(Self.line) where line.kind.repeats || !lines.contains(where: { $0.kind == line.kind }) { lines.append(line) }
        }
        let without = groups.filter(isLeftOut).map { Self.kind($0[0]) ?? Line(kind: .words, values: [Self.alone($0[0])]) }
        lines += Self.gathered(without).map { Line(kind: $0.kind, values: $0.values, isException: true) }
    }

    private init(rule: MailRule) {
        let any = rule.any && rule.when.count > 1
        self.init(
            lines: rule.when.flatMap { Self.lines($0, isAlone: any) }
                + rule.unless.flatMap { Self.lines($0, isAlone: true) }.map { Line(kind: $0.kind, values: $0.values, how: $0.how, isException: true) },
            any: any
        )
    }

    /// A rule's condition as a line. Its words are a search: several of them, side by side,
    /// are lines of their own, unless it must stay one (`isAlone`, or mail must not have them).
    private static func lines(_ condition: RuleCondition, isAlone: Bool) -> [Line] {
        let kind = Kind(condition.field)
        guard kind == .words else { return [Line(kind: kind, values: condition.values, how: condition.how)] }
        let searches = condition.values.map(groups)
        if !isAlone, condition.how == .has, searches.count == 1 { return searches[0].map(line) }
        let values = searches.flatMap { groups in
            groups.count == 1 ? groups[0].map(asWord) : [groups.map { $0.map(\.raw).joined(separator: " OR ") }.joined(separator: " AND ")]
        }
        return [Line(kind: .words, values: unique(values), how: condition.how)]
    }

    private static func line(_ group: [Term]) -> Line {
        if let kinds = kinds(group), kinds.count == 1, kinds[0].kind != .words { return kinds[0] }
        return Line(kind: .words, values: unique(group.map(asWord)))
    }

    /// The terms of an OR as lines, one for each kind; nil when one of them is of none.
    private static func kinds(_ group: [Term]) -> [Line]? {
        let each = group.compactMap { $0.not ? nil : kind($0) }
        guard each.count == group.count else { return nil }
        var lines = gathered(each)
        // To or Cc, of the same people.
        if let to = lines.firstIndex(where: { $0.kind == .to }), let cc = lines.first(where: { $0.kind == .cc }), lines[to].values == cc.values {
            lines[to] = Line(kind: .recipient, values: cc.values)
            lines.removeAll { $0.id == cc.id }
        }
        return lines
    }

    /// One term as a line, whether or not it is left out; nil for what only the search says
    /// (a date, `in:`).
    private static func kind(_ term: Term) -> Line? {
        guard let key = term.key else { return Line(kind: .words, values: [alone(term)]) }
        if key == "has", ["attachment", "attachments"].contains(term.value.lowercased()) { return Line(kind: .attachment) }
        guard let kind = Kind.allCases.first(where: { $0.key == key }), !term.value.contains("\""), term.value.trimmingCharacters(in: .whitespaces) == term.value
        else { return nil }
        return Line(kind: kind, values: [term.value])
    }

    /// The lines of one kind as one, where the first is.
    private static func gathered(_ lines: [Line]) -> [Line] {
        lines.reduce(into: []) { gathered, line in
            if let there = gathered.firstIndex(where: { $0.kind == line.kind }) {
                gathered[there].values = unique(gathered[there].values + line.values)
            } else {
                gathered.append(line)
            }
        }
    }

    /// A term as Has the words holds it, writing the same; and without the minus before it.
    private static func asWord(_ term: Term) -> String { term.not ? term.raw : alone(term) }
    private static func alone(_ term: Term) -> String {
        if term.key == nil { return literal(term.value.replacing("\"", with: "")) }
        return term.not ? String(term.raw.dropFirst()) : term.raw
    }

    /// One word of a search.
    private struct Term {
        var not: Bool
        var key: String?
        var value: String
        /// As typed, with its `-`.
        var raw: String
        var isQuoted: Bool
    }

    /// The search's words, those with OR between them together, as the engine reads them
    /// (`query::parse`).
    private static func groups(_ query: String) -> [[Term]] {
        var groups: [[Term]] = []
        var or = false
        var tokens = ArraySlice(tokens(query))
        while let token = tokens.popFirst() {
            guard case .term(var term) = token else {
                or = !groups.isEmpty
                continue
            }
            if !term.isQuoted, ["before", "after", "since"].contains(term.key) { takeDate(into: &term, from: &tokens) }
            guard !term.value.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if or { groups[groups.count - 1].append(term) } else { groups.append([term]) }
            or = false
        }
        return groups
    }

    /// A date of several words is one: `since:15 March 2026` takes the two words after it, up
    /// to its year.
    private static func takeDate(into term: inout Term, from tokens: inout ArraySlice<Token>) {
        func hasYear(_ text: String) -> Bool { text.split { !$0.isNumber }.contains { $0.count == 4 } }
        guard !hasYear(term.value) else { return }
        var words: [String] = []
        for token in tokens.prefix(2) {
            guard case .term(let next) = token, !next.not, next.key == nil, !next.isQuoted else { return }
            words.append(next.value)
            guard hasYear(next.value) else { continue }
            let rest = " " + words.joined(separator: " ")
            term.value += rest
            term.raw += rest
            tokens = tokens.dropFirst(words.count)
            return
        }
    }

    private enum Token {
        case or
        case term(Term)
    }

    private static func tokens(_ query: String) -> [Token] {
        var tokens: [Token] = []
        var rest = Substring(closed(query.split(whereSeparator: \.isWhitespace).joined(separator: " ")))
        /// Up to the closing quote, which goes too.
        func takeQuoted() -> String {
            let value = rest.prefix { $0 != "\"" }
            rest = rest.dropFirst(value.count).dropFirst()
            return String(value)
        }
        while !rest.isEmpty {
            if rest.first == " " {
                rest.removeFirst()
                continue
            }
            let start = rest
            let not = rest.first == "-" && rest.dropFirst().first.map { $0 != " " } == true
            if not { rest.removeFirst() }
            func raw() -> String { String(start[..<rest.startIndex]) }
            if rest.first == "\"" {
                rest.removeFirst()
                let value = takeQuoted()
                tokens.append(.term(Term(not: not, value: value, raw: raw(), isQuoted: true)))
                continue
            }
            let word = String(rest.prefix { $0 != " " })
            if let key = key(of: word) {
                rest = rest.dropFirst(key.count + 1)
                let isQuoted = rest.first == "\""
                let value: String
                if isQuoted {
                    rest.removeFirst()
                    value = takeQuoted()
                } else {
                    value = String(word.dropFirst(key.count + 1))
                    rest = rest.dropFirst(value.count)
                }
                tokens.append(.term(Term(not: not, key: key, value: value, raw: raw(), isQuoted: isQuoted)))
                continue
            }
            rest = rest.dropFirst(word.count)
            switch word {
            case "OR" where !not: tokens.append(.or)
            case "AND" where !not: break
            default: tokens.append(.term(Term(not: not, value: word, raw: raw(), isQuoted: false)))
            }
        }
        return tokens
    }
}

nonisolated extension RuleHow {
    /// The other way around: "doesn't contain" for "contains", and back.
    var opposite: RuleHow {
        switch self {
        case .has: .hasNot
        case .is: .isNot
        case .at: .atNot
        case .starts: .startsNot
        case .ends: .endsNot
        case .pattern: .patternNot
        case .hasNot: .has
        case .isNot: .is
        case .atNot: .at
        case .startsNot: .starts
        case .endsNot: .ends
        case .patternNot: .pattern
        }
    }

    /// Whether it asks for what mail must not have.
    var isNot: Bool {
        switch self {
        case .has, .is, .at, .starts, .ends, .pattern: false
        case .hasNot, .isNot, .atNot, .startsNot, .endsNot, .patternNot: true
        }
    }

    /// How it compares, whichever way around.
    var plain: RuleHow { isNot ? opposite : self }
}
