import Foundation
import MiradorCore
import UIKit

/// The accounts of a computer added here (`ComputerScan`): its settings go in as a backup's
/// do, then its sign-ins. This device stays paired with it, and gets what its user sends here
/// later (`followComputers`).
extension AppModel {
    /// How long after one look the paired computers are asked again, while the app is in front.
    nonisolated static let computerWait: Duration = .seconds(60)
    /// How long a computer that just gave its accounts takes to listen for this device again.
    nonisolated static let computerListens: Duration = .seconds(2)

    /// The computer that `setup` is about to ask is told what is here, to offer the rest.
    func tellComputer(for setup: PhoneSetup) async {
        await engine { $0.tellPhoneSetup(setup: setup) }
    }

    /// What adding `bytes` would do, changing nothing. Nil when they can't be used: the alert
    /// says why.
    func reviewComputer(_ bytes: Data, from setup: PhoneSetup) async -> ComputerOffer? {
        guard let review = await engine(report: true, work: { try $0.reviewComputerSettings(bytes: bytes) }) else { return nil }
        let name = String(localized: "your computer", comment: "Where the settings come from, in place of a backup file’s name.")
        return ComputerOffer(
            settings: PendingBackupImport(name: name, bytes: bytes, review: review),
            signedIn: setup.signedIn(), calendars: setup.calendars(),
            computer: setup.computer(), isInUse: !allAccounts.isEmpty
        )
    }

    /// Adds the accounts, then keeps the sign-ins that came with them. With accounts here
    /// already nothing else changes; without any, the computer's preferences come too, as a
    /// backup's do. Nil when they were refused (the alert says why).
    func addFromComputer(_ offer: ComputerOffer, setup: PhoneSetup) async -> ComputerAccounts? {
        let bytes = offer.settings.bytes
        let done: BackupReview?
        if allAccounts.isEmpty {
            done = await importSettings(bytes) { try $0.importComputerSettings(bytes: bytes) }
        } else {
            done = await engine(report: true) { try $0.importComputerSettings(bytes: bytes) }
            if let done { await accountsCame(done.added) }
        }
        guard let done else { return nil }
        let computer = setup.computer()
        let kept = await engine(report: true) { $0.keepPhoneSignIns(setup: setup) }
        signedOut.subtract(kept?.accounts ?? [])
        await loadComputers()
        if phase == .welcome, !accounts.isEmpty { phase = .signedIn }
        let came = Set(done.added.map { $0.lowercased() })
        let signedIn = kept?.accounts ?? []
        return ComputerAccounts(
            accounts: allAccounts.filter { came.contains($0.email.lowercased()) || signedIn.contains($0.id) }.map(\.id),
            signedIn: signedIn,
            missing: done.missing,
            calendars: kept?.calendars ?? [],
            calendarsToSignIn: kept?.calendarsToSignIn ?? [],
            calendarsLeftOut: kept?.calendarsLeftOut ?? [],
            computer: computer, wasInUse: offer.isInUse
        )
    }

    /// The mail and the calendars of what was added, while its page says so.
    func openFromComputer(_ added: ComputerAccounts) async {
        if !added.wasInUse, accountID != nil { await showInbox() }
        await openAccounts(added.accounts, signedIn: added.signedIn, calendars: added.calendars)
        // The computer hears what is here now, and lists it: it listens a moment after it gave.
        guard added.computer != nil else { return }
        try? await clock.sleep(Self.computerListens)
        await askComputers()
    }

    /// `added` are here now, and nothing else changed: listed, waiting for their sign-ins.
    private func accountsCame(_ added: [String]) async {
        guard !added.isEmpty else { return }
        await reloadAccounts()
        await waitForSignIns(of: added)
    }

