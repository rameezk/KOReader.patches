# KOReader.patches

My collection of [KOReader](https://github.com/koreader/koreader) user patches.

| Patch | What it does |
| --- | --- |
| [`2-profiles-chapter-end.lua`](2-profiles-chapter-end.lua) | Adds an "on chapter end" auto-execute trigger to Profiles |

## Installing a patch

1. Create a `patches` folder inside your KOReader folder (for example `koreader/patches/` on a Kobo) if it does not exist.
2. Copy the patch's `.lua` file into that folder.
3. Restart KOReader.
4. Check that it loaded under **Tools → More tools → Patch management**.

You can also install these patches on the device with the
[App Store plugin](https://github.com/omer-faruq/appstore.koplugin), which finds repos tagged
`koreader-user-patch`.

See the [KOReader user patches wiki](https://github.com/koreader/koreader/wiki/User-patches) for more about user patches.

## 2-profiles-chapter-end.lua

Adds an **on chapter end** trigger to the Profiles plugin. Any profile bound to it runs when you
finish a chapter, so you choose the action in Profiles: a Terminal command, sleep, a full refresh,
a sync, toggling night mode, and so on.

It works in reflowable documents (EPUB, FB2, ...) and in paged ones (PDF, CBZ, DjVu), in both page
and continuous scroll mode.

### Requirements

KOReader **v2026.07** or newer. That is the first release with
[Profiles external auto-exec triggers (#15329)](https://github.com/koreader/koreader/pull/15329).
On older versions the patch logs a warning and does nothing.

The Profiles plugin must be enabled. If it is disabled, the patch does nothing.

### Binding a profile

1. Open **Tools → Profiles** and create a profile, or pick an existing one.
2. Add the actions you want under **Edit actions**.
3. Open the profile's **Auto-execute** menu and tick **on chapter end**. The trigger has a tools
   icon next to it, because it comes from a patch rather than from Profiles itself.

The menu entry also shows in the file browser, so you can set it up there. It only fires while
you are reading.

### When it fires

It fires once each time a normal forward page turn takes you out of a chapter. It does not fire:

- when you open a book
- on backward page turns
- on jumps: table of contents, links, footnotes, bookmarks, search results, go to page, skip to
  next chapter, and going back or forward in the location history
- after changing the font size, margins, rotation or anything else that repaginates the book
- at the end of the last chapter (use KOReader's own end of document action for that)
- in books without a table of contents
- for chapters shorter than `MIN_CHAPTER_PAGES`
- twice for the same chapter end while the book is open

When an EPUB has no table of contents but is split into several files, KOReader builds a table of
contents from those files and uses it for chapter navigation and the status bar. The patch treats
those entries as chapters too.

### Wi-Fi

Actions like syncing need the network, so before firing the patch makes sure Wi-Fi is connected.
The trigger always waits until the first page of the new chapter is on screen:

- If Wi-Fi is already connected, it fires straight away and leaves Wi-Fi on.
- If Wi-Fi is off, it turns Wi-Fi on without asking, waits for a connection, fires, and turns Wi-Fi
  off again `WIFI_GRACE_SECONDS` after the last chapter end. Several chapter ends inside that window
  keep Wi-Fi on and turn it off once.
- On Kobo, Kindle and Cervantes it connects in the background, the same way KOReader restores
  Wi-Fi after the device wakes, so you can keep reading while it connects. This joins the networks
  the device itself knows about, so if Wi-Fi does not come back on its own after sleep, the
  trigger may fire without a connection. On other devices KOReader shows "Connecting to Wi-Fi…"
  and waits for the connection before you can turn the page.
- It closes KOReader's "Connected to network" message before the profile runs, so the profile's
  actions reach the book rather than the message.
- If there is no connection within `WIFI_TIMEOUT_SECONDS`, it fires anyway and still turns Wi-Fi
  off afterwards.
- If you turn Wi-Fi off yourself, it cancels its own turn-off.
- If the device goes to sleep (closing the cover or pressing the power button) while the trigger
  is still waiting for Wi-Fi, the device stays awake behind the sleep screen until it is online,
  runs the profile, waits `SLEEP_SYNC_SECONDS` for the actions to finish, turns Wi-Fi off and
  then sleeps. Anything the actions showed over the sleep screen is closed first. If there is no
  connection within `WIFI_TIMEOUT_SECONDS`, it skips the profile and sleeps. If you wake the
  device during this, it carries on as if you never put it to sleep. This works on devices where
  KOReader handles sleep itself and can connect in the background (Kobo, Cervantes); elsewhere the
  pending trigger is dropped when the device sleeps.
- On devices where KOReader cannot switch Wi-Fi (such as Android), it fires straight away.

Set `ENSURE_WIFI = false` to never touch Wi-Fi.

### Settings

Edit the constants at the top of the file:

| Constant | Default | Meaning |
| --- | --- | --- |
| `FIRE_MODE` | `"leave"` | `"leave"` fires on the page turn into the next chapter. `"arrive"` fires on reaching a chapter's last page |
| `TOC_DEPTH` | `1` | Deepest table of contents level that counts as a chapter. `nil` counts every level, so sections fire too |
| `MIN_CHAPTER_PAGES` | `3` | Chapters shorter than this never fire. Filters out covers, dedications and other short sections |
| `MAX_STEP` | `2` | Largest forward jump in pages still treated as a page turn. Covers two-page mode |
| `ENSURE_WIFI` | `true` | Make sure Wi-Fi is connected before firing |
| `WIFI_TIMEOUT_SECONDS` | `30` | How long to wait for a connection before firing anyway |
| `WIFI_GRACE_SECONDS` | `30` | How long to keep Wi-Fi on after firing before turning it back off |
| `SLEEP_SYNC_SECONDS` | `10` | When the device was put to sleep while waiting for Wi-Fi, how long to let the profile's actions run before sleeping |

### Companion patch

Profile actions that only work on the topmost screen can be lost if a dialog is open when the
trigger fires. [`2-sendevent-broadcast-fallback.lua`](https://github.com/dani84bs/danis-koreader-patches/blob/main/2-sendevent-broadcast-fallback.lua)
from [dani84bs/danis-koreader-patches](https://github.com/dani84bs/danis-koreader-patches) fixes
that in general. This patch does not need it, but it pairs well with it.

### Troubleshooting

In the file browser, turn on **Tools → More tools → Developer options → Enable debug logging**,
restart KOReader, then look for lines
starting with `ChapterEnd:` in `crash.log`. Each fire logs the page numbers and the chapter titles
on both sides of the boundary.

## License

[AGPL-3.0](LICENSE), the same as KOReader.
