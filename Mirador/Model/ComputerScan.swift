import Foundation
import MiradorCore
import Observation
import UIKit

/// Setting this device up from a computer, step by step: the QR code Mirador shows there
/// (Settings › Accounts › Set up a phone or computer) read with the camera, what the computer gives
/// over the local network once its user says yes, and its accounts added here. Nothing here
/// changes before `add`. One for each time the page is opened.
@Observable
final class ComputerScan {
    enum Step {
        /// The camera looks for a code.
        case looking
        /// The computer was found or is looked for, and once it asks its user, the number
        /// both screens show.
        case asking(number: String?)
        case failed(PhoneSetupError)
        /// The code is of a computer without accounts, which asks for some (`ComputerHandover`).
        case asksForAccounts
        /// What it gave, before anything is added.
        case review(ComputerOffer)
        case adding(ComputerOffer)
        case added(ComputerAccounts)
    }

    private(set) var step = Step.looking
    /// The scan under way; another one's answer is passed over.
    @ObservationIgnored private var setup: PhoneSetup?
    @ObservationIgnored private let makeSetup: () -> PhoneSetup

    init(makeSetup: @escaping () -> PhoneSetup = { PhoneSetup() }) {
        self.makeSetup = makeSetup
    }

    /// A code the camera sees: fetches what its computer gives. Every other code is passed
    /// over, and so is this one once it was taken.
    func saw(_ text: String, for app: AppModel) async {
        guard case .looking = step, isPhoneSetupCode(text: text) else { return }
        guard !isComputerRequestCode(text: text) else {
            step = .asksForAccounts
            return
        }
        let setup = makeSetup()
        self.setup = setup
        step = .asking(number: nil)
        let device = UIDevice.current.name
        let watching = Task { await showNumber(of: setup) }
        defer { watching.cancel() }
        await app.tellComputer(for: setup)
        // The page may be gone meanwhile: no computer is asked for it.
        guard setup === self.setup else { return }
        do {
            let bytes = try await BlockingWork.run { try setup.receive(code: text, deviceName: device) }
            guard setup === self.setup else { return }
            guard let offer = await app.reviewComputer(bytes, from: setup) else {
                step = .failed(.Interrupted)
                return
            }
            guard setup === self.setup else { return }
            step = .review(offer)
            // Nothing to look at first: the computer's user chose Pair.
            if offer.hasNothingNew { await add(to: app) }
        } catch {
            guard setup === self.setup else { return }
            step = .failed(error as? PhoneSetupError ?? .Interrupted)
        }
    }

    /// The number, as soon as the computer asks its user: it stays up until there is an
    /// answer.
    private func showNumber(of setup: PhoneSetup) async {
        while !Task.isCancelled {
            if setup === self.setup, case .asking(let shown) = step, let number = setup.number(), number != shown {
                step = .asking(number: number)
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// Adds what the computer gave. The review stays up when it could not be (the alert says
    /// why).
    func add(to app: AppModel) async {
        guard case .review(let offer) = step, let setup else { return }
        step = .adding(offer)
        guard let added = await app.addFromComputer(offer, setup: setup) else {
            step = .review(offer)
            return
        }
        step = .added(added)
        await app.openFromComputer(added)
    }

    /// Back to the camera, after something went wrong.
    func again() {
        end()
        step = .looking
    }

    /// The page went away: a computer still asking is told so.
    func end() {
        setup?.cancel()
        setup = nil
    }

    /// Shows a step without a computer, for screenshots.
    #if DEBUG
    func show(_ step: Step) { self.step = step }
    #endif
}

/// What a computer gave: its settings, what adding them does here, and who comes signed in.
nonisolated struct ComputerOffer: Sendable {
    let settings: PendingBackupImport
    /// The addresses whose sign-ins came with them.
    let signedIn: [String]
    /// Its calendar accounts and links.
    let calendars: [PhoneCalendar]
    /// The computer this device stays paired with once they are added; nil when it does not
    /// pair (an older Mirador).
    var computer: PhoneComputer?
    /// There are accounts here already: only those that are not are added, and the settings
    /// of this device stay.
    var isInUse = false

    var review: BackupReview { settings.review }

    /// All it had for this device is here: there is only the pairing to keep.
    var hasNothingNew: Bool {
        isInUse && computer != nil && review.accounts.isEmpty && review.added.isEmpty && review.missing.isEmpty && calendars.isEmpty
    }

    func isSignedIn(_ email: String) -> Bool {
        signedIn.contains { $0.caseInsensitiveCompare(email) == .orderedSame }
    }
}

/// What was added from a computer, and what still needs something.
nonisolated struct ComputerAccounts: Sendable {
    /// The accounts that came or were signed in to, by id, as they are listed here.
    /// `AppModel.signedOut` has those that need signing in to.
    var accounts: [Account.ID] = []
    /// The mail accounts that came signed in.
    var signedIn: [Account.ID] = []
    /// Accounts this build has no way to sign in to, by address.
    var missing: [String] = []
    /// The calendar accounts that came, by source, and those of them to sign in to again.
    var calendars: [String] = []
    var calendarsToSignIn: [String] = []
    /// Google accounts whose calendars can't come to this build, by address.
    var calendarsLeftOut: [String] = []
    /// The computer this device is paired with now.
    var computer: PhoneComputer?
    /// There were accounts here before.
    var wasInUse = false
}

extension PhoneComputer {
    /// What a sentence calls it.
    nonisolated var title: String {
        name.isEmpty ? String(localized: "your computer", comment: "Where accounts come from, when the computer has no name.") : name
    }
}

extension PhoneSetupError {
    /// What to say, and what helps.
    nonisolated var help: String {
        switch self {
        case .NotACode:
            String(localized: "That is not a code from Mirador on a computer.")
        case .Newer:
            String(localized: "The computer has a newer version of Mirador. Update Mirador here, then scan again.")
        case .NotFound:
            String(localized: "The computer did not answer. Connect both to the same Wi-Fi, and allow Local Network for Mirador in the Settings app. Then scan a new code.")
        case .Interrupted:
            String(localized: "The computer sent nothing: someone chose Don’t send there, the code was used already, or the connection was lost. Scan a new code to try again.")
        case .Cancelled:
            String(localized: "The scan was cancelled.")
        }
    }
}
