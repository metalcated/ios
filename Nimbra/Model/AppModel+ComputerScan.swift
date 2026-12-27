import Foundation
import NimbraCore

/// The accounts of a computer added here (`ComputerScan`): its settings go in as a backup's
/// do, then its sign-ins.
extension AppModel {
    /// What adding `bytes` would do, changing nothing. Nil when they can't be used: the alert
    /// says why.
    func reviewComputer(_ bytes: Data, from setup: PhoneSetup) async -> ComputerOffer? {
        guard let review = await engine(report: true, work: { try $0.reviewSettingsBackup(bytes: bytes) }) else { return nil }
        let name = String(localized: "your computer", comment: "Where the settings come from, in place of a backup file’s name.")
        return ComputerOffer(
            settings: PendingBackupImport(name: name, bytes: bytes, review: review),
            signedIn: setup.signedIn(), calendars: setup.calendars()
        )
    }

    /// Imports the settings, then keeps the sign-ins that came with them. Nil when they were
    /// refused (the alert says why).
    func addFromComputer(_ offer: ComputerOffer, setup: PhoneSetup) async -> ComputerAccounts? {
        guard let done = await importSettingsBackup(offer.settings) else { return nil }
        let kept = await engine(report: true) { $0.keepPhoneSignIns(setup: setup) }
        signedOut.subtract(kept?.accounts ?? [])
        if phase == .welcome, !accounts.isEmpty { phase = .signedIn }
        let came = Set((done.accounts + done.added).map { $0.lowercased() })
        return ComputerAccounts(
            accounts: allAccounts.filter { came.contains($0.email.lowercased()) }.map(\.id),
            signedIn: kept?.accounts ?? [],
            missing: done.missing,
            calendars: kept?.calendars ?? [],
            calendarsToSignIn: kept?.calendarsToSignIn ?? [],
            calendarsLeftOut: kept?.calendarsLeftOut ?? []
        )
    }

    /// The mail and the calendars of what was added, while its page says so.
    func openFromComputer(_ added: ComputerAccounts) async {
        await readCalendar()
        if accountID != nil { await showInbox() }
        await refreshAll()
        // MARK: Push: a new sign-in asks for push's permissions too.
        pushNeedsConsent.subtract(added.signedIn)
        await syncPush(reenabling: Set(added.signedIn))
        await bringMailCalendars()
        if !added.calendars.isEmpty { await syncCalendars() }
    }
}
