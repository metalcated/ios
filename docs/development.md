# Developing Mirador for iOS

How to build and run the app, sign in with Google and Microsoft in your own build, work on the engine beside it, and where the code lives. [Architecture](architecture.md) explains the layers, and [CONTRIBUTING.md](../CONTRIBUTING.md) what a good change looks like.

- [Getting started](#getting-started)
- [Sign-in](#sign-in)
- [Signing it yourself](#signing-it-yourself)
- [Working on the engine](#working-on-the-engine)
- [Tests](#tests)
- [Layout](#layout)

## Getting started

Requirements: a Mac with Xcode 26 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen
open Mirador.xcodeproj
```

Run the `Mirador` scheme on an iOS 26 simulator. To sign in with Google or Microsoft, fill in the OAuth client ids first (see [Sign-in](#sign-in)); another address works without them. In a debug build the launch argument `-SignedIn YES` starts on built-in sample mail instead (for screenshots), and `-Present add-account` or `-Present other-address` opens that sheet at launch. `-Present computer` opens Scan code from computer: `-ScanCode <text>` stands in for the camera, which the simulator lacks (the text of the code a computer shows), and `-ScanDemo number` (or `failed`, `review`, `new`, `added`, `paired`) shows a step. `-Present settings -SettingsScreen set-up-computer` opens Set up a computer, the other way round, with `-ScanCode` as well and `-HandoverDemo asking` (or `nothing-new`, `sent`, `lost`, `failed`). `-Present settings -SettingsScreen profile-pictures` (or `account`, `privacy`, and the others in `SettingsRoute.atLaunch`) opens a screen of Settings, `-AccountPicture chosen` gives the work account a chosen picture, and `-Present search -SearchQuery mi` opens Search with People. `-AppleContacts on|limited|denied|failed` sets the demo's Apple Contacts (off by default). `-SampleSpaces YES` adds a third sample account and the Mac's three sample Spaces (Work, Personal, Side project), Work shown. `-Templates none` starts with no mail template, in place of the five sample ones. `-Gatekeeper YES` turns Gatekeeper on for the work account, with four people waiting. `-FocusedInbox YES` splits the inboxes into Focused and Other, with two senders put in one of them. `-PhoneNavigation sidebar` (or `slim-sidebar`, `bottom-bar`) starts an iPhone with that choice of Settings › Appearance › Navigation, and `-ShowSidebar YES` with its sidebar out.

Run `xcodegen` again after adding, moving or removing files: `Mirador.xcodeproj` is generated from `project.yml` and not committed.

The mail engine, [mirador-core](https://github.com/metalcated/mirador-core), is a Swift package that Xcode resolves from its GitHub release (pinned in `project.yml`), with the engine prebuilt as `MiradorFFI.xcframework`: no Rust needed. To change the engine and the app together, see [Working on the engine](#working-on-the-engine).

## Sign-in

Google and Microsoft sign in on their own pages (OAuth with PKCE, in the system's sign-in sheet), with the app's own client ids. They are public (an iOS client has no secret) but not in the repo: copy the example and fill it in.

```sh
cp Config/OAuth.example.xcconfig Config/OAuth.xcconfig   # gitignored
```

- **Google**: Google Cloud console › APIs & Services › Credentials › an **iOS** OAuth client for the bundle id `dev.metalcated.mirador`. Set `GOOGLE_IOS_CLIENT_ID` to its Client ID and `GOOGLE_REVERSED_CLIENT_ID` to its iOS URL scheme (the id reversed, `com.googleusercontent.apps.…`).
- **Microsoft**: Azure portal › App registrations › Mirador › Authentication › add the mobile redirect URI `msauth.dev.metalcated.mirador://auth`. Set `MICROSOFT_CLIENT_ID` to the Application (client) ID.

Run `xcodegen` and build again after changing it. A value left empty (or a build without the file) keeps that button, which then says sign-in isn't set up in this build. The sign-in sheet is ephemeral: it neither reads nor leaves the browser's cookies, so each account is the one you sign in to on the page.

## Push

Mirador has no push server: `MIRADOR_PUSH_SERVER` and `MIRADOR_GMAIL_TOPIC` in `Config/Push.xcconfig` are empty, the app registers nothing anywhere, and new mail comes with the background refresh. They used to name Nimbra's server (`push.nimbra.me`) and a Gmail topic: Mirador removed both, and `PushTests/theBuildHasNoPushServer` keeps them out.

The code for push is Nimbra's and stays in the app, unused ([push](https://github.com/nimbra-mail/push) is Nimbra's; the engine's side is `docs/push.md` in mirador-core). What follows describes a build that has one. The app and its Notification Service Extension (`NotificationService/`, `dev.metalcated.mirador.NotificationService`) are signed for team `77Y6MT9465` with automatic signing; both need the App Group `group.dev.metalcated.mirador` and the Keychain group `$(AppIdentifierPrefix)dev.metalcated.mirador`, and the app the Push Notifications capability (`aps-environment`, development; an App Store export makes it production).

- **Microsoft** accounts are pushed as an alert the extension fills in with the message (`PushPeek.peekGraph`), with nothing to set up.
- **Gmail** accounts use the server's Pub/Sub topic from `Config/Push.xcconfig` (`MIRADOR_GMAIL_TOPIC`, `projects/<project id>/topics/gmail-push`: it is not a secret). Empty, Gmail stays on the background refresh. A Gmail push is silent: it wakes the app, which checks as the background refresh does.
- A sign-in made before Mirador asked for push answers `needsConsent` and stays on the background refresh until it is signed in again.

The simulator gets a sandbox token on Apple silicon; a device build needs the provisioning profile Xcode makes for the capabilities above.

## Signing it yourself

`dev.metalcated.mirador` and its App Group belong to Mirador's team, so to run the app on your own iPhone or iPad it needs a team and a bundle id of your own. Both are build settings (`Config/Shared.xcconfig`) that a gitignored file replaces:

```sh
cp Config/Local.example.xcconfig Config/Local.xcconfig   # DEVELOPMENT_TEAM and MIRADOR_BUNDLE_ID
```

Everything named after the bundle id follows it: the App Group (`group.<bundle id>`), the Keychain group, the Notification Service Extension and Microsoft's redirect. `scripts/serve-ipa.sh` is not for such a build: it exports for Mirador's team.

- **Sign-in** needs your own registrations: in Azure the redirect `msauth.<bundle id>://auth` (Authentication › Add a platform › iOS / macOS asks for the bundle id), in Google Cloud an iOS client for that bundle id. Both ids go in `Config/OAuth.xcconfig` as above.
- **Push** is off, as in every build of Mirador ([Push](#push)): new mail comes with the background refresh.
- Another bundle id is another app to iOS: it has its own accounts and mail, beside Mirador from the App Store.

## Working on the engine

To build the app against your own copy of [mirador-core](https://github.com/metalcated/mirador-core) instead of the release, clone it next to this repo, build its XCFramework (this needs Rust, through rustup) and switch to it:

```sh
git clone https://github.com/metalcated/mirador-core ../core
../core/scripts/build-ios-core.sh   # again after every change to the engine
scripts/local-core.sh on            # MiradorCore from ../core
scripts/local-core.sh status        # which one Mirador.xcodeproj uses
scripts/local-core.sh off           # back to the release
```

`on` writes a gitignored `project.local.yml` that includes `project.yml` and replaces the MiradorCore package with `../core`, then generates the project from it; `project.yml` stays as it is. XcodeGen has no optional include, so while it is on, regenerate with `xcodegen --spec project.local.yml` (or run `on` again): a plain `xcodegen` goes back to the release. To take up a new engine release, change `exactVersion` in `project.yml` and run `xcodegen`.

## Tests

```sh
xcodebuild -project Mirador.xcodeproj -scheme Mirador \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

The tests (Swift Testing) are in `MiradorTests`: the app model on a fake engine (listing, paging, actions, offline and signed-out states, sign-in), IMAP setup, error mapping, the OAuth config, the Keychain store (in the simulator), MX records, and the engine's offline calls.

## Layout

- `project.yml`: the XcodeGen spec (target, iOS 26, Swift 6, build settings)
- `Mirador/App/`: the app entry, the root view (Welcome or the tabs) and the tab bar
- `Mirador/Features/`: one folder per screen (Welcome, Add account and IMAP setup, Inbox, Thread, Compose, Snooze, Mailboxes, Inbox zero, Search)
- `Mirador/Engine/`: the engine's host (its threads, folders, DNS resolver, OAuth config and errors)
- `Mirador/Background/`: notifications, the background refresh and push (the device, each account's registration, nothing shown twice)
- `NotificationService/`: the Notification Service Extension that fills in a Microsoft push's notification
- `Shared/`: what the app and the extension share (the Keychain store, the push snapshot, the notification ledger and ids, a push's payload and words)
- `Mirador/Model/`: the app state (`AppModel` and its areas), threads, messages, people, accounts, and the sample mail with its engine
- `Config/`: the build's xcconfig, push's server and Gmail topic (`Push.xcconfig`), the OAuth client ids (`OAuth.xcconfig`, gitignored) and a team and bundle id of your own (`Local.xcconfig`, gitignored)
- `docs/architecture.md`: the layers, and where a feature plugs in (see [Architecture](architecture.md))
- `Mirador/Design/`: text styles, icons, avatars, label pills, grouped cards and buttons
- `Mirador/Resources/`: the asset catalog (colors, icons), fonts, the app icon (`AppIcon.icon`, the same Icon Composer file as the Mac app), the other icons Settings › Appearance › App icon offers (`AlternateAppIcons` in the asset catalog, with their pictures in `AppIcons`; icon sets, because Xcode turns each Icon Composer file into 4 MB of pictures; all made by the desktop's `scripts/app-icons.py --ios`; `project.yml` and `AppIcon` name them) and the string catalog
- `MiradorTests/`: unit tests
