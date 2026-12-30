import Foundation
import MiradorCore
import Observation
import UIKit

/// Setting a computer up from this device, step by step: the QR code Mirador shows on a
/// computer without accounts (Add account › From another computer or phone) read with the
/// camera, the number both screens show, and the accounts picked here sent to it over the
/// local network. Nothing leaves this device before `send`. One for each time the page is
/// opened.
@Observable
final class ComputerHandover {
    enum Step {
        /// The camera looks for a code.
        case looking
        case connecting
        /// The computer waits for the answer to its number.
        case asking(AskingComputer)
        case sending(AskingComputer)
        /// They went. `hasThem`: the computer said that it has them.
        case sent(AskingComputer, hasThem: Bool)
        case failed(PhoneSetupError)
    }

    private(set) var step = Step.looking
    /// What can go to the computer, the mail accounts first, and what it has already.
    private(set) var offered: [ForComputer] = []
    /// The ids switched on. `going` are those of them that go.
    private(set) var picked: Set<String> = []
    /// The scan under way; another one's answer is passed over.
    @ObservationIgnored private var setup: ComputerSetup?
    @ObservationIgnored private let makeSetup: () -> ComputerSetup
    /// How often the connection is looked at while the computer waits.
    @ObservationIgnored private let look: Duration

    init(look: Duration = .seconds(1), makeSetup: @escaping () -> ComputerSetup = { ComputerSetup() }) {
        self.look = look
        self.makeSetup = makeSetup
    }

    // MARK: The computer

    /// A code the camera sees: connects to its computer, and shows the number until there is an
    /// answer. Every other code is passed over, and so is this one once it was taken. The code
    /// of a computer that has accounts itself fails as `NotACode`.
    func saw(_ text: String, for app: AppModel) async {
        guard case .looking = step, isPhoneSetupCode(text: text) else { return }
        let setup = makeSetup()
        self.setup = setup
        step = .connecting
        let device = UIDevice.current.name
        do {
            let computer = try await BlockingWork.run { try setup.connect(code: text, deviceName: device) }
            // The page may be gone meanwhile: the computer was told so.
            guard setup === self.setup else { return }
            let offered = await app.offered(to: setup)
            guard setup === self.setup else { return }
            self.offered = offered
            picked = Set(offered.filter { !$0.there }.map(\.id))
            step = .asking(computer)
            await waitForAnswer(to: setup)
        } catch {
            guard setup === self.setup else { return }
            step = .failed(error as? PhoneSetupError ?? .Interrupted)
        }
    }

    /// Until there is an answer: a computer that is gone, or waited too long, asks no more.
    private func waitForAnswer(to setup: ComputerSetup) async {
        while setup === self.setup, case .asking = step {
            guard setup.isOpen() else {
                step = .failed(.Interrupted)
                return
            }
            do { try await Task.sleep(for: look) } catch { return }
        }
    }

    // MARK: What goes

    /// The mail account whose sign-in a calendar account uses goes too, or is there already.
    func canGo(_ item: ForComputer) -> Bool {
        guard let account = item.withAccount else { return true }
        return picked.contains(account) || offered.contains { $0.id == account && $0.there }
    }

    func goes(_ item: ForComputer) -> Bool { !item.there && picked.contains(item.id) && canGo(item) }

    func pick(_ item: ForComputer, _ isOn: Bool) {
        if isOn { picked.insert(item.id) } else { picked.remove(item.id) }
    }

    /// What goes, as it is switched on now.
    var going: [ForComputer] { offered.filter(goes) }

    /// The computer has all there is here.
    var hasNothingNew: Bool { offered.allSatisfy(\.there) }

    /// Both screens show the number: what is switched on goes, with its passwords and sign-ins.
    func send(from app: AppModel) async {
        let ids = going.map(\.id)
        guard case .asking(let computer) = step, let setup, !ids.isEmpty else { return }
        step = .sending(computer)
        let result = await app.give(ids, to: setup)
        guard setup === self.setup else { return }
        step = switch result {
        case .success(let hasThem): .sent(computer, hasThem: hasThem)
        case .failure(let error): .failed(error)
        }
    }

    /// Back to the camera, after something went wrong.
    func again() {
        end()
        step = .looking
    }

    /// The page went away, or the answer is no: a computer still waiting is told so.
    func end() {
        setup?.cancel()
        setup = nil
    }

    /// Shows a step without a computer, for screenshots.
    #if DEBUG
    func show(_ step: Step, offered: [ForComputer] = []) {
        self.offered = offered
        picked = Set(offered.filter { !$0.there }.map(\.id))
        self.step = step
    }
    #endif
}

extension AppModel {
    /// What can go to the computer that `setup` connected to, and what it has already.
    func offered(to setup: ComputerSetup) async -> [ForComputer] {
        await engine { $0.offeredToComputer(setup: setup) } ?? []
    }

    /// Sends the accounts and calendars with these ids to the computer that `setup` connected
    /// to. Whether it said that it has them.
    func give(_ ids: [String], to setup: ComputerSetup) async -> Result<Bool, PhoneSetupError> {
        let result = await engine { engine -> Result<Bool, PhoneSetupError> in
            do {
                return .success(try engine.giveToComputer(setup: setup, ids: ids))
            } catch {
                return .failure(error as? PhoneSetupError ?? .Interrupted)
            }
        }
        return result ?? .failure(.Interrupted)
    }
}

extension AskingComputer {
    /// What a sentence calls it.
    nonisolated var title: String {
        name.isEmpty ? String(localized: "your computer", comment: "Where accounts go, when the computer has no name.") : name
    }
}

extension PhoneSetupError {
    /// What to say when accounts were to go from here to a computer, and what helps.
    nonisolated var helpGiving: String {
        switch self {
        case .NotACode:
            String(localized: "That computer has accounts to send, and does not ask for any. To add its accounts here, choose Add account, then Scan code from computer.")
        case .Newer:
            String(localized: "The computer has a newer version of Mirador. Update Mirador here, then scan again.")
        case .NotFound:
            String(localized: "The computer did not answer. Connect both to the same Wi-Fi, allow Local Network for Mirador in the Settings app, and let Mirador through the computer’s firewall if it asks. Then scan a new code.")
        case .Interrupted:
            String(localized: "Nothing was sent: the computer waited too long, or the connection was lost. Scan a new code to try again.")
        case .Cancelled:
            String(localized: "The scan was cancelled.")
        }
    }
}
