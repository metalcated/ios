import MiradorCore
import SwiftUI

/// Settings › Set up a computer: the camera looks for the code Mirador shows on a computer
/// without accounts, the number to compare there comes up over what can go, and Send hands it
/// over. Nothing goes before that.
struct ComputerHandoverView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var handover = ComputerHandover()
    @State private var camera = CameraAccess.now

    var body: some View {
        SettingsScreen(title: Text("Set up a computer", comment: "Settings: the row and page that send this device’s accounts to a computer.")) {
            VStack(spacing: 8) { page }
                .frame(maxWidth: Self.width)
                .frame(maxWidth: .infinity)
        }
        // The step's own button, which stays in view under a long list.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) { buttons }
                .frame(maxWidth: Self.width)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 20)
                .background(Color.surfaceRaised)
        }
        .animation(.smooth(duration: 0.3), value: place)
        // A swipe down is no answer to the computer.
        .interactiveDismissDisabled()
        .task { camera = await CameraAccess.ask() }
        .task {
            #if DEBUG
            // `-ScanCode <text>`: as if the camera saw it, for the simulator, which has none.
            if let code = DemoLaunch.string("ScanCode") { await handover.saw(code, for: app) }
            showDemo()
            #endif
        }
        .onDisappear { handover.end() }
    }

    @ViewBuilder
    private var page: some View {
        switch handover.step {
        case .looking:
            CodeScanner(
                camera: camera,
                how: Text("In Mirador on the new computer, choose From another computer or phone, then Show a code to scan. Point the camera at that code.")
            ) { text in Task { await handover.saw(text, for: app) } }
        case .connecting:
            message { ProgressView().controlSize(.large) } detail: { Text("Connecting to your computer…") }
        case .asking(let computer) where handover.hasNothingNew:
            // No number to compare: there is nothing to say yes to.
            message {
                Icon(.check, size: 32).foregroundStyle(Color.accentMint)
            } title: {
                Text("Nothing to send to \(computer.title)")
            } detail: {
                Text("It has every account and calendar that can go there already.")
            }
        case .asking(let computer), .sending(let computer): review(computer)
        case .sent(let computer, let hasThem): sent(computer, hasThem: hasThem)
        case .failed(let error):
            message {
                Icon(.wifiOff, size: 32).foregroundStyle(Color.accentAmber)
            } title: {
                Text("Your accounts did not go over")
            } detail: {
                Text(verbatim: error.helpGiving)
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch handover.step {
        case .looking: if camera == .denied { OpenSettingsButton() }
        case .connecting: EmptyView()
        case .asking:
            if handover.hasNothingNew {
                PrimaryButton("Done") { dismiss() }
            } else {
                PrimaryButton("Send") { Task { await handover.send(from: app) } }
                    .disabled(handover.going.isEmpty)
                Button { dismiss() } label: {
                    Text("Don’t send")
                        .miradorText(.headline)
                        .foregroundStyle(Color.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        case .sending: PrimaryButton("Sending…") {}.disabled(true)
        case .sent: PrimaryButton("Done") { dismiss() }
        case .failed: PrimaryButton("Scan again") { handover.again() }
        }
    }

    /// Which page is up, for the change from one to the next.
    private var place: Int {
        switch handover.step {
        case .looking: 0
        case .connecting: 1
        case .asking: 2
        case .sending: 3
        case .sent: 4
        case .failed: 5
        }
    }

    // MARK: What goes

    @ViewBuilder
    private func review(_ computer: AskingComputer) -> some View {
        VStack(spacing: 12) {
            Text("Does \(computer.title) show this number?")
                .miradorText(.headline)
                .foregroundStyle(Color.textPrimary)
            NumberToCompare(number: computer.number)
            Text("Send your accounts only if it does.")
                .miradorText(.subhead)
                .foregroundStyle(Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .onAppear { AccessibilityNotification.Announcement(computer.number).post() }
        let mail = handover.offered.filter { !$0.calendar }, calendars = handover.offered.filter(\.calendar)
        if !mail.isEmpty {
            SectionHeader("ACCOUNTS")
            GroupCard { rows(mail) }
        }
        if !calendars.isEmpty {
            SectionHeader("CALENDARS")
            GroupCard { rows(calendars) }
        }
        GroupFootnote("Passwords and sign-ins go along: encrypted, straight to that computer, through no server.")
    }

    private func rows(_ items: [ForComputer]) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            row(item, divider: index > 0)
        }
    }

    @ViewBuilder
    private func row(_ item: ForComputer, divider: Bool) -> some View {
        if item.there {
            ScannedRow(title: item.name, detail: Text("Already on that computer"), icon: .check, tint: .textTertiary, divider: divider)
        } else {
            let canGo = handover.canGo(item), why = hint(for: item)
            let isOn = Binding { handover.goes(item) } set: { handover.pick(item, $0) }
            ScannedRow(
                title: item.name, detail: why, icon: item.calendar ? .calendar : .mail,
                tint: canGo ? .accent : .textTertiary, divider: divider
            ) {
                Toggle(isOn: isOn) { Text(verbatim: item.name) }
                    .labelsHidden()
                    .tint(Color.accent)
            }
            .disabled(!canGo || isSending)
            .accessibilityRepresentation {
                Toggle(isOn: isOn) {
                    Text(verbatim: item.name)
                    why
                }
                .disabled(!canGo || isSending)
            }
        }
    }

    /// What is to know about one that can go.
    private func hint(for item: ForComputer) -> Text? {
        if !handover.canGo(item) { return Text("Goes only with its mail account") }
        return item.signsInAgain ? Text("Google asks you to sign in again there") : nil
    }

    private var isSending: Bool {
        if case .sending = handover.step { true } else { false }
    }

    // MARK: Afterwards

    private func sent(_ computer: AskingComputer, hasThem: Bool) -> some View {
        let again = hasThem ? handover.going.filter(\.signsInAgain).map(\.name) : []
        return message {
            Icon(hasThem ? .check : .wifiOff, size: 32).foregroundStyle(hasThem ? Color.accentMint : Color.accentAmber)
        } title: {
            hasThem ? Text("Your accounts are on \(computer.title)") : Text("Look at \(computer.title)")
        } detail: {
            if !again.isEmpty {
                Text("On the computer, sign in again to \(AppModel.listed(again)).")
                    .foregroundStyle(Color.textPrimary)
            }
            hasThem
                ? Text("They stay on this device too. An account you add here later does not go there by itself.")
                : Text("Your accounts were sent, but the connection was lost before the computer said that it has them. If they are not there, scan a new code.")
        }
    }

    private func message(
        @ViewBuilder picture: () -> some View, @ViewBuilder title: () -> some View = { EmptyView() }, @ViewBuilder detail: () -> some View
    ) -> some View {
        VStack(spacing: 16) {
            picture()
            title()
                .miradorText(.headline)
                .foregroundStyle(Color.textPrimary)
            // One line or more, each with the space between them.
            Group { detail() }
                .miradorText(.subhead)
                .foregroundStyle(Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 88)
    }

    private static let width: CGFloat = 440

    #if DEBUG
    /// `-HandoverDemo asking|nothing-new|sent|lost|failed`: a step on the sample accounts, for screenshots.
    private func showDemo() {
        let computer = AskingComputer(name: "Office PC", number: "482 913")
        let offered = [
            ForComputer(id: "1", name: SampleData.work.email, calendar: false, there: false, signsInAgain: false, withAccount: nil),
            ForComputer(id: "2", name: SampleData.personal.email, calendar: false, there: true, signsInAgain: false, withAccount: nil),
            ForComputer(id: "3", name: "ana@gmail.com", calendar: false, there: false, signsInAgain: true, withAccount: nil),
            ForComputer(id: "4", name: "Family", calendar: true, there: false, signsInAgain: false, withAccount: nil),
            ForComputer(id: "5", name: "ana@gmail.com", calendar: true, there: false, signsInAgain: false, withAccount: "3"),
        ]
        switch DemoLaunch.string("HandoverDemo") {
        case "asking": handover.show(.asking(computer), offered: offered)
        case "nothing-new": handover.show(.asking(computer), offered: [offered[1]])
        case "sent": handover.show(.sent(computer, hasThem: true), offered: offered)
        case "lost": handover.show(.sent(computer, hasThem: false), offered: offered)
        case "failed": handover.show(.failed(.NotFound))
        default: break
        }
    }
    #endif
}

#Preview {
    NavigationStack { ComputerHandoverView() }
        .environment(AppModel.sample())
}
