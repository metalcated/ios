import MiradorCore
import SwiftUI

/// A thread row's context menu, in the Mac's sections (desktop's `menus.rs`), kept short enough
/// to show whole, Trash at its end, without scrolling. Respond (not in Drafts): Reply, Reply all
/// and Forward side by side, then Forward as attachment or, where there are files, With
/// attachments, a row that opens it and Reply with attachments. Mark: read, star and Done side
/// by side. Organize and find is a row that opens the rest: Move to, Label, Always show in (in
/// Focused or Other, the other one by name), Filter messages like this and Select, the related mail (Find), and Copy Mirador link and Open
/// in Gmail (Link); Move to inbox is over it. Remove, last: Report spam and Trash. The Inbox's
/// rows and every mailbox's list show it.
struct ThreadRowMenu: View {
    let thread: MailThread
    /// The list the row is in.
    let mailbox: Mailbox
    /// The Labels sheet, presented by the list.
    @Binding var labelling: LabelRequest?
    /// Delete forever, asked first by the list (`deletesForever`); only in Trash.
    @Binding var deleting: MailThread.ID?
    /// "Always show in…", its sheet presented by the list (`sortsSender`).
    @Binding var sorting: MailThread.ID?
    /// A new filter made from the row, presented by the list.
    @Binding var filtering: FilterForm?
    /// Starts selecting in the list with this row picked; nil where the list cannot select.
    var select: (() -> Void)?
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        let id = thread.id
        // Their own labels: a section's name is not shown over buttons side by side.
        if mailbox != .drafts {
            ControlGroup { respond } label: { Text("Respond") }
            if app.hasFilesToAnswer(thread) {
                Menu("With attachments") {
                    Button("Reply with attachments") { answer(.replyWithAttachments) }
                    Button("Forward as attachment") { answer(.forwardAsAttachment) }
                }
            } else {
                Button("Forward as attachment") { answer(.forwardAsAttachment) }
            }
        }
        ControlGroup { mark } label: { Text("Mark") }
        Section {
            if !mailbox.isInboxLike, mailbox.restoringAction != nil {
                Button("Move to inbox") { Task { await app.moveToInbox(id) } }
            }
            Menu("Organize and find") {
                Section("Organize") { organize }
                // Without glyphs, as the rest of the row's menu.
                RelatedMailItems(id: id, heading: "Find", showsIcons: false)
                Section("Link") {
                    Button("Copy Mirador link") { Task { await app.copyMessageLink(to: id) } }
                    if let gmail = app.gmailURL(for: id) {
                        Button("Open in Gmail") { openURL(gmail) }
                    }
                }
            }
        }
        Section("Remove") {
            if mailbox != .spam, mailbox != .trash {
                Button("Report spam", role: .destructive) { Task { await app.reportSpam(id) } }
            }
            if mailbox == .trash {
                Button("Delete forever", role: .destructive) { deleting = id }
            } else {
                Button("Move to trash", role: .destructive) { Task { await app.trash(id) } }
            }
        }
    }

    /// Reply all where it reaches anyone Reply does not, or that is not known yet.
    @ViewBuilder
    private var respond: some View {
        Button { answer(.reply) } label: {
            Label { Text("Reply") } icon: { Image(MiradorIcon.reply.rawValue) }
        }
        if app.replyAllReachesOthers(thread.id) != false {
            Button { answer(.replyAll) } label: {
                Label { Text("Reply all") } icon: { Image(MiradorIcon.replyAll.rawValue) }
            }
        }
        Button { answer(.forward) } label: {
            Label { Text("Forward") } icon: { Image(MiradorIcon.forward.rawValue) }
        }
    }

    @ViewBuilder
    private var organize: some View {
        let id = thread.id
        Button("Move to…") { labelling = LabelRequest(thread: id, mode: .move) }
        // Where a label is a folder (IMAP, Microsoft), labelling moves the thread: Move to does it.
        if app.account(id.account)?.kind.hasLabels != false {
            Button("Label…") { labelling = LabelRequest(thread: id, mode: .label) }
        }
        if let half = SplitCategory(mailbox), app.movesSender(id, from: half), let other = half.otherHalf {
            Button(other == .other ? "Always show in Other" : "Always show in Focused") { Task { await app.alwaysShow(id, in: other) } }
        } else if app.sortsSender(id) {
            Button("Always show in…") { sorting = id }
        }
        if app.canFilterLike(id, in: mailbox) {
            Button("Filter messages like this") { Task { filtering = await app.filterForm(likeRow: id) } }
        }
        if let select {
            Button("Select", action: select)
        }
    }

    private func answer(_ answer: Answer) {
        Task { await app.startAnswer(answer, to: thread.id) }
    }

    /// Buttons with their glyphs, to save room: under "Mark", a word on one line says each.
    @ViewBuilder
    private var mark: some View {
        let id = thread.id
        Button {
            Task { thread.isUnread ? await app.markRead(id) : await app.markUnread(id) }
        } label: {
            Label { Text(thread.isUnread ? "Read" : "Unread") } icon: { Image((thread.isUnread ? MiradorIcon.mailOpen : .mailDot).rawValue) }
        }
        Button {
            Task { await app.toggleStar(id) }
        } label: {
            Label { Text(thread.isStarred ? "Unstar" : "Star") } icon: { Image((thread.isStarred ? MiradorIcon.starMinus : .star).rawValue) }
        }
        if mailbox.isInboxLike {
            Button {
                Task { await app.markDone(id) }
            } label: {
                Label { Text("Done") } icon: { Image(MiradorIcon.done.rawValue) }
            }
        }
    }
}

