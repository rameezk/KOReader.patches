# KOReader.patches

[KOReader](https://github.com/koreader/koreader) user patches.

| Patch | What it does |
| --- | --- |
| [`2-profiles-chapter-end.lua`](2-profiles-chapter-end.lua) | Adds an "on chapter end" auto-execute trigger to Profiles |

It also has user style tweaks, in [`styletweaks/`](styletweaks):

| Style tweak | What it does |
| --- | --- |
| [Fix cramped unindented paragraphs](styletweaks/Fix%20cramped%20unindented%20paragraphs.css) | Spaces and indents paragraphs in books that mark them up as `<div>` instead of `<p>` |

## Installing a patch

1. Create a `patches` folder inside your KOReader folder (for example `koreader/patches/` on a
   Kobo) if it does not exist.
2. Copy the patch's `.lua` file into that folder.
3. Restart KOReader.
4. Check that it loaded under **Tools → More tools → Patch management**.

The [App Store plugin](https://github.com/omer-faruq/appstore.koplugin) can also install these
patches on the device. It finds repos tagged `koreader-user-patch`.

The [KOReader user patches wiki](https://github.com/koreader/koreader/wiki/User-patches) covers
user patches in general.

## 2-profiles-chapter-end.lua

Adds an **on chapter end** trigger to the Profiles plugin. A profile bound to it runs when you
finish a chapter, so the action is up to you: a Terminal command, sleep, a full refresh, a sync,
night mode, and so on.

It works in reflowable documents (EPUB, FB2, ...) and paged ones (PDF, CBZ, DjVu), in page mode
and continuous scroll mode.

### Requirements

- KOReader **v2026.07** or newer, for
  [Profiles external auto-exec triggers (#15329)](https://github.com/koreader/koreader/pull/15329).
  On older versions the patch logs a warning and does nothing.
- The Profiles plugin enabled.

### Binding a profile

1. Open **Tools → Profiles** and create or pick a profile.
2. Add actions under **Edit actions**.
3. In the profile's **Auto-execute** menu, tick **on chapter end**. It has a tools icon because it
   comes from a patch.

The menu entry also shows in the file browser, but the trigger only fires while you are reading.

### When it fires

It fires once each time a forward page turn takes you out of a chapter. It does not fire:

- when you open a book
- on backward page turns
- on jumps: table of contents, links, footnotes, bookmarks, search results, go to page, skip to
  next chapter, and back or forward in the location history
- after changing font size, margins, rotation or anything else that repaginates the book
- at the end of the last chapter (use KOReader's end of document action for that)
- in books without a table of contents
- for chapters shorter than `MIN_CHAPTER_PAGES`
- twice for the same chapter end while the book is open

An EPUB with no table of contents but several internal files gets a table of contents built from
those files. Those entries count as chapters.

### Wi-Fi

The trigger makes sure Wi-Fi is connected before firing, so actions like syncing work. It always
waits until the first page of the new chapter is on screen.

- If Wi-Fi is connected, it fires straight away and leaves Wi-Fi on.
- If Wi-Fi is off, it turns Wi-Fi on without asking, fires once connected, and turns Wi-Fi off
  `WIFI_GRACE_SECONDS` after the last chapter end. Chapter ends inside that window keep Wi-Fi on.
- On Kobo, Kindle and Cervantes it connects in the background and you can keep reading. It only
  joins networks the device already knows. On other devices KOReader shows "Connecting to
  Wi-Fi…" and blocks page turns until it connects.
- If it cannot connect, it skips the profile and turns Wi-Fi off again. It gives up after
  `WIFI_TIMEOUT_SECONDS`, or sooner on Kobo and Cervantes once the device stops trying to join a
  known network (about 15 seconds).
- After a failed connection it does not try again for `WIFI_RETRY_SECONDS`, so chapter ends away
  from known networks do not keep switching Wi-Fi on. Chapter ends in that time are skipped
  unless Wi-Fi is already connected. Connecting to Wi-Fi yourself ends the wait early.
- If you turn Wi-Fi off yourself, it does not turn it off again later.
- On devices where KOReader cannot switch Wi-Fi (such as Android), it fires straight away.

If the device goes to sleep while the trigger is waiting for Wi-Fi:

- On Kobo and Cervantes it stays awake behind the sleep screen until it connects, runs the
  profile, waits `SLEEP_SYNC_SECONDS`, turns Wi-Fi off and sleeps. If it cannot connect it skips
  the profile and sleeps. Waking the device in the meantime carries on as if it never slept.
- On other devices the pending trigger is dropped.

Set `ENSURE_WIFI = false` to leave Wi-Fi alone.

### Settings

Edit the constants at the top of the file:

| Constant | Default | Meaning |
| --- | --- | --- |
| `FIRE_MODE` | `"leave"` | `"leave"` fires on the page turn into the next chapter. `"arrive"` fires on reaching a chapter's last page |
| `TOC_DEPTH` | `1` | Deepest table of contents level that counts as a chapter. `nil` counts every level |
| `MIN_CHAPTER_PAGES` | `3` | Chapters shorter than this never fire, which skips covers, dedications and other short sections |
| `MAX_STEP` | `2` | Largest forward step in pages that counts as a page turn. `2` covers two-page mode |
| `ENSURE_WIFI` | `true` | Connect to Wi-Fi before firing |
| `WIFI_TIMEOUT_SECONDS` | `30` | How long to wait for a connection |
| `WIFI_GRACE_SECONDS` | `30` | How long Wi-Fi stays on after firing before it is turned off |
| `WIFI_RETRY_SECONDS` | `600` | How long to wait after a failed connection before trying again |
| `SLEEP_SYNC_SECONDS` | `10` | How long the profile's actions get to run before the device goes back to sleep |

### Companion patch

If a dialog is open when the trigger fires, profile actions that only reach the topmost screen
can be lost.
[`2-sendevent-broadcast-fallback.lua`](https://github.com/dani84bs/danis-koreader-patches/blob/main/2-sendevent-broadcast-fallback.lua)
from [dani84bs/danis-koreader-patches](https://github.com/dani84bs/danis-koreader-patches) fixes
that. This patch works without it.

### Troubleshooting

In the file browser, turn on **Tools → More tools → Developer options → Enable debug logging** and
restart KOReader. Lines starting with `ChapterEnd:` in `crash.log` show each fire, with the page
numbers and the chapter titles on both sides of the boundary.

## Style tweaks

KOReader lists each `.css` file in `koreader/styletweaks/` under **Style tweaks → User style
tweaks**, named after the file. Copy a file there and restart KOReader. Then turn the tweak on for
one book by tapping it, or for all books by long-pressing it.

### Fix cramped unindented paragraphs

Some EPUBs mark up paragraphs as `<div>` instead of `<p>`, so the built-in paragraph tweaks miss
them and the text runs together with no spacing or indent. This tweak gives every `<div>` a 1em
first-line indent and a 0.5em gap below. It affects every `<div>`, including title pages and
image wrappers, so turn it on only for the books that need it.

## License

[AGPL-3.0](LICENSE), the same as KOReader.