    /// Accounts that came from a computer, up to date for the first time.
    private func openAccounts(_ accounts: [Account.ID], signedIn: [Account.ID], calendars: [String]) async {
        await readCalendar()
        if !accounts.isEmpty { await refreshAll() }
        // MARK: Push: a new sign-in asks for push's permissions too.
        pushNeedsConsent.subtract(signedIn)
        if !signedIn.isEmpty { await syncPush(reenabling: Set(signedIn)) }
        await bringMailCalendars()
        if !calendars.isEmpty { await syncCalendars() }
    }

    // MARK: The computers paired with

    /// The computers this device is paired with, as the engine has them.
    func loadComputers() async {
        if let computers = await engine(work: { $0.pairedComputers() }) { pairedComputers = computers }
    }

    /// Asks the paired computers at once and then every minute, until the task is cancelled:
    /// run it while the app is in front. A computer sends only what its user picked there.
    func followComputers() async {
        guard phase == .signedIn else { return }
        await loadComputers()
        while !Task.isCancelled {
            if !pairedComputers.isEmpty, hasNetwork, let news = await askComputers() {
                var toast = Toast(icon: .mail, text: news, duration: Toast.telling)
                toast.isFromComputer = true
                show(toast)
            }
            try? await clock.sleep(Self.computerWait)
        }
    }

    /// Asks the paired computers for what was picked for this device since, which comes signed
    /// in where it can. What came, as a sentence; nil for nothing, the usual answer.
    @discardableResult
    func askComputers() async -> String? {
        guard !isAskingComputers else { return nil }
        isAskingComputers = true
        defer { isAskingComputers = false }
        let device = UIDevice.current.name
        guard let given = await engine(work: { $0.newFromComputers(deviceName: device) }), !given.isEmpty else { return nil }
        await accountsCame(given.flatMap(\.added))
        let signedIn = given.flatMap(\.signIns.accounts)
        signedOut.subtract(signedIn)
        // One of them may have another name or place by now.
        await loadComputers()
        let came = Set(given.flatMap(\.added).map { $0.lowercased() })
        await openAccounts(
            allAccounts.filter { came.contains($0.email.lowercased()) }.map(\.id),
            signedIn: signedIn, calendars: given.flatMap(\.signIns.calendars)
        )
        let sentences = given.compactMap(sentence)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// Ends the pairing with a computer. The accounts that came from it stay.
    func forgetComputer(_ computer: PhoneComputer) async {
        await engine(report: true) { try $0.forgetComputer(id: computer.id) }
        await loadComputers()
    }

    /// What a computer gave, and what it still needs. Nil when it was all here.
    private func sentence(_ given: FromComputer) -> String? {
        let calendars = calendar.sources.filter { given.signIns.calendars.contains($0.id) || given.signIns.calendarsToSignIn.contains($0.id) }
        let came = given.added + calendars.map(\.name)
        var parts: [String] = []
        if !came.isEmpty {
            parts.append(String(localized: "Added from \(given.computer.title): \(Self.listed(came)).", comment: "A computer, then the accounts and calendars it sent."))
        }
        let waiting = allAccounts.filter { signedOut.contains($0.id) && given.added.contains($0.email) }.map(\.email)
        if !waiting.isEmpty { parts.append(String(localized: "Sign in to \(Self.listed(waiting)) in Settings › Accounts.")) }
        let calendarsWaiting = calendars.filter { given.signIns.calendarsToSignIn.contains($0.id) }.map(\.name)
        if !calendarsWaiting.isEmpty {
            parts.append(String(localized: "Sign in to \(Self.listed(calendarsWaiting)) in Calendar, under Calendars."))
        }
        if !given.signIns.calendarsLeftOut.isEmpty {
            parts.append(String(localized: "Google’s calendars need an app password here. Add those of \(Self.listed(given.signIns.calendarsLeftOut)) in Calendar, under Calendars."))
        }
        if !given.missing.isEmpty {
            parts.append(String(localized: "This version of Mirador has no way to sign in to \(Self.listed(given.missing)), so it stayed on the computer."))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
