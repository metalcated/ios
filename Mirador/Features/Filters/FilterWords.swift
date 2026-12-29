import Foundation
import MiradorCore

/// A filter in words, for its row: what it looks for, and what it does.
nonisolated enum FilterWords {
    /// "From ana or ben, Subject invoice, except Has an attachment".
    static func title(_ filter: MailFilter) -> String {
        let match = FilterMatch(filter)
        let wanted = match.wanted.map(words).joined(separator: match.any ? or : ", ")
        let exceptions = match.exceptions.map(words).joined(separator: or)
        if exceptions.isEmpty { return wanted }
        return wanted.isEmpty
            ? String(localized: "Everything except \(exceptions)", comment: "A filter in its list, when it only leaves mail alone: what it leaves.")
            : String(localized: "\(wanted), except \(exceptions)", comment: "A filter in its list: what it looks for, and what it leaves alone.")
    }

    private static func words(_ line: FilterMatch.Line) -> String {
        let values = line.values.joined(separator: or)
        return switch line.kind {
        case .words: line.how == .has ? values : "\(line.name) \(values)"
        case .attachment: line.name
        default: line.how == .has ? "\(line.kind.name) \(values)" : "\(line.name) \(values)"
        }
    }

    private static var or: String { " \(String(localized: "or", comment: "Between two values of a filter's field: either is enough.")) " }

    /// "Skip the inbox, label Finance"; `names` are the account's labels by id, those it does
    /// not have left out.
    static func does(_ filter: MailFilter, names: [String: String]) -> String {
        var parts: [String] = []
        if filter.trash { parts.append(String(localized: "move to Trash")) }
        if filter.archive { parts.append(String(localized: "skip the inbox")) }
        if filter.markRead { parts.append(String(localized: "mark as read")) }
        if filter.star { parts.append(String(localized: "star it")) }
        parts += filter.labelIds.compactMap { names[$0] }.map { String(localized: "label \($0)") }
        if let folder = filter.moveTo.flatMap({ names[$0] }) { parts.append(String(localized: "move to \(folder)")) }
        let line = parts.joined(separator: ", ")
        return line.prefix(1).localizedUppercase + line.dropFirst()
    }

    /// The words picked in a subject, as its sentence has them: “a” or “b”.
    static func either(_ values: [String]) -> String {
        values.map { "“\($0)”" }.joined(separator: or)
    }
}

nonisolated extension FilterMatch.Kind {
    /// The line's label.
    var name: String {
        switch self {
        case .from: String(localized: "From")
        case .to: String(localized: "To")
        case .cc: String(localized: "Cc")
        case .recipient: String(localized: "To or Cc", comment: "What a filter's line looks at: who the mail is to, or who has a copy.")
        case .subject: String(localized: "Subject")
        case .body: String(localized: "Message text", comment: "What a filter's line looks at.")
        case .text: String(localized: "Subject or text", comment: "What a filter's line looks at.")
        case .file: String(localized: "File name", comment: "What a filter's line looks at: an attachment's name.")
        case .attachment: String(localized: "Has an attachment")
        case .words: String(localized: "Has the words")
        }
    }

    /// The same, for a kind whose name says how it compares: the other way around too.
    func name(_ how: RuleHow) -> String {
        switch self {
        case .attachment where how.isNot: String(localized: "Has no attachment", comment: "What a filter's line looks at.")
        case .words where how.isNot: String(localized: "Doesn’t have the words", comment: "What a filter's line looks at: mail with none of the words after it.")
        default: name
        }
    }
}

nonisolated extension FilterMatch.Line {
    /// What it looks at and how it compares: "From contains", "Has no attachment".
    var name: String { kind.saysHow ? kind.name(how) : "\(kind.name) \(how.name)" }
}

nonisolated extension RuleHow {
    /// How a line compares its values, after its label: "From contains".
    var name: String {
        switch self {
        case .has: String(localized: "contains", comment: "How a filter compares, after From, Subject and the like.")
        case .is: String(localized: "is", comment: "How a filter compares, after From, Subject and the like.")
        case .at: String(localized: "is at", comment: "How a filter compares, after From or To: an address at a domain.")
        case .starts: String(localized: "starts with", comment: "How a filter compares, after From, Subject and the like.")
        case .ends: String(localized: "ends with", comment: "How a filter compares, after From, Subject and the like.")
        case .pattern: String(localized: "matches pattern", comment: "How a filter compares, after From, Subject and the like: a regular expression.")
        case .hasNot: String(localized: "doesn’t contain", comment: "How a filter compares, after From, Subject and the like.")
        case .isNot: String(localized: "is not", comment: "How a filter compares, after From, Subject and the like.")
        case .atNot: String(localized: "is not at", comment: "How a filter compares, after From or To: no address at a domain.")
        case .startsNot: String(localized: "doesn’t start with", comment: "How a filter compares, after From, Subject and the like.")
        case .endsNot: String(localized: "doesn’t end with", comment: "How a filter compares, after From, Subject and the like.")
        case .patternNot: String(localized: "doesn’t match pattern", comment: "How a filter compares, after From, Subject and the like: a regular expression.")
        }
    }
}