/// Find related, as on the Mac: mail from the thread's other person, all mail with them,
/// and mail with its subject, each opening Search (`AppModel.findRelated`). An item the
/// thread has nothing for (no one else on it, no subject) is left out.
struct RelatedMailItems: View {
    let id: MailThread.ID
    /// Only these (the thread's More menu offers the subject alone; a person's menu the
    /// person's two).
    var only: Set<RelatedMail> = Set(RelatedMail.allCases)
    /// The person searched for, when not the thread's (`AppModel.relatedPerson`).
    var person: String?
    /// The name they are under, in a menu of named sections; else a line is over them.
    var heading: LocalizedStringKey?
    /// The kit's glyph beside each, as the menu's other items have them or not.
    var showsIcons = true
    @Environment(AppModel.self) private var app

    var body: some View {
        if let thread = app.thread(id) {
            let person = person ?? app.relatedPerson(of: thread)
            let items = RelatedMail.allCases.filter { only.contains($0) && $0.query(person: person, subject: thread.subject) != nil }
            if !items.isEmpty {
                if let heading {
                    Section(heading) { buttons(items, person: person) }
                } else {
                    Divider()
                    buttons(items, person: person)
                }
            }
        }
    }

    private func buttons(_ items: [RelatedMail], person: String?) -> some View {
        ForEach(items, id: \.self) { related in
            Button {
                app.findRelated(related, of: id, person: person)
            } label: {
                if showsIcons {
                    Label { title(related, person: person ?? "") } icon: { Image(icon(related).rawValue) }
                } else {
                    title(related, person: person ?? "")
                }
            }
        }
    }

    private func title(_ related: RelatedMail, person: String) -> Text {
        // A menu breaks a long address by hyphenating it ("northwind.stu-dio"): it may
        // break after its "@" and dots instead.
        let shown = RelatedMail.shown(person)
            .replacingOccurrences(of: "@", with: "@\u{200B}")
            .replacingOccurrences(of: ".", with: ".\u{200B}")
        return switch related {
        case .from: Text("Mail from \(shown)")
        case .with: Text("All mail with \(shown)")
        case .subject: Text("Mail with this subject")
        }
    }

    /// The Mac's glyphs for them.
    private func icon(_ related: RelatedMail) -> MiradorIcon {
        switch related {
        case .from: .search
        case .with: .users
        case .subject: .file
        }
    }
}
