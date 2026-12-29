import Foundation
import MiradorCore
import Observation

/// A filter's page: a new one, one made from a mail, or one being changed. What it looks for,
/// what it does, how much mail it catches now, and why it could not be saved. `AppModel+Filters`
/// counts and saves it.
@Observable
final class FilterForm: Identifiable {
    let id = UUID()
    let account: Account.ID
    /// Whether the account's mail is in one folder at a time, not under labels.
    let hasFolders: Bool
    /// The filter being changed; nil for a new one.
    let original: MailFilter?
    /// Who sent the mail it is made from, and its subject in words; nil and empty otherwise.
    let sender: String?
    let subject: SubjectWords
    /// That mail's row, or its conversation's, for the engine to look at it.
    let row: String?

    var match: FilterMatch {
        didSet {
            guard match != oldValue else { return }
            refusal = nil
            badPattern = nil
        }
    }
    var skipsInbox = false { didSet { refusal = nil } }
    var marksRead = false { didSet { refusal = nil } }
    var stars = false { didSet { refusal = nil } }
    var binsMail = false { didSet { refusal = nil } }
    /// The labels it puts on, or the one folder it moves to.
    var places: [String] = [] { didSet { refusal = nil } }
    /// Do it to the mail already there too.
    var appliesToExisting = false

    /// The mail it catches now, the newest of it; nil when that is not known.
    var found: FilterMatches?
    var isCounting = false
    /// Whether it matches the mail it is made from; nil while that is not known.
    var fits: Bool?
    /// What the engine offers for mail like that one, beside its sender and its subject's
    /// words (`offer`).
    private(set) var offers: [SuggestedCondition] = []
    /// A pattern the engine cannot read, and what is wrong with it.
    var badPattern: (pattern: String, why: String)?
    var refusal: Refusal?
    var isSaving = false

    /// Why a filter is not saved, in the Mac's words.
    enum Refusal: Equatable {
        case needsMatch, cannotUse, badPattern, needsAction, tooMany, notSaved

        init(_ problem: FilterProblem) {
            self = switch problem {
            case .notASearch, .matchesEverything: .needsMatch
            case .onlyGmailKnows, .tooLong: .cannotUse
            case .badPattern: .badPattern
            case .noAction: .needsAction
            case .tooMany: .tooMany
            }
        }

        var text: String {
            switch self {
            case .needsMatch: String(localized: "Add something mail must have to match.")
            case .cannotUse: String(localized: "A filter can’t use this search. Take out what only Gmail’s search knows, or make it shorter.")
            case .badPattern: String(localized: "Correct the pattern first.")
            case .needsAction: String(localized: "Choose something for the filter to do.")
            case .tooMany: String(localized: "An account keeps at most 200 filters.")
            case .notSaved: String(localized: "The filter could not be saved. Try again.")
            }
        }
    }

    /// The most the engine counts, and the most of it the page of caught mail lists.
    nonisolated static let mostCounted = 500
    nonisolated static let mostListed: UInt32 = 50

    /// What the filter looked for when the page opened.
    private let opened: FilterMatch.Kept?
    /// The filter it was when the page opened (`isChanged`).
    @ObservationIgnored private var first: MailFilter?

    /// A new filter, with an empty From line.
    init(account: Account) {
        self.account = account.id
        hasFolders = !account.kind.hasLabels
        original = nil
        opened = nil
        sender = nil
        subject = SubjectWords("")
        row = nil
        match = FilterMatch(lines: [.init(kind: .from)])
        first = filter(known: [])
    }

    /// A new filter for mail like one: its sender, and its subject's words to pick. `row` is
    /// its row, or its conversation's.
    init(account: Account, sender: String, subject: String, row: String) {
        self.account = account.id
        hasFolders = !account.kind.hasLabels
        original = nil
        opened = nil
        self.sender = sender
        self.subject = SubjectWords(subject)
        self.row = row
        var lines = [FilterMatch.Line(kind: .from, values: [sender])]
        if !self.subject.isEmpty { lines.append(.init(kind: .subject)) }
        match = FilterMatch(lines: lines)
        first = filter(known: [])
    }

    /// A filter to change.
    init(account: Account, changing filter: MailFilter) {
        self.account = account.id
        hasFolders = !account.kind.hasLabels
        original = filter
        sender = nil
        subject = SubjectWords("")
        row = nil
        let match = FilterMatch(filter)
        self.match = match
        opened = match.kept
        skipsInbox = filter.archive
        marksRead = filter.markRead
        stars = filter.star
        binsMail = filter.trash
        places = filter.labelIds + [filter.moveTo].compactMap(\.self)
        // Moved to a label (a filter of another app's): labelled, and out of the inbox.
        if !hasFolders, filter.moveTo != nil { skipsInbox = true }
        first = self.filter(known: [])
    }

    var isNew: Bool { original == nil }
    var isFromMail: Bool { sender != nil }

    /// Whether something was written or picked since it opened: a pull or a tap beside its
    /// sheet leaves it open then, and only its own buttons close it.
    var isChanged: Bool { filter(known: []) != first }

    /// What it looks for, as the engine keeps it. One left as it was keeps its own words.
    var kept: FilterMatch.Kept {
        let kept = match.kept
        if let original, kept == opened { return FilterMatch.Kept(query: original.query, rule: original.rule) }
        return kept
    }

    /// How much mail it catches now, 500 at most; nil when that is not known.
    var count: Int? { found.map { Int($0.count) } }

