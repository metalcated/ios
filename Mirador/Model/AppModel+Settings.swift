import Foundation
import MiradorCore

/// Settings: the engine's preferences, each account's signatures, removing an account from
/// Settings, and which accounts notify.
extension AppModel {
    // MARK: Preferences

    /// Reads the preferences the engine keeps; whether they could be read. Load remote images
    /// is on only once someone turned it on here (`ImageChoices`). Disk.
    @discardableResult
    func loadPreferences() async -> Bool {
        imagesIn = ImageChoices.accounts(in: deviceDefaults)
        guard var read = await engine(work: { $0.preferences() }) else { return false }
        read.loadImages = read.loadImages && ImageChoices.isAsked(in: deviceDefaults)
        let grouped = preferences.conversations
        preferences = read
        // Changed elsewhere (a settings backup): the lists follow.
        if grouped != read.conversations {
            forgetRows()
            if phase == .signedIn { Task { await showInbox() } }
        }
        return true
    }

    /// Changes one preference: shown at once, kept by the engine, and put back when the
    /// engine refuses it (the alert says why). Kept, Notifications brings the badge and the
    /// snoozes' returns in line with it.
    func setPreference<Value: Equatable>(_ keyPath: WritableKeyPath<Preferences, Value>, _ value: Value) async {
        let before = preferences[keyPath: keyPath]
        guard before != value else { return }
        preferences[keyPath: keyPath] = value
        let changed = preferences
        let isImages = keyPath as AnyKeyPath == \Preferences.loadImages
        // Before the engine keeps it, so its on is never read as one nobody chose.
        if isImages, changed.loadImages { ImageChoices.setAsked(true, in: deviceDefaults) }
        if await engine(report: true, work: { try $0.setPreferences(preferences: changed) }) == nil {
            preferences[keyPath: keyPath] = before
            if isImages { ImageChoices.setAsked(preferences.loadImages, in: deviceDefaults) }
            return
        }
        if isImages {
            // An open conversation follows at once.
            ImageChoices.setAsked(preferences.loadImages, in: deviceDefaults)
            readingOptions.loadImages = preferences.loadImages
        }
        if keyPath as AnyKeyPath == \Preferences.readerImages {
            // Images in the reader on or off: everywhere at once, no conversation kept otherwise.
            readingOptions.readerImages = preferences.readerImages
            readerImagesFlipped = []
        }
        if keyPath as AnyKeyPath == \Preferences.conversations { await rowsChanged() }
        if keyPath as AnyKeyPath == \Preferences.badgeAllFolders, preferences.badgeAllFolders {
            // Counted at once, so the badge has them before the next check for mail.
            for account in accounts.map(\.id) { await countUnreadElsewhere(account) }
        }
        // MARK: Push: every pushed account registered again for what it notifies about.
        let renewing = keyPath as AnyKeyPath == \Preferences.notifyAllFolders ? pushedAccounts : []
        await notificationPreferencesChanged(renewingPush: renewing)
    }

    // MARK: Remote images

    /// Settings › Appearance › Always load images in: whether the account's mail loads its
    /// remote images although Load remote images is off, except in Spam and Trash. An open
    /// conversation follows at once.
    func setLoadsImages(_ on: Bool, for account: Account.ID) {
        if on { imagesIn.insert(account) } else { imagesIn.remove(account) }
        ImageChoices.setAccounts(imagesIn, in: deviceDefaults)
    }

    /// Turns Load remote images off in the engine's settings when it is on there and nobody
    /// turned it on here, so that a backup made of them says what the app does. Disk.
    func holdImagesBack() async {
        guard !ImageChoices.isAsked(in: deviceDefaults) else { return }
        await engine { engine in
            var kept = engine.preferences()
            guard kept.loadImages else { return }
            kept.loadImages = false
            try engine.setPreferences(preferences: kept)
        }
    }

    // MARK: Signatures

    /// Reads an account's signatures. Disk.
    func loadSignatures(_ account: Account.ID) async {
        if let read = await engine(for: account, work: { $0.signatures(accountId: account) }) {
            signatures[account] = read
        }
    }

    /// Keeps a signature: a new one (`id` nil) is added first. Whether it was kept; a
    /// failure is in `alert`. `isDefault` makes it the account's default, or takes that
    /// away (then new messages start without one).
    @discardableResult
    func saveSignature(_ id: String?, account: Account.ID, name: String, html: String, isDefault: Bool) async -> Bool {
        let saved = await engine(for: account, report: true) { engine -> String in
            let id = try id ?? engine.addSignature(accountId: account)
            try engine.updateSignature(signatureId: id, name: name, html: html)
            let wasDefault = engine.signatures(accountId: account).first { $0.id == id }?.isDefault ?? false
            if isDefault != wasDefault {
                try engine.setDefaultSignature(accountId: account, signatureId: isDefault ? id : nil)
            }
            return id
        }
        await loadSignatures(account)
        return saved != nil
    }

    /// Deletes a signature. Mail already sent and drafts keep it.
    @discardableResult
    func deleteSignature(_ signature: SignatureInfo) async -> Bool {
        let deleted: Void? = await engine(for: signature.accountId, report: true) { try $0.deleteSignature(signatureId: signature.id) }
        await loadSignatures(signature.accountId)
        return deleted != nil
    }

    // MARK: Accounts

    /// Removes an account from Settings: as `removeAccount`, and Settings closes after the
    /// last one (Welcome is next). Whether it was removed.
    @discardableResult
    func removeAccountInSettings(_ id: Account.ID) async -> Bool {
        await removeAccount(id)
        let removed = !allAccounts.contains { $0.id == id }
        if removed {
            signatures[id] = nil
            if accounts.isEmpty { showsSettings = false }
        }
        return removed
    }

    /// Add account from Settings: Settings closes, then the add-account sheet opens
    /// (`settingsClosed`), as one sheet cannot open over the other from the root.
    func addAccountFromSettings() {
        addsAccountAfterSettings = true
        showsSettings = false
    }

    /// The Settings sheet went away. A message that could not be saved there
    /// (`unsavedComposers`) is shown again.
    func settingsClosed() {
        guard addsAccountAfterSettings else {
            showUnsaved()
            // Its account may have a key now, or none any more.
            if let composer { Task { await loadSecurity(composer) } }
            return
        }
        addsAccountAfterSettings = false
        addingAccount = .providers
    }
}
