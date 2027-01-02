# What Mirador changes

What is different in Mirador for iPhone and iPad from [Nimbra](https://github.com/nimbra-mail/ios), which it is based
on, test version by test version. [CHANGELOG.md](CHANGELOG.md) has everything in the app, in more words.

A change goes under Unreleased as it lands, in words for the people who use the app. `scripts/testflight` puts the
build's name over that section when it uploads one.

## [Unreleased]

## [1.0 (202701020218)] - 2027-01-01

### Fixed

- **Focused and Other keep up by themselves.** New mail a background check finds is in both lists when you open Mirador.
  Focused no longer waits for every account to answer, and Other no longer starts to load only when you switch to it.

## [1.0 (202612311951)] - 2026-12-31

### New

- **Set up a computer from your iPhone or iPad.** The new computer shows a code, you scan it under Settings › Set up a
  computer, and the accounts you pick arrive there signed in, over your own network and encrypted.

## [1.0 (202612311455)] - 2026-12-31

The first test version of Mirador for iPhone and iPad. It has everything in Nimbra for iOS, and:

### New

- **A calendar beside your mail**, on iPhone and iPad. Month, days and agenda, with events, guests, reminders and
  invitations answered where you read them. Microsoft 365, Google (with an app password), iCloud, Fastmail and any other
  CalDAV server, a calendar shared by link, or one kept only on this device.
- **Bring your accounts over from your computer.** Scan the code the desktop app shows, and they arrive signed in, over
  your own network. Accounts you add there later can follow.
- **Focused and Other.** One switch splits every inbox into mail from people and mail about you, and newsletters, offers
  and lists: Settings › Appearance › Focused inbox.
- **A sidebar on iPhone.** Your mailboxes and a slim strip of icons slide out from the left, or keep the bar at the
  bottom: Settings › Appearance › Navigation. On iPad, how much shows through the sidebar is yours to set.
- **Remote images wait until you ask.**
- **Filters that say exactly which mail**, with patterns, exceptions and what mail must not have, made from a message or
  from scratch. They follow a folder you rename.
- **Reply and forward from the list.** Touch and hold a conversation.
- **Folders inside Inbox.** Touch and hold Inbox for New folder inside.
- **Encrypted DNS, and who answers it.** Seven servers, or one of your own.
- **Its own look.** A new icon, a sealed envelope, with 15 more to pick from in Settings › Appearance › App icon.

### Changed

- **Nobody counts.** Nimbra's usage counts and its push server are taken out. New mail comes when iOS lets Mirador look
  for it in the background, and when you open it.
- **Flat colors everywhere**, and label icons in one color or several.
