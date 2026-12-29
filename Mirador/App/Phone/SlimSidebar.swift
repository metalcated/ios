import SwiftUI

/// The phone's slim sidebar, as the Mac's: the button that slides out the mailboxes, the
/// accounts of the Space shown (every one's inbox, then each one's face, with a dot while it
/// holds unread mail, then + to add one), mail and the calendar, and Settings at its foot.
/// Held, each says its name.
struct SlimSidebar: View {
    let showsCalendar: Bool
    let isSidebarOut: Bool
    let toggleSidebar: () -> Void
    /// All inboxes (nil) or an account.
    let pick: (Account.ID?) -> Void
    let showMail: () -> Void
    let showCalendar: () -> Void
    let showSettings: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.layoutDirection) private var direction
    /// The button held, and where its middle is.
    @State private var named: (name: Text, y: CGFloat)?

    /// How wide it is, with the line at its side.
    static let width: CGFloat = 56
    /// Each button, as large as a finger needs.
    static let item: CGFloat = 44
    /// Where its buttons say they are.
    nonisolated static let space = "SlimSidebar"
    /// Its corner at the page's side.
    private static let corner: CGFloat = 20
    /// Between one button and the next.
    private static let gap: CGFloat = 2
    /// Around the accounts in the group they share.
    private static let groupPadding: CGFloat = 2
    /// Between the accounts and what is under them.
    private static let groupGap: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            // Level with the lists' own bars.
            SlimSidebarButton(name: Text(isSidebarOut ? "Hide sidebar" : "Show sidebar"), named: $named, action: toggleSidebar) {
                Icon(.sidebar, size: FloatingChrome.glyphSize)
                    .foregroundStyle(isSidebarOut ? Color.accent : .textPrimary)
            }
            accounts
                .padding(.top, 10)
                // The room there is, before the space under them.
                .layoutPriority(1)
            VStack(spacing: Self.gap) {
                part(.mail, Text("Mail"), isShown: !showsCalendar, action: showMail)
                part(.calendar, Text("Calendar"), isShown: showsCalendar, action: showCalendar)
            }
            .padding(.top, Self.groupGap)
            Spacer(minLength: 8)
            SlimSidebarButton(name: Text("Settings"), named: $named, action: showSettings) {
                Icon(.settings, size: 22).foregroundStyle(Color.textPrimary)
            }
        }
        .padding(.bottom, 8)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        // Its icons keep their circles.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Under the status bar, whose clock its edge would cross; the lines at the screen's own
        // edges are past them.
        .background {
            UnevenRoundedRectangle(topTrailingRadius: Self.corner)
                .fill(Color.bgSidebar)
                .strokeBorder(Color.borderSubtle)
                .padding(.leading, -2)
                .padding(.bottom, -2)
                .ignoresSafeArea(edges: [.leading, .bottom])
        }
        .coordinateSpace(.named(Self.space))
        .overlay(alignment: .topLeading) { name }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Slim sidebar"))
    }

    // MARK: Accounts

    /// In their group, scrolling where the screen is too short for them all; + stays under them.
    private var accounts: some View {
        VStack(spacing: Self.gap) {
            if !app.spaceAccounts.isEmpty {
                ViewThatFits(in: .vertical) {
                    faces
                    ScrollView { faces }
                        .scrollIndicators(.hidden)
                        .clipShape(.rect(cornerRadius: Self.item / 2))
                }
            }
            SlimSidebarButton(name: Text("Add account"), named: $named) {
                app.addingAccount = .providers
            } content: {
                Icon(.plus, size: FloatingChrome.glyphSize).foregroundStyle(Color.textSecondary)
            }
        }
        .padding(Self.groupPadding)
        .background(Color.surfaceHover, in: .rect(cornerRadius: Self.item / 2 + Self.groupPadding))
    }

    private var faces: some View {
        let accounts = app.spaceAccounts
        let showsEvery = accounts.count > 1 && app.showsEveryAccount
        return VStack(spacing: Self.gap) {
            if accounts.count > 1 {
                let isOn = showsEvery && !showsCalendar
                SlimSidebarButton(name: Text("All inboxes"), isSelected: isOn, unread: app.allInboxesUnread, named: $named) {
                    pick(nil)
                } content: {
                    Icon(.inbox, size: 22).foregroundStyle(isOn ? Color.accent : .textPrimary)
                }
            }
            ForEach(accounts) { account in
                SlimSidebarButton(
                    name: Text(verbatim: account.nickname.isEmpty ? account.email : account.nickname),
                    // Not under every account's mailboxes, nor over the calendar.
                    isSelected: !showsEvery && !showsCalendar && account.id == app.accountID,
                    unread: app.inboxUnread(account.id), named: $named
                ) {
                    pick(account.id)
                } content: {
                    AccountAvatar(account: account, size: 30, initialsSize: 11)
                }
                .environment(\.accountTint, account.tint)
            }
        }
    }

    /// Mail or the calendar, lit while it is what shows.
    private func part(_ icon: MiradorIcon, _ name: Text, isShown: Bool, action: @escaping () -> Void) -> some View {
        SlimSidebarButton(name: name, isSelected: isShown, named: $named, action: action) {
            Icon(icon, size: 22).foregroundStyle(isShown ? Color.accent : .textPrimary)
        }
    }

    // MARK: Names

    /// Beside the button held, over the page.
    @ViewBuilder
    private var name: some View {
        if let named {
            named.name
                .miradorText(.footnote)
                .foregroundStyle(Color.bgList)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.textPrimary, in: .rect(cornerRadius: 8))
                .frame(height: 0)
                .offset(x: (Self.width + 6) * (direction == .rightToLeft ? -1 : 1), y: named.y)
                .allowsHitTesting(false)
                // The button says it.
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }
}

/// A round button of the slim sidebar: lit while what it opens is shown (nil where it opens
/// nothing that stays), in the account's colour (`accountTint`) when it has one. Its name shows
/// while it is held, and is what VoiceOver says, with how many are unread.
struct SlimSidebarButton<Content: View>: View {
    let name: Text
    var isSelected: Bool?
    var unread = 0
    @Binding var named: (name: Text, y: CGFloat)?
    let action: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.accountTint) private var tint
    @Environment(\.colorScheme) private var scheme
    /// Its middle in the slim sidebar.
    @State private var y: CGFloat = 0
    /// Held long enough for its name: lifting the finger then opens nothing.
    @State private var isHeld = false
    @GestureState private var isPressed = false

    var body: some View {
        Button {
            if !isHeld { action() }
        } label: {
            content
                .frame(width: SlimSidebar.item, height: SlimSidebar.item)
                .background { if isSelected == true { Circle().fill(Color.selected(tint: tint, in: scheme)) } }
                .overlay {
                    // Over the face's shoulder, and at the same place on a glyph.
                    if unread > 0 { SpaceUnreadDot(color: .accent, size: 8).offset(x: 11, y: -11) }
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(SlimSidebar.space)).midY } action: { y = $0 }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .updating($isPressed) { value, isPressed, _ in
                    if case .second = value { isPressed = true }
                }
        )
        .onChange(of: isPressed) { _, pressed in
            if pressed {
                isHeld = true
                withAnimation(.smooth(duration: 0.15)) { named = (name, y) }
            } else {
                withAnimation(.smooth(duration: 0.15)) { named = nil }
                // After the button has heard of the same finger.
                Task { isHeld = false }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(unread > 0 ? Text("\(name), \(unread) unread") : name)
        .accessibilityAddTraits(isSelected == true ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
        .accessibilityShowsLargeContentViewer { name }
    }
}
