import Foundation
import SwiftUI

/// An account's labels as a tree, as the Mac's sidebar has it: a label's name is its path
/// ("Finance/Investing") on every kind of account, and a label is inside the nearest label
/// its name starts with, then "/".
nonisolated enum LabelTree {
    /// A label in the tree.
    struct Node: Identifiable, Hashable, Sendable {
        let label: MailLabel
        /// How far in it is: 0 at the top.
        let depth: Int
        /// Its own part of the name ("Investing"), the whole name at the top.
        let own: String
        /// The label it is inside, by name.
        let parent: String?
        /// Labels are inside it.
        let hasInside: Bool
        /// The place of the label at the top it is in, which picks its tint (a label shares
        /// its parent's).
        let tintIndex: Int
        /// The colour of the label at the top it is in (`#rrggbb`), which it shares when it
        /// has none of its own; nil for none.
        var topColor: String?
        /// It is inside the inbox, which lists it: `depth` counts the inbox, and `parent` is
        /// it at the top there.
        var inInbox = false

        var id: String { label.id }

        /// The tint of its tag: its own colour, else the top label's, else by the top
        /// label's place.
        @MainActor var tint: Color {
            Color(engineHex: label.color) ?? Color(engineHex: topColor) ?? MailLabel.tint(at: tintIndex)
        }
    }

    /// The tree, a parent just before the labels inside it. Without `leaving` and the
    /// labels inside it (the label being edited, which cannot go inside itself). `inbox` is
    /// how the account's names spell the inbox (`AppModel.inboxFolders`): "INBOX/Work" is
    /// Work inside it.
    static func nodes(_ labels: [MailLabel], leaving: String? = nil, inbox: String? = nil) -> [Node] {
        let kept = labels.filter { label in leaving.map { !isInside(label.name, of: $0, orIs: true) } ?? true }
        let names = Set(kept.map(\.name))
        let colors = Dictionary(kept.map { ($0.name, $0.color) }, uniquingKeysWith: { first, _ in first })
        // "/" before any other letter: "Finance/Taxes" right after "Finance", before "Finance Old".
        let sorted = kept.sorted { sortKey($0.name) < sortKey($1.name) }
        var tops: [String: Int] = [:]
        var topCount = 0
        return sorted.map { label in
            let parent = parent(of: label.name, among: names)
            var depth = 0
            var top = label.name
            var path = label.name
            while let cut = path.lastIndex(of: "/") {
                path = String(path[..<cut])
                if names.contains(path) {
                    depth += 1
                    top = path
                }
            }
            if depth == 0 {
                tops[label.name] = topCount
                topCount += 1
            }
            let inInbox = isInInbox(label.name, inbox)
            let within = parent ?? (inInbox ? inbox : nil)
            let own = within.map { String(label.name.dropFirst($0.count + 1)) } ?? label.name
            let hasInside = names.contains { $0.hasPrefix(label.name + "/") }
            return Node(
                label: label, depth: inInbox ? depth + 1 : depth, own: own, parent: within, hasInside: hasInside,
                tintIndex: tops[top] ?? 0, topColor: colors[top] ?? nil, inInbox: inInbox
            )
        }
    }

    /// The label `name` is inside: the nearest of `names` its name starts with, then "/".
    static func parent(of name: String, among names: Set<String>) -> String? {
        var path = name
        while let cut = path.lastIndex(of: "/") {
            path = String(path[..<cut])
            if names.contains(path) { return path }
        }
        return nil
    }

    /// `name` is inside `parent` (or, with `orIs`, is it).
    static func isInside(_ name: String, of parent: String, orIs: Bool = false) -> Bool {
        (orIs && name == parent) || name.hasPrefix(parent + "/")
    }

    /// `name` is inside the inbox, spelled `inbox`; nil where labels are not kept there.
    static func isInInbox(_ name: String, _ inbox: String?) -> Bool {
        guard let inbox else { return false }
        return name.count > inbox.count + 1 && isInside(name, of: inbox)
    }

    /// What a "/" in a label's own name as typed does (`slash(in:path:was:)`).
    enum Slash: Hashable, Sendable {
        /// It goes inside another: `name` inside `parent`, as typed.
        case nests(name: String, parent: String)
        /// The label edited would go inside itself ("Orders" as "Orders/Shipped"), which no
        /// server does.
        case itself
    }

    /// What the "/" in `own`, the name typed, does once saved as `path`: nil without one, and
    /// while the label edited (`was`) keeps its name.
    static func slash(in own: String, path: String, was: String?) -> Slash? {
        guard let cut = own.lastIndex(of: "/"), path != was else { return nil }
        if let was, isInside(path, of: was) { return .itself }
        return .nests(
            name: own[own.index(after: cut)...].trimmingCharacters(in: .whitespaces),
            parent: own[..<cut].trimmingCharacters(in: .whitespaces)
        )
    }

    /// `name` once `old` is renamed to `new`: itself or a label inside it moved along; nil
    /// for any other.
    static func renamed(_ name: String, from old: String, to new: String) -> String? {
        if name == old { return new }
        guard name.hasPrefix(old + "/") else { return nil }
        return new + name.dropFirst(old.count)
    }

    /// A path as the sheet's subtitle shows it: "Finance / Investing".
    static func shown(_ path: String) -> String {
        path.split(separator: "/").joined(separator: " / ")
    }

    private static func sortKey(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "/", with: "\u{0}")
    }
}
