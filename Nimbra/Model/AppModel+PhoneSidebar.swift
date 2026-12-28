import Foundation

/// The phone's sidebar (`PhoneNavigation`): what is picked in it is what the Inbox lists,
/// every account's or one's, so the two always say the same.
extension AppModel {
    /// The sidebar is in use, on All inboxes or an account as it was left. The first time, with
    /// several accounts, that is All inboxes, as the tabs' Inbox lists them.
    func openPhoneSidebar() {
        if spaceAccounts.count > 1, !deviceDefaults.bool(forKey: PhoneNavigation.openedKey) {
            deviceDefaults.set(true, forKey: PhoneNavigation.openedKey)
            showsEveryAccount = true
        }
        inboxMergesAccounts = showsEveryAccount
    }

    /// Changed in Settings from the bottom bar: the sidebar opens on what the Inbox listed.
    func openPhoneSidebarFromTabs() {
        if spaceAccounts.count > 1 { deviceDefaults.set(true, forKey: PhoneNavigation.openedKey) }
        showsEveryAccount = isInboxMerged
        inboxMergesAccounts = showsEveryAccount
    }

    /// All inboxes (nil) or an account picked in the slim sidebar: its inbox, and its mailboxes
    /// in the sidebar beside it.
    func pickInSidebar(_ account: Account.ID?) async {
        showsEveryAccount = account == nil
        inboxMergesAccounts = showsEveryAccount
        guard let account, account != accountID else { return }
        await selectAccount(account)
        await selectSplit(nil)
    }
}
