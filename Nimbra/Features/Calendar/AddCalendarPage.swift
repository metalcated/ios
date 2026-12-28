import AuthenticationServices
import NimbraCore
import SwiftUI

/// One way to add a calendar, or to sign in to one again: its fields, how it goes and why it
/// did not. What is typed lasts as long as the page, and no longer: a password is never kept.
struct AddCalendarPage: View {
    let adding: AddingCalendar
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var user: String
    @State private var password = ""
    @State private var server: String
    @State private var link = ""
    @State private var name = ""
    @State private var color = CalendarSwatches.palette[0].color
    @State private var showsPassword = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case user, password, passwordShown, server, link, name }

    init(adding: AddingCalendar) {
        self.adding = adding
        switch adding.way {
        case .edit(_, let server, let user):
            _user = State(initialValue: user)
            _server = State(initialValue: server)
        case .google(let user):
            _user = State(initialValue: user)
            _server = State(initialValue: "")
        default:
            _user = State(initialValue: "")
            _server = State(initialValue: "")
        }
    }

    private var way: AddWay { adding.way }

    var body: some View {
        VStack(spacing: 0) {
            CalendarPageBar(title, leading: .back) { app.calendar.adding = nil }
            CalendarPageScroll(spacing: 12) {
                if let refusal = adding.refusal {
                    GroupCard { NoticeRow(icon: .alert, iconColor: .accentRose, text: Text(verbatim: refusal)) }
                }
                fields.disabled(adding.isBusy)
                if adding.isBusy {
                    GroupCard { NoticeRow(icon: .loader, iconColor: .accent, text: isOnItsPage ? Text("Waiting for your browser") : Text("Looking for the calendars"), spins: true) }
                }
                // A mail account's sign-in is known: it is looked up at once, and again only
                // once that failed.
                if !isMailAccount || adding.refusal != nil {
                    PrimaryButton(button) { add() }.disabled(!canAdd)
                }
                // Some work and school accounts can make no app password.
                if case .google = way {
                    GroupCard {
                        Button { app.startAdding(.link(ofGoogle: true)) } label: {
                            ListRow(Text("No app password? Add one calendar by its secret link"), icon: .link, divider: false)
                        }
                        .buttonStyle(.plain)
                    }
                    .disabled(adding.isBusy)
                }
            }
        }
        .task { await start() }
        .alert("Sign in at \(adding.elsewhere.map(Self.host) ?? "")?", isPresented: isElsewhere, presenting: adding.elsewhere) { url in
            Button("Sign in") {
                server = url
                add()
            }
            Button("Cancel", role: .cancel) {}
        } message: { url in
            Text("The calendars are on another server than the one you entered. Your password is sent to \(Self.host(of: url)) only if you agree.")
        }
    }

    private var title: Text {
        switch way {
        case .mailAccount(_, let email): Text(verbatim: email)
        case .provider(let provider, _, _): Text(provider.title)
        case .google: Text(CalendarProvider.google.title)
        case .account: Text("Another account")
        case .link: Text("By link")
        case .device: Text("On this device")
        case .edit: Text("Edit the account")
        }
    }

    private var isMailAccount: Bool {
        if case .mailAccount = way { true } else { false }
    }

    private var isOnItsPage: Bool {
        if case .provider = way { true } else { false }
    }

    // MARK: Fields

    @ViewBuilder
    private var fields: some View {
        switch way {
        case .mailAccount:
            EmptyView()
        case .provider(let provider, let source, let hint):
            Text("Your browser opens \(provider.name)’s own page. Choose your account there and let Nimbra use its calendars. This sign-in is for your calendars only, not your mail.")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textSecondary)
                .padding(.horizontal, 4)
            if source != nil, let hint, !adding.isBusy { GroupFootnote("Sign in again as \(hint).") }
        case .google:
            AppPasswordNote()
            GroupCard {
                address("Google address").onSubmit { focus = showsPassword ? .passwordShown : .password }
                passwordRow("App password", prompt: "16 letters from Google").submitLabel(.go).onSubmit(add)
            }
        case .account:
            VStack(alignment: .leading, spacing: 4) {
                account(password: "Required", server: "Optional")
                GroupFootnote("Many providers want an app password here, made in your account’s security settings.")
            }
        case .link(let ofGoogle):
            let label: LocalizedStringKey = ofGoogle ? "Secret address" : "Link"
            VStack(alignment: .leading, spacing: 4) {
                GroupCard {
                    FieldRow(label, divider: false) {
                        TextField(label, text: $link, prompt: Text.fieldPrompt(verbatim: "https://example.com/team.ics"))
                            .keyboardType(.URL)
                            .plainTyping()
                            .focused($focus, equals: .link)
                            .submitLabel(.next)
                            .onSubmit { focus = .name }
                    }
                    CalendarNameRow(name: $name, divider: true).focused($focus, equals: .name).onSubmit(add)
                }
                GroupFootnote(
                    ofGoogle
                        ? "Google shows it only on a computer: at calendar.google.com, open Settings, choose your calendar on the left, then copy its “Secret address in iCal format”. A calendar added this way can be read, not changed."
                        : "A link to an .ics file, or one that starts with webcal."
                )
            }
        case .device:
            GroupCard { CalendarNameRow(name: $name, divider: false).focused($focus, equals: .name).onSubmit(add) }
            CalendarSwatches(selection: $color)
            GroupFootnote("It is kept on this device, and is not on any other.")
        case .edit(_, let server, _):
            if AppModel.isGoogles(server) { AppPasswordNote() }
            VStack(alignment: .leading, spacing: 4) {
                account(password: "Unchanged", server: "Required")
                GroupFootnote("The server’s address shows all of the account’s calendars. One calendar’s address shows only that one.")
            }
        }
    }

    /// The account, its password and its server, each with what it says while it is empty.
    private func account(password: LocalizedStringKey, server: LocalizedStringKey) -> some View {
        GroupCard {
            address("Account").onSubmit { focus = showsPassword ? .passwordShown : .password }
            passwordRow("Password", prompt: password).submitLabel(.next).onSubmit { focus = .server }
            FieldRow("Server", divider: true) {
                TextField("Server", text: $server, prompt: Text.fieldPrompt(server))
                    .keyboardType(.URL)
                    .plainTyping()
                    .focused($focus, equals: .server)
                    .submitLabel(.go)
                    .onSubmit(add)
            }
        }
    }

    private func address(_ label: LocalizedStringKey) -> some View {
        FieldRow(label, divider: false) {
            TextField(label, text: $user, prompt: Text.fieldPrompt(verbatim: "you@example.com"))
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .plainTyping()
                .focused($focus, equals: .user)
                .submitLabel(.next)
        }
    }

    private func passwordRow(_ label: LocalizedStringKey, prompt: LocalizedStringKey) -> some View {
        FieldRow(label, divider: true) {
            SecretField(
                label: label, text: $password, revealed: showsPassword, isPassword: true,
                focus: $focus, hidden: .password, shown: .passwordShown, prompt: prompt
            )
        } accessory: {
            Button { showsPassword.toggle() } label: {
                Icon(.eye)
                    .foregroundStyle(showsPassword ? Color.accent : Color.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.vertical, -12)
            .padding(.trailing, -12)
            .accessibilityLabel(showsPassword ? Text("Hide password") : Text("Show password"))
        }
    }

    // MARK: Adding

    private var button: LocalizedStringKey {
        switch way {
        case .mailAccount: "Try again"
        case .provider, .google, .account: "Sign in"
        case .link, .device: "Add"
        case .edit: "Save"
        }
    }

    private var canAdd: Bool {
        let isTyped = { (text: String) in !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !adding.isBusy else { return false }
        return switch way {
        case .mailAccount, .provider: true
        case .google, .account: isTyped(user) && isTyped(password)
        case .link: isTyped(link)
        case .device: isTyped(name)
        case .edit: isTyped(server) && isTyped(user)
        }
    }

    private func start() async {
        switch way {
        case .mailAccount(let id, _): await app.addMailAccountCalendars(id)
        case .google(let user): focus = user.isEmpty ? .user : .password
        case .account: focus = .user
        case .link: focus = .link
        case .device:
            // The first colour no calendar here has.
            let taken = Set(app.calendar.calendars.map(\.color))
            color = CalendarSwatches.palette.map(\.color).first { !taken.contains($0) } ?? color
            focus = .name
        // What to change is the person's to pick.
        case .provider, .edit: break
        }
    }

    private func add() {
        guard canAdd else { return }
        let authenticate = webAuthenticationSession.authenticator
        Task {
            switch way {
            case .mailAccount(let id, _): await app.addMailAccountCalendars(id, server: server)
            case .provider(let provider, let source, let hint):
                await app.signInToCalendars(of: provider, source: source, hint: hint, authenticate: authenticate)
            case .google: await app.addGoogleCalendars(user: user, appPassword: password)
            case .account: await app.addCalendarAccount(server: server, user: user, password: password, authenticate: authenticate)
            case .link: await app.addCalendarLink(link, name: name)
            case .device: await app.addDeviceCalendar(name: name, color: color)
            case .edit(let source, _, _): await app.changeCalendarAccount(source, server: server, user: user, password: password)
            }
        }
    }

    /// The other server's own name, which is what is agreed to.
    private static func host(of url: String) -> String { URL(string: url)?.host() ?? url }

    private var isElsewhere: Binding<Bool> {
        Binding { adding.elsewhere != nil } set: { if !$0 { app.calendar.adding?.elsewhere = nil } }
    }
}

/// What Google takes in place of its password, with its page for making one and the steps to it.
private struct AppPasswordNote: View {
    var body: some View {
        GroupCard {
            NoticeRow(
                icon: .key, iconColor: .accent,
                text: Text("Google takes an app password here, not your Google password. Make one on Google’s page (it needs 2-Step Verification on), then paste it below."),
                link: (title: "Make an app password", label: "Make an app password in your Google Account", url: ImapSetup.googleAppPasswords),
                more: (title: "Step by step", label: "Step by step", url: AppPasswordProvider.google.helpURL)
            )
        }
    }
}

private extension View {
    /// An address: nothing in it is a sentence.
    func plainTyping() -> some View {
        textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}

/// A calendar's name, in a card.
struct CalendarNameRow: View {
    @Binding var name: String
    let divider: Bool

    var body: some View {
        FieldRow("Name", divider: divider) {
            TextField("Name", text: $name, prompt: Text.fieldPrompt("Family")).submitLabel(.done)
        }
    }
}

/// The colours a calendar can have; the one it has may be its server's, which none of them is.
struct CalendarSwatches: View {
    @Binding var selection: UInt32
    @ScaledMetric(relativeTo: .body) private var target: CGFloat = 44

    static let palette: [(color: UInt32, name: LocalizedStringKey)] = [
        (0x7C5CFF, "Violet"), (0x2F9BFF, "Blue"), (0x1FA88A, "Green"), (0xE0862B, "Orange"),
        (0xD9566A, "Red"), (0xB35BD6, "Purple"), (0x5A8F29, "Olive"), (0x8A7A5C, "Brown"),
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: target), spacing: 4)], alignment: .leading, spacing: 4) {
            ForEach(Self.palette, id: \.color) { swatch($0.color, name: $0.name) }
        }
    }

    private func swatch(_ color: UInt32, name: LocalizedStringKey) -> some View {
        let isPicked = color == selection
        return Button { selection = color } label: {
            Circle()
                .fill(Color(hex: color))
                .overlay { if isPicked { Icon(.check, size: 16).foregroundStyle(.white) } }
                .padding(target * 0.14)
                .overlay { if isPicked { Circle().strokeBorder(Color.accent, lineWidth: 2) } }
                .frame(width: target, height: target)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
