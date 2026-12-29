import MiradorCore
import SwiftUI

/// 08 · Settings · Appearance: the theme (this iPhone's, light or dark, for the whole app)
/// and its colours, those of labels' icons, how see-through the sidebar is (where there is one),
/// the app's icon, what Inbox zero shows (the sun and the moon, or Classic), what gets around the mailboxes on an
/// iPhone, the layout (the size of mail text, Inbox type, the order of a conversation, the
/// subject's line in a list, account colours, senders' pictures) and how mail is shown: its
/// original formatting, dark emails, remote images, and when a thread counts as read.
struct AppearanceSettingsView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @Environment(\.hasSidebar) private var hasSidebar
    @AppStorage(ThemeColors.key) private var colors = ThemeColors.mirador
    @AppStorage(LabelIcons.key) private var labelIcons = LabelIcons.theme
    @AppStorage(AppIcon.key) private var appIcon = AppIcon.byDefault
    @AppStorage(SidebarLook.transparencyKey) private var sidebarTransparency = SidebarLook.transparencyByDefault
    @AppStorage(InboxType.key) private var inboxType = InboxType.standard
    @AppStorage(ListLook.accountColorsKey) private var accountColors = ListLook.accountColorsByDefault
    @AppStorage(InboxZeroLook.key) private var inboxZero = InboxZeroLook.byDefault
    @Environment(\.offersPhoneNavigation) private var offersPhoneNavigation
    @AppStorage(PhoneNavigation.key) private var phoneNavigation = PhoneNavigation.byDefault
    @AppStorage(PhoneNavigation.accountsKey) private var sidebarAccounts = PhoneNavigation.accountsByDefault

    var body: some View {
        SettingsScreen(title: Text("Appearance")) {
            SectionHeader("THEME")
            SegmentedControl(options: Appearance.allCases, selection: $appearance) { Text($0.label) }
            GroupFootnote("System follows your iPhone.")

            SectionHeader("COLORS")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                ForEach(ThemeColors.allCases) { theme in
                    ThemeTile(colors: theme, sides: sides, isSelected: theme == colors) { colors = theme }
                }
            }
            GroupFootnote("Each comes in light and dark, as Theme picks.")
            GroupCard {
                SettingsMenuRow(
                    title: Text("Label icons"), icon: .tag, divider: false,
                    options: LabelIcons.Shown.allCases, selection: $labelIcons.shown(in: colors)
                ) { $0.label }
            }
            GroupFootnote("Labels each in their own color, or all in the text’s. A color you gave a label stays.")
            // The tabs of an iPhone have no sidebar to change.
            if hasSidebar {
                GroupCard {
                    SettingsToggleRow(title: Text("Sidebar transparency"), icon: .sidebar, divider: false, isOn: $sidebarTransparency)
                    if sidebarTransparency { SidebarOpacityRow() }
                }
                GroupFootnote(sidebarTransparency
                    ? "Lower lets more show through. At 100% the sidebar is exactly your theme’s color."
                    : "Off, the sidebar is exactly your theme’s color.")
            }

            SectionHeader("APP ICON")
            GroupCard {
                NavigationLink(value: SettingsRoute.appIcon) {
                    ListRow(Text("App icon"), icon: .mail, divider: false) {
                        ListRowValue(Text(appIcon.name))
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }

            SectionHeader("INBOX ZERO")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 14) {
                ForEach(InboxZeroLook.allCases) { look in
                    InboxZeroTile(look: look, isSelected: look == inboxZero) { inboxZero = look }
                }
            }

            if offersPhoneNavigation { navigation }

            SectionHeader("LAYOUT")
            GroupCard {
                SettingsMenuRow(
                    title: Text("Mail text size"), icon: .type, divider: false,
                    options: TextSize.allCases, selection: app.preference(\.textSize)
                ) { Text($0.label) }
                SettingsMenuRow(
                    title: Text("Inbox type"), icon: .star,
                    options: InboxType.allCases, selection: $inboxType
                ) { Text($0.label) }
                NavigationLink(value: SettingsRoute.focusedInbox) {
                    ListRow(Text("Focused inbox"), icon: .inbox) {
                        ListRowValue(app.focusedInbox ? Text("On") : Text("Off"))
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                SettingsToggleRow(title: Text("Group messages into conversations"), icon: .mail, isOn: app.preference(\.conversations))
                SettingsToggleRow(title: Text("Newest message first"), icon: .sort, isOn: app.preference(\.newestFirst))
                SettingsToggleRow(title: Text("Subject on its own line"), icon: .list, isOn: app.preference(\.subjectOwnLine))
                // Only a list of several accounts has rows to tell apart.
                if app.accounts.count > 1 {
                    SettingsToggleRow(title: Text("Account colors"), icon: .users, isOn: $accountColors)
                }
                NavigationLink(value: SettingsRoute.profilePictures) {
                    ListRow(Text("Profile Pictures"), icon: .user) {
                        if !app.avatarSources.isEmpty {
                            ListRowValue(app.avatarSources.contains(where: \.enabled) ? Text("On") : Text("Off"))
                        }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
            // The size applies to the text of emails only: the rest of the app follows
            // Dynamic Type.
            GroupFootnote("Text size is for the text of emails.")
            GroupFootnote("Focused inbox splits the inbox in two, and has the choices for what goes where.")
            GroupFootnote("Replies sit together in one row. Off, the list shows each email on its own. Lists and search then need a connection.")

            SectionHeader("READING")
            GroupCard {
                SettingsToggleRow(title: Text("Show original formatting"), icon: .brush, divider: false, isOn: app.preference(\.originalView))
                SettingsToggleRow(title: Text("Darken emails in dark theme"), icon: .moon, isOn: app.preference(\.darkEmails))
                SettingsToggleRow(title: Text("Load remote images"), icon: .image, isOn: app.preference(\.loadImages))
                SettingsToggleRow(title: Text("Show images in reader mode"), icon: .news, isOn: app.preference(\.readerImages))
                SettingsMenuRow(
                    title: Text("Show attachments"), icon: .clip,
                    options: AttachmentsPlace.allCases, selection: app.preference(\.attachmentsPlace)
                ) { Text($0.label) }
                NavigationLink(value: SettingsRoute.imagesIn) {
                    ListRow(Text("Always load images in"), icon: .mail) {
                        if !app.imagesIn.isEmpty {
                            ListRowValue(Text(app.imagesIn.count, format: .number))
                        }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                NavigationLink(value: SettingsRoute.imagesFrom) {
                    ListRow(Text("Always load images from"), icon: .users) {
                        if !app.preferences.imagesFrom.isEmpty {
                            ListRowValue(Text(app.preferences.imagesFrom.count, format: .number))
                        }
                        ListRowChevron()
                    }
                }
                .buttonStyle(.plain)
                SettingsMenuRow(
                    title: Text("Mark as read"), icon: .eye,
                    options: MarkReadChoice.allCases, selection: app.preference(\.markRead)
                ) { Text($0.label) }
            }
            GroupFootnote("Original formatting shows mail as its sender designed it. Images can tell senders you opened their mail; tracking pixels are never loaded. Senders you trust can always load theirs. Turn off images in reader mode for plain reading: an email with images can still show them.")
        }
    }

    /// The slim sidebar, the sidebar alone or the bottom bar, and whether the accounts are in the
    /// sidebar too.
    @ViewBuilder private var navigation: some View {
        SectionHeader("NAVIGATION")
        SegmentedControl(options: PhoneNavigation.allCases, selection: $phoneNavigation) { $0.label }
        GroupFootnote(phoneNavigation.footnote)
        // Only beside the slim sidebar, which has them too.
        if phoneNavigation == .slimSidebar {
            GroupCard {
                SettingsToggleRow(title: Text("Accounts in the sidebar"), icon: .users, divider: false, isOn: $sidebarAccounts)
            }
            GroupFootnote("Off, only the slim sidebar has them.")
        }
    }

    /// The sides each colour tile shows: both while Theme follows the iPhone.
    private var sides: [Bool] {
        switch appearance {
        case .system: [false, true]
        case .light: [false]
        case .dark: [true]
        }
    }
}

private extension PhoneNavigation {
    var label: Text {
        switch self {
        case .slimSidebar: Text("Slim sidebar")
        case .sidebar: Text("Sidebar")
        case .bottomBar: Text("Bottom bar")
        }
    }

    /// What it does, under the choice.
    var footnote: LocalizedStringKey {
        switch self {
        case .slimSidebar: "Your accounts, mail and calendar as icons at the left. The button over them slides out your mailboxes."
        case .sidebar: "The button at the top left slides out your accounts, mailboxes and calendar."
        case .bottomBar: "Your inbox, mailboxes and calendar at the bottom, with a button for new mail beside them."
        }
    }
}

private extension LabelIcons.Shown {
    var label: Text {
        switch self {
        case .multicolor: Text("Multicolor")
        case .oneColor: Text("One color")
        }
    }
}

private extension Binding<LabelIcons> {
    /// How they show in `theme`, picked in the menu.
    func shown(in theme: ThemeColors) -> Binding<LabelIcons.Shown> {
        Binding<LabelIcons.Shown>(
            get: { wrappedValue.shown(in: theme) },
            set: { wrappedValue = .picked($0, in: theme) }
        )
    }
}

/// How much of the theme's colour is over what shows through the sidebar, in percent.
private struct SidebarOpacityRow: View {
    @AppStorage(SidebarLook.opacityKey) private var opacity = SidebarLook.opacityByDefault

    private var percent: Text { Text((Double(opacity) / 100).formatted(.percent.precision(.fractionLength(0)))) }

    var body: some View {
        VStack(spacing: 0) {
            ListRow(Text("Sidebar opacity"), icon: .layers) { ListRowValue(percent).monospacedDigit() }
                .accessibilityHidden(true)
            Slider(
                value: Binding { Double(opacity) } set: { opacity = Int($0.rounded()) },
                in: Double(SidebarLook.opacities.lowerBound) ... Double(SidebarLook.opacities.upperBound)
            ) { Text("Sidebar opacity") }
                .tint(Color.accent)
                .accessibilityValue(percent)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
    }
}
