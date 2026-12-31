# App Store listing

What is in App Store Connect for **Mirador Mail** (iOS App Version 1.0), as a draft since 2026-12-31. English (U.S.).
Change both together.

The pictures are drawn by `scripts/store-images` in
[mirador-desktop](https://github.com/metalcated/mirador-desktop/tree/main/scripts/store-images), at the sizes the
store asks for and without an alpha channel (App Store Connect rejects images with one). Its README says how the
screens are taken: from the app in the simulator, on the built-in sample mail. The names below are the files it
writes, under `apple/`.

## Header and Search Results

**Header asset** (3840 × 1646): `artwork/header-iphone-3840x1646.png`. Three iPhones (a thread in light, the Inbox
in light and dark, the calendar in dark) come out of the open envelope, the middle one centered so narrow crops
keep it.

**Search Results asset** (3840 × 2560): `artwork/search-iphone-3840x2560.png`. The headline and the same three
iPhones. Optional: without it, search shows the first screenshots.

**Promotional text** (170 max, can change without a review):

> Your mail and your calendar in one calm app. Focused and Other, rules made from any email, snooze and reminders, and your mail kept on your device. Open source.

## App Information

| Field              | Value                          |
| ------------------ | ------------------------------ |
| Name (30)          | Mirador Mail                    |
| Subtitle (30)      | Email can do better.           |
| Primary category   | Productivity                   |
| Secondary category | Business                       |
| Price              | Free                           |
| Copyright          | 2026 metalcated.dev            |
| Marketing URL      | https://metalcated.dev/mirador |
| Support URL        | https://github.com/metalcated/mirador-desktop |
| Privacy Policy URL | https://metalcated.dev/mirador/privacy |

**Keywords** (100 max, commas, no spaces; the name's words are indexed already; no other company's names, which
Apple's guideline 2.3.7 turns down):

```
email,mail app,calendar,inbox,imap,caldav,snooze,reminders,rules,newsletters,private,open source
```

## Description (4000 max)

```
Email can do better.

Mirador puts your mail and your calendar in one app. It talks straight to your mail provider and keeps your mail on your iPhone or iPad.

ALL YOUR ACCOUNTS
Outlook.com and Microsoft 365 sign in on Microsoft's own page. Gmail uses an app password you make in your Google account. iCloud, Fastmail, Yahoo and other addresses work with their mail servers, found for you or typed in. See one account, or all of them in All inboxes.

FOCUSED AND OTHER
Mail from people and mail about you in one list, newsletters and offers in the other. One switch turns it on, and you decide who goes where.

MAIL AND CALENDAR
Month, days or agenda, with invitations answered where you read them. Works with Microsoft 365, Google, iCloud, Fastmail and other CalDAV calendars.

A RULE FROM ANY EMAIL
Touch and hold a message to make a rule from it: move it, label it, star it, mark it as read or skip the inbox. You see how much mail it catches before you save it.

SNOOZE AND REMINDERS
Put a conversation away until later today, tomorrow or any time you pick. Or be reminded only if nobody replies.

WRITING
Templates for what you write often, signatures for each account, Undo after Send, and Send later.

ACCOUNTS FROM YOUR COMPUTER
If you use Mirador on a computer, scan its code and your accounts come over, across your own network.

PRIVATE BY DEFAULT
There is no Mirador account, no ads and no usage counts, and no server of ours reads or passes on your mail. Your mail is kept encrypted on your device. Remote images wait until you ask for them. Mirador looks for new mail in the background, so an alert can come a little later than the mail.

MAKE IT YOURS
Color themes in light and dark, a choice of app icons, and a sidebar or a bottom bar. On iPad, lists and conversations sit side by side. Mirador speaks 25 languages.

OPEN SOURCE
Mirador is licensed under the GPL. Its source is at github.com/metalcated/mirador-ios.

© 2026 metalcated.dev
Based on Nimbra, © 2026 Luan Gjokaj.
```

## What's New in This Version (version 1.0)

```
Mirador for iPhone and iPad.
```

## Screenshots

Upload in this order. App Store Connect asks for **iPhone with Dynamic Island (medium display)**,
6.3″: 1206 × 2622 (`iphone-6.3-inch/`); it rejects the 6.9″ size there. The 6.9″ set (1320 × 2868,
`iphone-6.9-inch/`) is kept for a large-display slot. iPad 13″ is 2752 × 2064, on its side (`ipad-13-inch/`).
Each picture shows its screen in light and in dark, cut on a slant; the last is dark alone.

| #   | iPhone                | iPad 13″        | Headline                         |
| --- | --------------------- | --------------- | -------------------------------- |
| 1   | Inbox                 | Inbox           | Email can do *better.*           |
| 2   | Calendar, month       | Calendar, month | Mail and *calendar* in one app.  |
| 3   | Sidebar               |                 | All your *accounts.*             |
| 4   | Thread                |                 | The whole *conversation.*        |
| 5   | New filter            |                 | Make a *rule* from any email.    |
| 6   | Settings › Appearance |                 | Pick your *colors.*              |
| 7   | Inbox, dark           | Inbox, dark (3) | *Dark* mode, of course.          |

## App Privacy (the nutrition label)

From the [privacy policy](https://metalcated.dev/mirador/privacy): **Data Not Collected**. Mail, contacts and
sign-ins stay on the device, and Mirador has no telemetry and no push server.

That holds only for a build with `MIRADOR_PUSH_SERVER` empty, as it is in `Config/Push.xcconfig`: check it in the
build before submitting. The usage counts were removed from the code. If Mirador ever gets a push server or
counts anything, the policy and this answer change first.

## App Review

- **Sign-in:** reviewers need a working account. Give a test Gmail or IMAP account in App Review
  Information (never a real one). **Not filled in yet**, like the contact's name, phone and email.
- **Notes:** say the app is an email client, mail stays on the device, and new mail comes with the
  background refresh, so an alert can be a little later than the mail.
- **Encryption:** not exempt. The engine brings its own standard encryption instead of the
  system's (rustls on aws-lc-rs with ML-KEM for TLS, SQLCipher for the store, ChaCha20-Poly1305),
  so `ITSAppUsesNonExemptEncryption` is `YES` and each build gets App Store Connect's export
  compliance questions: standard algorithms, mass market, no proprietary ones. France asks for an
  ANSSI declaration, uploaded under App Encryption Documentation; until one is filed, leave France
  out of availability. The US may want a yearly self-classification report to BIS (due in
  February) unless the public open source exempts it: confirm before the first February.

## Before the first public version

Filled in and saved: the texts, the pictures, the categories, the privacy policy and **Data Not Collected** (press
**Publish** there when it is time). The release is set to **Automatically release this version**: once Apple approves
a version that was sent for review, it goes out by itself. Sending one for review is metalcated's own step.

Still to do: pick the build, the review contact and test account, Content Rights, Age Ratings, the price, and the
countries (without France, see Encryption).
