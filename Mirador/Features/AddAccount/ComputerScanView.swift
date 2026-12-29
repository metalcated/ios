import AuthenticationServices
import MiradorCore
import SwiftUI

/// Scan code from computer: the camera looks for the code Mirador shows on a computer, the
/// number to compare there comes up, and what the computer gave is listed before it is added
/// and after, with what still needs signing in to.
struct ComputerScanView: View {
    let leading: SheetNavBar.Leading
    /// Back to where it was opened from.
    let leave: () -> Void
    /// The accounts are here.
    let done: () -> Void
    @Environment(AppModel.self) private var app
    @State private var scan = ComputerScan()
    @State private var camera = CameraAccess.now
    /// The account whose password is asked for, over the list of what came.
    @State private var signingIn: Account.ID?

    var body: some View {
        VStack(spacing: 0) {
            if signingIn != nil {
                SheetNavBar("Sign in", leading: .back) { withAnimation(.smooth) { signingIn = nil } }
            } else {
                SheetNavBar("Scan code from computer", leading: hasAccounts ? .close : leading, action: hasAccounts ? done : leave)
            }
            ScrollView {
                VStack(spacing: 8) { page }
                    .frame(maxWidth: Self.width)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            if signingIn == nil { button }
        }
        .animation(.smooth(duration: 0.3), value: place)
        .task { camera = await CameraAccess.ask() }
        .task {
            #if DEBUG
            // `-ScanCode <text>`: as if the camera saw it, for the simulator, which has none.
            if let code = DemoLaunch.string("ScanCode") { await scan.saw(code, for: app) }
            showDemo()
            #endif
        }
        .onDisappear { scan.end() }
        .onChange(of: signingIn.map(app.signedOut.contains)) { _, isSignedOut in
            // The password took: back to the list, where it has its check.
            if isSignedOut == false { withAnimation(.smooth) { signingIn = nil } }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch scan.step {
        case .looking: looking
        case .asking(let number): asking(number)
        case .failed(let error): failed(error)
        case .review(let offer), .adding(let offer): ComputerReview(offer: offer)
        case .added(let added):
            if let signingIn, let account = app.allAccounts.first(where: { $0.id == signingIn }) {
                ImapSignInAgain(account: account)
            } else {
                ComputerResult(added: added) { id in withAnimation(.smooth) { signingIn = id } }
            }
        }
    }

    /// The step's own button, which stays in view under a long list.
    @ViewBuilder
    private var button: some View {
        Group {
            switch scan.step {
            case .looking:
                if camera == .denied {
                    PrimaryButton("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            case .asking: EmptyView()
            case .failed: PrimaryButton("Scan again") { scan.again() }
            case .review: PrimaryButton("Add") { Task { await scan.add(to: app) } }
            case .adding: PrimaryButton("Adding…") {}.disabled(true)
            case .added: PrimaryButton("Done", action: done)
            }
        }
        .frame(maxWidth: Self.width)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    /// Accounts were added: closing the page is being done with it.
    private var hasAccounts: Bool {
        if case .added = scan.step { true } else { false }
    }

    /// Which page is up, for the change from one to the next.
    private var place: Int {
        switch scan.step {
        case .looking: 0
        case .asking(nil): 1
        case .asking: 2
        case .failed: 3
        case .review: 4
        case .adding: 5
        case .added: 6
        }
    }

    // MARK: The camera

    private var looking: some View {
        VStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: Self.corner).fill(Color.surfaceHover)
                switch camera {
                case .allowed:
                    CodeCamera { text in Task { await scan.saw(text, for: app) } }
                        .clipShape(.rect(cornerRadius: Self.corner))
                        .accessibilityElement()
                        .accessibilityLabel(Text("Camera"))
                case .notAsked: EmptyView()
                case .denied: noCamera(Text("Mirador needs the camera to read the code. Turn on Camera for Mirador in the Settings app."))
                case .none: noCamera(Text("This device has no camera Mirador can use."))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: Self.corner).strokeBorder(Color.borderSubtle))
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 380)
            VStack(spacing: 8) {
                Text("In Mirador on your computer, open Settings › Accounts and choose Show QR code under Set up your phone. Then point the camera at the code.")
                    .foregroundStyle(Color.textSecondary)
                Text("Both must be on the same network.")
                    .foregroundStyle(Color.textTertiary)
            }
            .miradorText(.subhead)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private func noCamera(_ why: Text) -> some View {
        VStack(spacing: 12) {
            Icon(.eyeOff, size: 28).foregroundStyle(Color.textTertiary)
            why
                .miradorText(.subhead)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
    }

    // MARK: The computer

    private func asking(_ number: String?) -> some View {
        VStack(spacing: 16) {
            if let number {
                Text("Does your computer show this number?")
                    .miradorText(.headline)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: number)
                    .font(.system(size: 48, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.textPrimary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    // Read out digit by digit.
                    .accessibilityLabel(Text(verbatim: number.map(String.init).joined(separator: " ")))
                Text("If it does, choose Send there. If it shows another number, choose Don’t send.")
                    .miradorText(.subhead)
                    .foregroundStyle(Color.textSecondary)
                ProgressView().padding(.top, 8)
            } else {
                ProgressView().controlSize(.large)
                Text("Connecting to your computer…")
                    .miradorText(.subhead)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.top, 88)
        .onChange(of: number) { _, number in
            if let number { AccessibilityNotification.Announcement(number).post() }
        }
    }

    private func failed(_ error: PhoneSetupError) -> some View {
        VStack(spacing: 16) {
            Icon(.wifiOff, size: 32).foregroundStyle(Color.accentAmber)
            Text("Your accounts did not come over")
                .miradorText(.headline)
                .foregroundStyle(Color.textPrimary)
            Text(verbatim: error.help)
                .miradorText(.subhead)
                .foregroundStyle(Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 88)
    }

    private static let width: CGFloat = 440
    private static let corner: CGFloat = 24

    #if DEBUG
    /// `-ScanDemo number|failed|review|new|added|paired`: a step on the sample accounts, for screenshots.
    private func showDemo() {
        let computer = PhoneComputer(id: "sample-mac", name: "Luan’s MacBook Pro")
        let offer = ComputerOffer(
            settings: PendingBackupImport(
                name: "", bytes: Data(),
                review: BackupReview(accounts: [], added: [SampleData.work.email, SampleData.personal.email, "ana@gmail.com"], missing: [])
            ),
            signedIn: [SampleData.work.email, SampleData.personal.email],
            calendars: [PhoneCalendar(name: "Family", signedIn: true), PhoneCalendar(name: "ana@gmail.com", signedIn: false)],
            computer: computer
        )
        switch DemoLaunch.string("ScanDemo") {
        case "number": scan.show(.asking(number: "482 913"))
        case "failed": scan.show(.failed(.NotFound))
        case "review": scan.show(.review(offer))
        case "new":
            scan.show(.review(ComputerOffer(
                settings: PendingBackupImport(
                    name: "", bytes: Data(), review: BackupReview(accounts: [], added: ["team@example.com"], missing: [])
                ),
                signedIn: ["team@example.com"], calendars: [], computer: computer, isInUse: true
            )))
        case "paired": scan.show(.added(ComputerAccounts(computer: computer, wasInUse: true)))
        case "added":
            app.signedOut = [SampleData.personal.id]
            scan.show(.added(ComputerAccounts(
                accounts: [SampleData.work.id, SampleData.personal.id], signedIn: [SampleData.work.id],
                calendarsLeftOut: ["ana@gmail.com"], computer: computer
            )))
        default: break
        }
    }
    #endif
}

/// What the computer gave, before it is added.
private struct ComputerReview: View {
    let offer: ComputerOffer

    var body: some View {
        let added = offer.review.added, here = offer.review.accounts
        if !added.isEmpty || !here.isEmpty {
            SectionHeader("ACCOUNTS")
            GroupCard {
                ForEach(Array(added.enumerated()), id: \.offset) { index, email in
                    let signedIn = offer.isSignedIn(email)
                    ScannedRow(
                        title: email, detail: signedIn ? nil : Text("You sign in to it here after this"),
                        icon: signedIn ? .check : .key, tint: signedIn ? .accentMint : .accentAmber, divider: index > 0
                    )
                }
                // Only an older Mirador sends these.
                ForEach(Array(here.enumerated()), id: \.offset) { index, email in
                    ScannedRow(
                        title: email, detail: Text("Already here, stays as it is"),
                        icon: .check, tint: .textTertiary, divider: index > 0 || !added.isEmpty
                    )
                }
            }
        }
        if !offer.calendars.isEmpty {
            SectionHeader("CALENDARS")
            GroupCard {
                ForEach(Array(offer.calendars.enumerated()), id: \.offset) { index, calendar in
                    ScannedRow(
                        title: calendar.name, detail: calendar.signedIn ? nil : Text("Its sign-in can’t come along"),
                        icon: calendar.signedIn ? .calendar : .key, tint: calendar.signedIn ? .accent : .accentAmber, divider: index > 0
                    )
                }
            }
        }
        GroupFootnote(
            offer.isInUse
                ? Text("Only what is new is added. Your settings and accounts here stay as they are.")
                : Text("Mirador’s preferences on your computer come too, in place of the ones here.")
        )
        if let computer = offer.computer {
            GroupFootnote(Text("This device stays paired with \(computer.title), so an account you add there later can come here too. The computer asks you first."))
        }
        if !offer.review.missing.isEmpty {
            GroupFootnote(Text("This version of Mirador has no way to sign in to \(AppModel.listed(offer.review.missing)), so it stays on the computer."))
        }
    }
}

/// What was added: who is signed in, and what each of the others needs.
private struct ComputerResult: View {
    let added: ComputerAccounts
    /// Asks for the password of an account.
    let password: (Account.ID) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        let accounts = app.allAccounts.filter { added.accounts.contains($0.id) }
        let waiting = accounts.filter { app.signedOut.contains($0.id) && !$0.isOff }
        if !accounts.isEmpty {
            SectionHeader("ACCOUNTS")
            GroupCard {
                ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                    let needs = waiting.contains(account)
                    ScannedRow(
                        title: account.email, detail: needs ? why(account) : Text("Signed in"),
                        icon: needs ? .key : .check, tint: needs ? .accentAmber : .accentMint, divider: index > 0
                    ) {
                        if needs {
                            PillButton(title: Text("Sign in"), isAccent: true) { signIn(account) }
                                .disabled(app.isSigningIn)
                        }
                    }
                }
            }
        }
        calendars
        if !added.missing.isEmpty {
            GroupFootnote(Text("This version of Mirador has no way to sign in to \(AppModel.listed(added.missing)), so it stayed on the computer."))
        }
        let isEmpty = accounts.isEmpty && added.missing.isEmpty && added.calendars.isEmpty && added.calendarsToSignIn.isEmpty
        if isEmpty, let computer = added.computer {
            paired(computer)
        } else {
            if isEmpty {
                GroupFootnote(added.wasInUse ? Text("Everything the computer sent is here already.") : Text("The computer had no accounts to give."))
            }
            if let computer = added.computer {
                GroupFootnote(Text("Paired with \(computer.title). You can change that in Settings › Paired computers."))
            }
        }
    }

    /// There was only the pairing to keep.
    private func paired(_ computer: PhoneComputer) -> some View {
        VStack(spacing: 16) {
            Icon(.check, size: 32).foregroundStyle(Color.accentMint)
            Text("Paired with \(computer.title)")
                .miradorText(.headline)
                .foregroundStyle(Color.textPrimary)
            Text("When you add an account there, it asks whether this device should have it too. It comes here while Mirador is open, on the same network.")
                .miradorText(.subhead)
                .foregroundStyle(Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 88)
    }

    @ViewBuilder
    private var calendars: some View {
        // Google's that could not come are here once its mail took an app password.
        let users = Dictionary(app.calendar.sources.compactMap { source -> (String, String)? in
            if case .account(_, let user, _) = source.origin { (user.lowercased(), source.id) } else { nil }
        }, uniquingKeysWith: { first, _ in first })
        let google = added.calendarsLeftOut.compactMap { users[$0.lowercased()] }
        let leftOut = added.calendarsLeftOut.filter { users[$0.lowercased()] == nil }
        let came = app.calendar.sources.filter { (added.calendars + added.calendarsToSignIn + google).contains($0.id) }
        if !came.isEmpty || !leftOut.isEmpty {
            SectionHeader("CALENDARS")
            GroupCard {
                ForEach(Array(came.enumerated()), id: \.element.id) { index, source in
                    let needs = added.calendarsToSignIn.contains(source.id)
                    ScannedRow(
                        title: source.name, detail: needs ? Text("Sign in again in Calendar, under Calendars") : nil,
                        icon: needs ? .key : .check, tint: needs ? .accentAmber : .accentMint, divider: index > 0
                    )
                }
                ForEach(Array(leftOut.enumerated()), id: \.element) { index, name in
                    ScannedRow(
                        title: name, detail: Text("Google asks for an app password here"),
                        icon: .key, tint: .accentAmber, divider: index > 0 || !came.isEmpty
                    )
                }
            }
            if !leftOut.isEmpty {
                GroupFootnote("A Google account’s calendars come once you sign in to its mail here with an app password. You can also add them in Calendar, under Calendars.")
            }
        }
    }

    private func why(_ account: Account) -> Text {
        switch app.appPasswords[account.id] {
        case .google?: Text("Google asks for an app password here")
        case _?: Text("It needs its app password")
        case nil: account.provider == nil ? Text("It needs its password") : Text("Sign in again on its own page")
        }
    }

    private func signIn(_ account: Account) {
        guard let provider = account.provider else { return password(account.id) }
        Task { await app.signIn(with: provider, again: account.id, authenticate: webAuthenticationSession.authenticator) }
    }
}

/// An account or a calendar that comes from the computer.
private struct ScannedRow<Trailing: View>: View {
    let title: String
    let detail: Text?
    let icon: MiradorIcon
    let tint: Color
    let divider: Bool
    @ViewBuilder var trailing: Trailing

    init(
        title: String, detail: Text?, icon: MiradorIcon, tint: Color, divider: Bool,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.detail = detail
        self.icon = icon
        self.tint = tint
        self.divider = divider
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                Icon(icon).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title)
                        .miradorText(.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    detail?
                        .miradorText(.footnote)
                        .foregroundStyle(tint == .accentAmber ? Color.accentAmber : Color.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        ComputerScanView(leading: .close, leave: {}, done: {})
            .presentationBackground(Color.surfaceRaised)
    }
    .environment(AppModel.sample(signedIn: false))
}
