import Foundation
import MiradorCore

/// The screens Settings pushes.
nonisolated enum SettingsRoute: Hashable {
    case account(Account.ID)
    /// A signature of the account, or a new one (`nil`).
    case signature(account: Account.ID, id: String?)
    /// The addresses the account sends from (Send as), and adding one.
    case addresses(Account.ID)
    case newAddress(Account.ID)
    /// One address the account sends from: how it is sent and its signature.
    case address(Account.ID, String)
    /// The addresses that get a copy of everything the account sends.
    case alwaysBcc(Account.ID)
    /// The folders the account uses for Archive, Trash, Spam, Sent and Drafts.
    case roleFolders(Account.ID)
    /// A Microsoft account's shared mailboxes.
    case sharedMailboxes(Account.ID)
    /// What the account signs and encrypts with, and its key's own page when it has both.
    case security(Account.ID)
    case accountKey(Account.ID)
    case backUpKey(Account.ID)
    case importKey(Account.ID)
    case importCertificate(Account.ID)
    /// People's OpenPGP keys, one of them by its fingerprint, and importing one.
    case keys
    case key(String)
    case importPublicKey
    case notifications
    /// Settings › Spaces.
    case spaces
    /// The computers accounts come from.
    case computers
    /// A computer that gets the accounts here.
    case giveToComputer
    /// The accounts' filters, one of them or a new one (nil), and the mail one catches.
    case filters
    case filter(Account.ID, MailFilter.ID?)
    case caughtMail(Account.ID, FilterMatches)
    case blockedSenders
    case appearance
    /// Focused and Other: which accounts, how strict, what goes to Other, and the senders
    /// put in one of the two for good.
    case focusedInbox
    /// Settings › Appearance › App icon.
    case appIcon
    case profilePictures
    /// The accounts whose mail always loads its remote images.
    case imagesIn
    /// The senders and domains whose remote images always load.
    case imagesFrom
    case privacy
    case about

    #if DEBUG
    /// Debug builds open a screen of Settings at launch, for screenshots:
    /// `-Present settings -SettingsScreen account|personal|signed-out|signature|addresses|addresses-imap|address|new-address|always-bcc|mailbox-behaviors|computers|set-up-computer|notifications|filters|new-filter|appearance|app-icon|focused-inbox|profile-pictures|images-from|privacy|about`,
    /// and `security|security-none|security-key|back-up-key|import-key|import-certificate|keys|key|key-changed`
    /// (`signed-out`: the account with its own servers, its password refused).
    static var atLaunch: [SettingsRoute] {
        let account = SampleData.work.id
        return switch UserDefaults.standard.string(forKey: "SettingsScreen") {
        case "account": [.account(account)]
        case "personal": [.account(SampleData.personal.id)]
        case "signed-out": [.account(SampleData.personal.id)]
        case "signature": [.account(account), .signature(account: account, id: "sample-signature-work")]
        case "addresses": [.account(account), .addresses(account)]
        case "addresses-imap": [.account(SampleData.personal.id), .addresses(SampleData.personal.id)]
        case "address": [.account(account), .addresses(account), .address(account, "luan@gjokaj.dev")]
        case "new-address": [.account(SampleData.personal.id), .addresses(SampleData.personal.id), .newAddress(SampleData.personal.id)]
        case "always-bcc": [.account(account), .alwaysBcc(account)]
        case "mailbox-behaviors": [.account(SampleData.personal.id), .roleFolders(SampleData.personal.id)]
        case "security": [.account(account), .security(account)]
        case "security-none": [.account(SampleData.personal.id), .security(SampleData.personal.id)]
        case "security-key": [.account(account), .security(account), .accountKey(account)]
        case "back-up-key": [.account(account), .security(account), .accountKey(account), .backUpKey(account)]
        case "import-key": [.account(SampleData.personal.id), .security(SampleData.personal.id), .importKey(SampleData.personal.id)]
        case "import-certificate": [.account(SampleData.personal.id), .security(SampleData.personal.id), .importCertificate(SampleData.personal.id)]
        case "keys": [.keys]
        case "key": [.keys, .key(SampleSecurity.jonahKey)]
        case "key-changed": [.keys, .key(SampleSecurity.anaNewKey)]
        case "notifications": [.notifications]
        case "filters": [.filters]
        case "new-filter": [.filters, .filter(account, nil)]
        case "spaces": [.spaces]
        case "computers": [.computers]
        case "set-up-computer": [.giveToComputer]
        case "appearance": [.appearance]
        case "focused-inbox": [.appearance, .focusedInbox]
        case "app-icon": [.appearance, .appIcon]
        case "profile-pictures": [.appearance, .profilePictures]
        case "images-in": [.appearance, .imagesIn]
        case "images-from": [.appearance, .imagesFrom]
        case "privacy": [.privacy]
        case "about": [.about]
        default: []
        }
    }
    #endif
}