    /// The filter as it is saved: without the labels or folder that are gone (`known`: the
    /// account's, empty when they could not be read).
    func filter(known: Set<String>) -> MailFilter {
        let places = binsMail ? [] : places.filter { known.isEmpty || known.contains($0) }
        let kept = kept
        return MailFilter(
            id: original?.id ?? "", query: kept.query, rule: kept.rule, archive: skipsInbox && !binsMail && !(hasFolders && !places.isEmpty), markRead: marksRead, star: stars,
            labelIds: hasFolders ? [] : places, moveTo: hasFolders ? places.first : nil, trash: binsMail, madeMs: original?.madeMs ?? 0
        )
    }

    /// Whether the count offers to do it to the mail already there: not when it looks for
    /// nothing, or none of it matches.
    var offersExisting: Bool { !kept.isEmpty && !(found?.count == 0 && found?.all == true) }

    // MARK: Lines

    /// The lines that can be added, to match or as exceptions: each kind but one with an empty
    /// line waiting there, and once for what is asked once.
    func addable(isException: Bool = false) -> [FilterMatch.Kind] {
        FilterMatch.Kind.allCases.filter { kind in
            !match.lines.contains { $0.kind == kind && (!kind.repeats || ($0.isException == isException && $0.isEmpty)) }
        }
    }

    /// Adds a line, and gives it back for the cursor to go in.
    @discardableResult
    func add(_ kind: FilterMatch.Kind, isException: Bool = false) -> FilterMatch.Line.ID {
        let line = FilterMatch.Line(kind: kind, isException: isException)
        match.lines.append(line)
        return line.id
    }

    /// Compares a line's values another way. The only value goes back in the field when it
    /// becomes a pattern, or was one: it is to be written on.
    func compare(_ id: FilterMatch.Line.ID, _ how: RuleHow) {
        guard let index = match.lines.firstIndex(where: { $0.id == id }), match.lines[index].how != how else { return }
        var line = match.lines[index]
        let isRewritten = (how.plain == .pattern) != (line.how.plain == .pattern)
        line.how = how
        if isRewritten, line.values.count == 1, line.typed.trimmingCharacters(in: .whitespaces).isEmpty {
            line.typed = line.values.removeFirst()
        }
        match.lines[index] = line
    }

    func remove(_ line: FilterMatch.Line.ID) {
        match.lines.removeAll { $0.id == line }
    }

    // MARK: From a mail

    /// Whether the mail's chips are this line's: the first of its kind that takes words as they
    /// are.
    func isSuggested(_ line: FilterMatch.Line) -> Bool {
        isFromMail && match.wanted.first { $0.kind == line.kind && $0.how == .has }?.id == line.id
    }

    /// Keeps what the engine offers for the mail that its sender and its subject's words do not
    /// say already.
    func offer(_ suggested: [SuggestedCondition]) {
        offers = suggested.filter { [.tag, .subjectLike, .sentTo].contains($0.offer) }
    }

    /// Whether a line asks for what is offered.
    func takes(_ offered: SuggestedCondition) -> Bool { line(of: offered) != nil }

    private func line(of offered: SuggestedCondition) -> FilterMatch.Line? {
        match.wanted.first { line in
            line.kind.field == offered.condition.field && line.how == offered.condition.how && offered.condition.values.allSatisfy(line.all.contains)
        }
    }

    /// A tap on what is offered: a line for it, in the place of an empty one of its kind; or it
    /// goes again.
    func toggle(_ offered: SuggestedCondition) {
        let kind = FilterMatch.Kind(offered.condition.field)
        guard let there = line(of: offered) else {
            var line = match.wanted.first { $0.kind == kind && $0.isEmpty } ?? FilterMatch.Line(kind: kind)
            line.how = offered.condition.how
            line.values = offered.condition.values
            if let index = match.lines.firstIndex(where: { $0.id == line.id }) { match.lines[index] = line } else { match.lines.append(line) }
            return
        }
        guard let index = match.lines.firstIndex(where: { $0.id == there.id }) else { return }
        match.lines[index].keep()
        match.lines[index].values.removeAll(where: offered.condition.values.contains)
        guard match.lines[index].values.isEmpty else { return }
        // The only line for the subject stays, for its words to tap.
        if kind == .subject, match.wanted.count(where: { $0.kind == kind }) == 1 { match.lines[index].how = .has } else { remove(there.id) }
    }

    /// The domain of who sent it.
    var domain: String? { sender?.split(separator: "@").last.map(String.init).flatMap { $0 == sender ? nil : $0 } }

    /// The domain as a value: with its @, as the engine looks for it anywhere in an address
    /// ("mail.com" is in "gmail.com" too).
    private var domainValue: String? { domain.map { "@\($0)" } }

    /// Whether a line has the whole domain.
    func hasDomain(_ line: FilterMatch.Line) -> Bool {
        domainValue.map { domain in line.values.contains { $0.caseInsensitiveCompare(domain) == .orderedSame } } ?? false
    }

    /// Everyone of the sender's domain in the address's place, and back.
    func toggleDomain(in id: FilterMatch.Line.ID) {
        guard let sender, let domain = domainValue, let index = match.lines.firstIndex(where: { $0.id == id }) else { return }
        let (old, new) = hasDomain(match.lines[index]) ? (domain, sender) : (sender, domain)
        var values = match.lines[index].values
        if let at = values.firstIndex(where: { $0.caseInsensitiveCompare(old) == .orderedSame }) { values[at] = new } else { values.append(new) }
        match.lines[index].values = values
    }

    func tapWord(_ word: Int, in id: FilterMatch.Line.ID) {
        guard let index = match.lines.firstIndex(where: { $0.id == id }) else { return }
        match.lines[index].keep()
        match.lines[index].values = subject.tapping(word, values: match.lines[index].values)
    }
}
