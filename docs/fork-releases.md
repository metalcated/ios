# Test versions of Mirador for iPhone and iPad

How a build gets to the people who test it, through Apple's TestFlight. Nothing here puts Mirador on the App Store:
that is a step of its own in App Store Connect, with the texts in [app-store.md](app-store.md).

```sh
scripts/testflight --dry-run   # archives the app and checks it, and uploads nothing
scripts/testflight             # signs it for the App Store and uploads it to TestFlight
```

Only the testers invited in App Store Connect get a build. Each upload is tagged `testflight-<version>-<build>`, so a
tester finds the source of what they have. No release is made on GitHub.

Notes go under Unreleased in [CHANGELOG-FORK.md](../CHANGELOG-FORK.md) as changes land, and the upload puts the build's
name over them. The version is `project.yml`'s, or the one given; the build number is the minute the build was made.

## One-time setup

1. **Sign-in and signing** on the Mac: `Config/OAuth.xcconfig` ([development.md](development.md), "Sign-in"). The team
   and the app's id are in `Config/Shared.xcconfig`.
2. **An Apple account that may upload.** The script uses the one in Xcode's settings (Xcode › Settings › Apple
   Accounts), which needs the role Account Holder, Admin or App Manager. With `--api-key` it uses an App Store Connect
   key instead: `MIRADOR_NOTARY_KEY`, `MIRADOR_NOTARY_KEY_ID` and `MIRADOR_NOTARY_ISSUER` in
   `~/.config/mirador/release.env`, the same names that notarize the Mac app (`docs/fork-releases.md` in
   [mirador-desktop](https://github.com/metalcated/mirador-desktop)).
3. **The app's record** in App Store Connect: Mirador Mail, `dev.metalcated.mirador`. It exists.

## Testers

- **Internal**: up to 100 people with a role in App Store Connect. They get a build as soon as Apple has processed it.
- **External**: up to 10,000, by email or with a public link. The first build of a version waits for Apple's beta
  review, which asks for a description, a contact, the privacy policy's address and an account to sign in with.
- A build stops working after 90 days.
- App Store Connect shows whoever runs it each tester's name, device and builds, and what they send with TestFlight's
  feedback. `docs/privacy.md` in mirador-desktop says so.

## What App Store Connect asks

- **Encryption.** The app brings its own standard encryption (TLS, SQLCipher, OpenPGP and S/MIME) beside Apple's. Each
  build gets the question until `ITSAppUsesNonExemptEncryption` is in `Mirador/Info.plist`. It is left out, because the
  answer is a legal declaration by whoever owns the App Store Connect account. For an app with standard encryption of
  its own Apple asks for one document, France's declaration, and only to have the app on the App Store in France
  ([Apple's table](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/)).
- **Privacy.** `PrivacyInfo.xcprivacy`, in the app and in its extension, says which of Apple's listed APIs are used and
  why. The engine is linked into both, so a new engine that uses another one adds a line. Mirador has no telemetry and
  no push server, and `scripts/testflight` stops a build that names one.

## The license

Mirador is a modified version of Nimbra, under the GPL with [an exception for app stores](../APP_STORE_EXCEPTION.md).
A build says so in Settings › About, with the credit and where its source is. Keep both.
