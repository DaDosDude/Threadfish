<img src="icons/172x172/harbour-threadfish.png" alt="" width="96">

# Threadfish

Native Sailfish OS app for [Lemmy](https://join-lemmy.org) and [PieFed](https://join.piefed.social). It talks straight
to your own server, with several accounts side by side, and nothing in between: no tracking, no extra services.

Works with Lemmy 0.19, Lemmy 1.x and PieFed. The server type is found by itself.

## Install

Sailfish OS 5.1 or later, on a 64-bit phone (aarch64).

**With [Harpoon](https://github.com/JuhaniLehtimaeki/Harpoon)** (installs it and keeps it up to date): add
`https://github.com/DaDosDude/Threadfish`, or scan this code with **Scan QR code**:

<img src="artwork/add-to-harpoon.png" alt="QR code that adds Threadfish to Harpoon" width="180">

**By hand:** download `harbour-threadfish-<version>.aarch64.rpm` from the
[latest release](https://github.com/DaDosDude/Threadfish/releases/latest) and open it.

## What it does

**Reading**
- Five ways to see a feed: small, medium and full cards, a compact list, or full-screen slides
- Link pictures shown large with the site under them; a sort of their own for All, Local, Subscribed and communities
- Vote, save and more right under every card; tap a comment for its buttons, long press to hide it
- Galleries you swipe through in the feed, GIFs (also in comments, a setting), and videos that play in the app
- Image viewer with zoom; save or share a picture
- Comments with coloured depth lines, a long press to hide a thread, and a button to jump to the next thread
- Posts you opened come back instantly and where you left them; Refresh loads them fresh
- The comments of cross-posts together under one post, and new comments highlighted when you come back to a thread
- Keyword and community filters, hide read posts, NSFW hidden until you tap
- The last feed opens at once, also offline

**Taking part**
- Post with pictures, comment, vote, save, crosspost, report; edit and delete your own
- Markdown editor with preview, pictures in the text, lists, tables, spoilers and code blocks with a copy button
- Inbox with replies, mentions and messages
- Browse, search, subscribe to and block communities and people

**Notifications**
- For all your accounts: replies, mentions and messages, and for moderators and admins new reports and registrations
- A tap opens the right account and page
- Optional, off by default: also while Threadfish is closed, with a short check about every 15 minutes
- The cover shows how many are waiting, on how many accounts

**PieFed extras**
- Polls, events, flair, reactions, galleries
- Browse topics and feeds, subscribe to feeds, get notified of new posts in a topic
- Get notified about new activity on a post, comment, community or person; follow people
- On an older server, what it doesn't have is simply not there

**Moderators and admins**
- Tools on every post and comment: remove, lock, pin (also to the instance), ban and unban, moderator comments, see who
  voted; on PieFed also mark as NSFW and community ban lists
- Add and remove moderators; on Lemmy also hand over, remove or hide a community, and make admins
- Report queue (also private messages) and mod log
- Registration applications; banned list and purge (Lemmy)

**Accounts**
- Several accounts on different servers, switched with a tap; or look around without one
- Two-factor login on Lemmy
- Profile, account settings and block lists, changed on the server itself

## Privacy

- Threadfish connects to the servers you log in to or browse, and to wherever the pictures and videos in posts are hosted.
- Web links open in the browser, or on a private page in the app that keeps nothing (a setting).
- Videos from sites such as Streamable, Vimeo or PeerTube open in the browser. Playing them in the app is a setting, off by
  default, because the app then contacts those sites; with it on, it also asks them for the picture of a video post that
  came without one (YouTube's needs no request).
- Logins are stored encrypted on your phone, in Threadfish's own space, never as readable text. The key is on the phone as
  well, so someone with full access to its files could still get at them. Use a screen lock, and log out on the website
  if you lose your phone.

## Build

With the Sailfish SDK:

```sh
mkdir -p build && cd build
sfdk config --session target=SailfishOS-5.1.0.11-aarch64
sfdk build ..
```

`scripts/build-rpms.sh` builds the release package into `dist/`.

| | |
|---|---|
| `src/` | Networking, the three server APIs brought to one shape, logins, Markdown, notifications |
| `qml/` | The interface (Sailfish Silica) |
| `systemd/` | The timer for the optional check while the app is closed |

## Licence

Threadfish is free software under the [GNU GPL, version 3](LICENSE).

Included: [md4c](https://github.com/mity/md4c) (MIT, `3rdparty/md4c/LICENSE.md`) and the emoji pictures of
[Noto Emoji](https://github.com/googlefonts/noto-emoji) by Google (`emoji/LICENSE`).
