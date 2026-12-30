import SwiftUI
import Synchronization
import UIKit

@main
struct MiradorApp: App {
    @State private var app: AppModel
    @Environment(\.scenePhase) private var scenePhase
    // MARK: Notifications
    /// Answers notifications; the center keeps its delegate weakly.
    @State private var responder: NotificationResponder
    // MARK: Push
    /// The APNs token and the silent pushes.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        AttachmentFiles.clearAtLaunch()
        let app = MiradorApp.makeModel()
        _app = State(initialValue: app)
        let responder = NotificationResponder(app: app)
        responder.start()
        _responder = State(initialValue: responder)
        delegate.app = app
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            // `-DuoFrame landscape`: the app at an iPhone Duo's size, for screenshots.
            if let frame = DuoHarness.Frame.atLaunch {
                DuoHarness(frame: frame).environment(app)
            } else {
                RootView().environment(app)
            }
            #else
            RootView()
                .environment(app)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { flush() }
            // MARK: Usage counts
            // Each time Mirador comes to the front: one anonymous count (`UsageCounts`).
            if phase == .active { countOpen() }
            // MARK: Updates
            if phase == .active { checkForUpdate() }
        }
        // The hardware keyboard's shortcuts, in the iPad's menu bar.
        .commands { MailCommands(app: app) }
        // MARK: Notifications
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { [app] in
            await app.runBackgroundRefresh()
        }
    }

    /// One anonymous count of this open, off the main actor (`UsageCounts`).
    private func countOpen() {
        let version = String(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        Task.detached(priority: .utility) { await UsageCounts.live().opened(osVersion: version) }
    }

    /// Asks the App Store for a newer Mirador, every six hours at most (`UpdateCheck`); not in
    /// the unit tests' host.
    private func checkForUpdate() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        #if DEBUG
        if let version = DemoLaunch.string("UpdateFound") { return UpdateCheck.app.pretend(version) }
        #endif
        Task { await UpdateCheck.app.cameToFront() }
    }

    /// Debug builds open a sheet straight away, for screenshots: `-Present add-account`
    /// (09 · Add account), `-Present other-address` (10 · IMAP setup) or `-Present gmail`
    /// (the Gmail form, with an app password), or `-Present computer` (a computer's code, with
    /// `-ScanCode …` for one and `-ScanDemo …` for a step). `-MailAlone YES`: after Microsoft's sign-in
    /// for the calendars too came to nothing (`AppModel.offersMailAlone`).
    private static var presentedAtLaunch: AddAccountStart? {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "Present") {
        case "add-account": .providers
        case "other-address": .otherAddress
        case "gmail": .gmail
        case "computer": .computer
        default: nil
        }
        #else
        nil
        #endif
    }

    /// The real engine, except in the unit tests' host (which make their own engines, and
    /// must not open the app's folders or Keychain) and, in debug builds, the demo launch
    /// with the sample mail (`-SignedIn YES`, for screenshots).
    private static func makeModel() -> AppModel {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return .sample(signedIn: false)
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "SignedIn") {
            let signedOut: Set<Account.ID> = UserDefaults.standard.string(forKey: "SettingsScreen") == "signed-out" ? [SampleData.personal.id] : []
            let app = AppModel.sample(
                offline: UserDefaults.standard.bool(forKey: "Offline"), signedOut: signedOut,
                appleContacts: UserDefaults.standard.string(forKey: "AppleContacts").flatMap(SampleContactSource.Demo.init) ?? .off,
                // MARK: First sync: `-FirstSync YES`, nothing kept and the first listing held.
                firstSync: UserDefaults.standard.bool(forKey: "FirstSync"),
                // MARK: Spaces: `-SampleSpaces YES`, Work, Personal and Side project.
                spaces: UserDefaults.standard.bool(forKey: "SampleSpaces"),
                // MARK: Gatekeeper: `-Gatekeeper YES`, four people waiting.
                gatekeeper: UserDefaults.standard.bool(forKey: "Gatekeeper"),
                // MARK: Inbox categories: `-FocusedInbox YES`, Focused and Other.
                focusedInbox: UserDefaults.standard.bool(forKey: "FocusedInbox"),
                // MARK: Templates: `-Templates none`, as before the first one is saved.
                templates: UserDefaults.standard.string(forKey: "Templates") == "none" ? [] : SampleData.templates
            )
            app.addingAccount = presentedAtLaunch
            app.offersMailAlone = UserDefaults.standard.bool(forKey: "MailAlone")
            // MARK: Compose
            app.startComposeDemo()
            // MARK: Settings: `-Present settings` (and `-SettingsScreen …`, see `SettingsRoute`).
            app.showsSettings = UserDefaults.standard.string(forKey: "Present") == "settings"
            // MARK: Search
            // `-Present search -SearchQuery mi`: People and the conversations for what is typed.
            app.isSearching = UserDefaults.standard.string(forKey: "Present") == "search"
            app.signedOut = signedOut
            app.startParityDemo()
            return app
        }
        #endif
        let app = AppModel()
        app.addingAccount = presentedAtLaunch
        #if DEBUG
        app.offersMailAlone = UserDefaults.standard.bool(forKey: "MailAlone")
        #endif
        return app
    }

    /// Writes what waits to be written while iOS still gives the app time. The engine
    /// stops writing after a few seconds, well within what a background task is given.
    private func flush() {
        let task = BackgroundTaskToken(name: "Saving mail")
        Task {
            await app.enteredBackground()
            await app.flush()
            task.end()
        }
    }
}

/// Ends a UIKit background task exactly once, whether finished or expired by iOS.
private nonisolated final class BackgroundTaskToken: Sendable {
    private let id = Mutex(UIBackgroundTaskIdentifier.invalid)

    @MainActor
    init(name: String) {
        let task = UIApplication.shared.beginBackgroundTask(withName: name) { [self] in
            end()
        }
        id.withLock { $0 = task }
    }

    func end() {
        let task = id.withLock { current -> UIBackgroundTaskIdentifier in
            defer { current = .invalid }
            return current
        }
        guard task != .invalid else { return }
        MainActor.assumeIsolated {
            UIApplication.shared.endBackgroundTask(task)
        }
    }
}
