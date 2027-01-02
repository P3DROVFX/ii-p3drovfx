# ii link protocol (`iilink/1`)

`ii_link` is the network half of the link between the ii shell and the **ii tools**
Android app (`~/Projects/ii-tools`, package `dev.ii.tools`). It owns TLS, the
WebSocket, pairing, the paired devices and LAN discovery, and relays everything an
authenticated phone says to the shell. It executes nothing: `services/IiLinkService.qml`
decides what a message does, against its list of allowed actions.

```
ii_link --state-dir DIR [--port N] [--name NAME]     run (NDJSON on stdin/stdout)
ii_link unpair --state-dir DIR --id ID                forget a device while not running
```

The shell starts it only while a phone is paired or a pairing is open, so users without
the app never run it. It idles on its sockets and stdin: zero wakeups when nothing
happens (`~/Projects/ii-tools/tools/measure.sh` checks this).

## State directory

`~/.local/state/quickshell/user/iilink/` (mode 0700, files 0600):

| File | Contents |
| --- | --- |
| `cert.der`, `key.der` | Self-signed ECDSA P-256 identity, generated on first run. The phone pins the SHA-256 of `cert.der`. |
| `peers.json` | `[{id, name, model, tokenHash, pairedAt, lastSeen}]`. The shell watches this file to know whether a phone is paired without running the helper. |

## Network

- **TCP `port`** (default 47210): TLS 1.3, then a WebSocket on path `/iilink/1`. Text
  frames carry JSON objects; frames up to 1 MiB, messages up to 8 MiB. The phone stays
  connected in the background (unless the user turns that off) and pings every 60 s. The
  helper pings the phone every 60 s too: a sleeping phone's timers stop, so its own pings
  stall, while the PC's wake it to answer. A socket silent for 200 s (pongs count) is
  dropped.
- **UDP `port`**: discovery. A datagram starting with `iilink?` gets
  `{"iilink":1,"port":N,"fp":"<sha256>","name":"<host>"}` back. mDNS is not used:
  Fedora's default firewall zone keeps 5353 closed, while high ports are open (as
  KDE Connect relies on).
- **PC up**: the helper sends `iilink!` + the same JSON to UDP `port` of each paired
  phone that is not connected (at the address it last connected from) and to the LAN
  broadcast: at start (0, 3, 10, 30 and 90 s) and again after a resume. The app listens
  there while it stays connected and retries that PC at once, instead of waiting out a
  backoff that a sleeping phone stretches to many minutes. A connected phone hears the
  broadcast too: it sends `ping` and drops its socket only if nothing comes back in 8 s.
  Apps up to 1.7.2 drop it at once when it is over 10 s old, so while some phone is
  connected the 30 and 90 s ones go only to the phones that are away.

- **USB** (no network needed): while the helper runs, the shell (`IiLinkUsbService`) sets
  `adb reverse tcp:<port> tcp:<port>` on each phone plugged in with USB debugging allowed
  and the app installed, then sends it `am broadcast -a dev.ii.tools.USB_LINK -n
  dev.ii.tools/.link.UsbNudge` (the receiver requires `DUMP`, which only adb's shell and
  the system hold). On a cable with debugging on, the app tries `127.0.0.1:<port>` before
  any other address, pairing included (a QR code may then carry no `h` at all); a PC
  without the reverse refuses it at once. The same TLS and pinned fingerprint apply. The
  helper sees the phone come from loopback and keeps its LAN address for the PC-up
  announce. Anything the PC dials on the phone (the SFTP server of *files*) goes through
  `adb forward tcp:0 tcp:<phone port>`.

## Pairing

1. The shell sends `{"op":"pair"}`. The helper opens a 5-minute window with a one-time
   secret and emits `pairing` with the link and its QR matrix:

   ```
   iilink://pair?v=1&h=<ip,ip…>&p=<port>&fp=<sha256 hex>&s=<secret>&n=<host name>
   ```

2. The app scans the QR code (or opens the link, e.g. sent over KDE Connect), connects
   to each host in turn, checks the certificate fingerprint and sends
   `{"t":"pair","secret":"…","name":"<device name>","model":"<model>"}`.
3. The helper answers `{"t":"paired","id":"<12 hex>","token":"<64 hex>","name":"<host>"}`
   and stores only the token's SHA-256. The window closes; the secret is single-use.

## Authenticated session

The first frame of every later connection is `{"t":"auth","id":"…","token":"…"}`,
answered by `{"t":"authOk","name":"<host>"}` or `{"t":"authErr","code":"…"}` and a close
(`unknown_device`, `bad_token`, `bad_secret`, `not_pairing`, `expected_auth`).

After `authOk` every frame is a JSON object with a `t` field:

| Direction | Message | Meaning |
| --- | --- | --- |
| shell → phone | `{"t":"hello","v":1,"name":"…","caps":["remote"],"actions":[{id,name,icon,toggle}],"wake":[{iface,mac,broadcast,wifi}],"routes":[{kind,addr,dns?}]}` | Sent on connect and whenever an integration is switched on or off. `icon` is a Material Symbol name; `toggle` actions have an on/off state. `wake` (Settings → ii tools → Wake from the phone) is kept by the phone for Wake-on-LAN: a magic packet to each MAC, at its subnet broadcast and 255.255.255.255, ports 9 and 7. `routes`: where the phone can reach this PC: `kind` `lan` for each LAN address, and `tailscale` (`addr` the tailnet IPv4, `dns` its MagicDNS name) while *Settings → ii tools → Away from home* is on and Tailscale runs. The phone keeps them with the pairing, tries the tailnet address away from the PC's LAN, and forgets it when a `hello` has none. Older phones ignore it. |
| shell → phone | `{"t":"state","on":["lock","mediaMode"]}` | The toggle actions that are on. Sent after `hello` and on every change, whatever caused it (the phone, a keybind, the lock timing out). |
| phone → shell | `{"t":"cmd","id":N,"a":"<action id>"}` | Run an action from `actions`. |
| phone → shell | `{"t":"cmd","id":N,"a":"<command>","arg":…}` | A command with an argument (table below). |
| shell → phone | `{"t":"workspaces","active":N,"list":[{id,windows}]}` | cap `workspaces`. Normal workspaces that exist. |
| shell → phone | `{"t":"modes","active":"<id>"\|"","list":[{id,name,icon}]}` | cap `modes`. Empty list when Modes is off. |
| shell → phone | `{"t":"presets","active":"<name>"\|"","list":["<name>",…]}` | cap `presets`. |
| shell → phone | `{"t":"audio","out":id,"in":id,"outputs":[dev],"inputs":[dev],"apps":[dev],"ee":{on,preset,presets}\|null}` | cap `audio`. `dev` is `{id,name,vol,mute}`, `vol` 0–1; ids are PipeWire node ids. |
| shell → phone | `{"t":"ok","id":N}` / `{"t":"err","id":N,"code":"…"}` | `disabled`, `unknown_action`, `locked` (unlocking, or the desktop AOD, while the PC is locked). |
| phone → shell | `{"t":"ping","id":N}` → `{"t":"pong","id":N}` | Round-trip check. |
| shell → phone | `{"t":"deck","list":[{id,name,icon,group,toggle}]}` | cap `deck`. The deck catalog; toggle keys are on while their id is in `state.on`. |
| phone → shell | `{"t":"get","what":"apps"}` → `{"t":"apps","list":[{id,name,icon}]}` | Installed apps, only while the deck picker asks. |
| phone → shell | `{"t":"get","what":"appIcons","icons":["…"]}` → `{"t":"appIcon","name":"…","png":"<base64>"}` | cap `appIcons` (with `deck`). Up to 32 icon theme names or file paths per request; rendered to 96×96 PNG in the active icon theme, cached in `~/.cache/quickshell/iilink/appicons/` and sent one message per resolved icon (unknown names are skipped). |
| phone → helper | `{"t":"icons","names":["…"]}` → `{"t":"icons","paths":{name:"<svg path>"}}` | Answered by the helper itself, from the Material Symbols Rounded font (fontconfig). Path data in the 0–960 box, y down, like the official SVGs. Up to 64 names; unknown names are left out. |
| phone → shell | `{"t":"sub","what":"focus","on":true}` → `{"t":"focus","class":"firefox","open":["firefox","kitty"]}` | cap `deckFocus` (with `deck`). Deck profiles: the phone subscribes only while its deck is on screen and has a folder bound to apps (or one is being edited). `class` is the focused window's Wayland app id (`""` when none), `open` the classes of every window; pushed on change, held 120 ms so a focus move does not bounce the deck. The phone matches the class (case-insensitive) against the folders' `match` lists, which live on the phone. |
| shell → phone | `{"t":"handoff","url":"https://…","title","artist","app","position":ms}` | cap `handoff` (phone) with `pcMedia`. The PC locked while a web page played (`xesam:url`, http/https only); the phone posts a notification that opens the page at `position` (YouTube `t=`, Twitch `t=`, Vimeo `#t=`) and pauses the PC's player with `cmd pcMedia {a:"pause"}`. `pcMedia` also carries `url`, so the phone's media card has a "Continue on phone" button any time. Off with `iiTools.handoff.onLock`. |
| shell → phone | file, purpose `wallSync` (name = hash of the wallpaper path) | Cap `wallSync` (phone, off by default: "Use the PC's wallpaper"). The desktop wallpaper as a JPEG of at most 3840 px (a video's first frame), made once per image (`<state>/wallsync/`), sent when the wallpaper changes and when such a phone connects. The phone keeps it and hands it to its own wallpaper app (One UI's *Set as wallpaper*, else the launcher's or the system's cropper), whose dialog crops it and sets home, lock or both: at once with the app on screen, else from a notification. It does not ask twice for the same name, and lists the one it keeps in `caps.have.wallSync`, which the shell does not send again. `iiTools.wallSync.enable` turns the sending off. |
| phone → shell | `media` gains `"url":"https://…"` | Only when the phone's app gives the track a web page (an http(s) `METADATA_KEY_MEDIA_URI`/`MEDIA_ID`, or a Spotify track/episode URI turned into its open.spotify.com page). The helper publishes it as `xesam:url` on the phone's MPRIS player; the phone tab's media card then shows *Continue on PC*, which opens the page at the playing position (`IiLinkService.continueOnPc`) and pauses the phone. |
| phone → shell | `{"t":"get","what":"wallpaper"}` → file, purpose `wallSave` | Cap `wallSave` (shell, with `iiTools.wallSync.enable`). The app's *Save the PC's wallpaper* button: the same 3840 px JPEG as `wallSync`, uncropped, filed by the phone in Pictures/ii tools so the user can crop or move it. `{"t":"err","code":"unavailable"}` when it cannot be made. |
| phone → shell | `phoneWall`, and files of that purpose | Cap `phoneWall` on both sides. The phone's own home and lock wallpaper, for the PC's drawing of the phone: see *Phone wallpaper*. |
| shell → phone | `{"t":"display","monitor","brightness":0–1\|-1,"floor","night":bool,"temp":K,"auto":bool}` | cap `display` (with `remote`). The focused monitor's brightness (`Brightness`: backlight or DDC/CI; -1 when it cannot be read; `floor` is the lowest the shell allows) and the night light. Pushed whole on change (≤ 16/s) only after `sub display`, which the phone sends while the remote screen is open. Commands: `cmd brightness` (arg 0–1), `cmd night` (arg bool, a manual toggle like the quick toggle), `cmd nightTemp` (arg 1200–6500 K, writes `light.night.colorTemperature`). |
| phone → shell | `{"t":"caps","caps":["calls"],"have":{"look":["<md5>"],"wallSync":["<md5>"],"pcMediaArt":["<md5>"],"voiceAvatar":["<id>_<hash>"]}}` | What this phone does for the PC. Sent on connect and when it changes. `have` (shell cap `have`) lists the images the phone kept from earlier connections: the shell sends only the topic for those, not the file again (a reconnect used to cost the 3840 px wallpaper each time). Older phones send no `have` and get every file. |
| phone → shell | `{"t":"quiet","on":bool}` | Shell cap `quiet`. The phone's screen went off (`true`) or on (`false`); also sent right after `hello` when it connects with the screen off. While quiet, the shell holds `workspaces`, `modes`, `presets`, `audio`, `deck`, `state`, `clip`, `look`, `display`, `focus` and `voiceSummary` (an answer with an `id` excepted), keeps only the latest of each, and sends them when the screen comes on. Everything else (calls, notifications, `pcLive`, `pcMedia`, `act`, answers, files) goes at once. Cleared when the phone disconnects. |
| phone → shell | `{"t":"call","state":"idle"\|"ringing"\|"talking","name":"…"}` | The phone's call state; `name` is the caller as the dialer's notification shows it. The app opens the link itself when a call rings, even in the background, and keeps it until 10 s after the call. |
| shell → phone | `{"t":"phone","a":"answer"\|"end"\|"silence"\|"dial","arg":"<number>"}` | cap `calls` on both sides. No reply: the next `call` is the answer. |
| shell → phone | `{"t":"clip","text":"…"}` / `{"t":"clip","mime":"image/png","data":"<base64>"}` | cap `clip` on both sides. What was just copied on the PC (images up to 5 MiB), and the latest copy when a phone connects. |
| phone → helper | `{"t":"unpair"}` | "Forget this PC": the helper drops the device and closes. |
| shell → phone | `{"t":"unpaired"}` | The PC forgot this phone; the app forgets the PC. |

Topics (`workspaces`, `modes`, `presets`, `audio`) are pushed whole: once when a phone
connects or the integration is switched on, then on every change. Audio is coalesced to
at most one push per 60 ms while a volume is being dragged.

Commands with an argument, answered with `ok` or `err` (`bad_arg`, `not_found`, `disabled`):

| Command | `arg` | Needs |
| --- | --- | --- |
| `workspace` | workspace number, 1–100 | remote |
| `mode` | mode id: toggles it; `""` ends the active mode | remote |
| `preset` | preset name from `presets` (applying one reloads the shell; the phone reconnects) | remote |
| `volume` | `{id, vol}` (0–1) for a device or an app stream | audio |
| `mute` | `{id, mute}` | audio |
| `default` | device id: becomes the default output or input | audio |
| `eePreset` | EasyEffects output preset name | audio |
| `eeBypass` | `true` / `false` | audio |
| `clip` | `{text}`: onto the PC's clipboard (an image comes as a file, purpose `clip`) | clipboard |
| `clipPull` | `"<cliphist id>"`: decodes that entry and sends it in `clip` to the phone, without copying to the PC (`locked`, `too_large`, `not_found`) | clipHistory |
| `clipCopyPc` | `"<cliphist id>"`: copies that entry to the PC's current clipboard (`locked`, `not_found`) | clipHistory |
| `share` | `{to: "browser"\|"ai"\|"note"\|"reminder"\|"task", text}`. `browser` takes only an `http(s)` link. | share |
| `deck` | a deck id: `g:<gesture action>`, `c:<command id>`, `app:<desktop id>`, `discordMute`, `discordDeafen` (`locked`, `unavailable`, `not_found`) | deck |
| `power` | `"poweroff"` / `"reboot"`: replies `ok`, then runs it 0.8 s later (the phone confirms before sending). Off with `iiTools.remote.power`. Refused with `locked` while locked. | power |
| `unlock` | `"<password>"`: verifies against the active `LockScreen`'s PAM context (`LockContext.tryRemoteUnlock`) and unlocks on success; replies `ok` or `err` (`wrong_password`, `busy`, `unavailable`, `disabled`, `bad_arg`, `timeout`). While `screenLocked` is true, `state.on` always includes `"lock"` and other remote/deck/power/share/clip commands return `locked` (touchpad and `lockAod` remain allowed). | unlock (with remote) |

## Clipboard history

Needs `clipHistory` in the shell's `caps` (`iiTools.clipboard.enable` and `iiTools.clipboard.history` both on). Refuses any entry or action with `err` (`locked`) while the lock screen is active.

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `{"t":"get","what":"clipHistory","offset":0,"limit":50}` | Answer: `{"t":"clipHistory","offset":0,"total":N,"list":[{"id":"<cliphist id>","text":"<preview, max 200 chars>","image":bool,"pinned":bool}]}` — pinned first in the shell's pinned order, then newest first. |
| phone → shell | `{"t":"get","what":"clipThumbs","ids":[…]}` | Up to 24 ids per request. Answer: one `{"t":"clipThumb","id","png":"<base64 ≤160px>"}` per image entry, rendered in one batch and cached in `~/.cache/quickshell/iilink/clipthumbs/<id>.png` (pruned when the id leaves history). |
| phone → shell | `{"t":"sub","what":"clipHistory","on":bool}` | Subscribe (`on: true`) while the history screen is visible; unsubscribe (`on: false` or `unsub`) when leaving. |
| shell → phone | `{"t":"clipHistoryChanged"}` | Pushed (debounced 1 s) when entries or pins change, only while subscribed and unlocked. |
| phone → shell | `cmd` `clipPull` / `clipCopyPc` | `clipPull` decodes the entry and sends `{"t":"clip",…}` to the phone with no echo back to the PC; `clipCopyPc` makes it the PC's current clipboard (`Cliphist.copy`). |

## Notifications

Needs `notifs` in the shell's `caps` (Settings → ii tools → Notifications) and in the
phone's. Announcing `notifFilter` alongside `notifs` opts into the per-app filter list.
The app opens the link for a burst of notifications and keeps it until 2 min
after the last one; a PC it cannot reach is not retried for 5 min.

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `{"t":"notifs","list":[n]}` | The whole current list, on every connect (once `hello` shows `notifs`), when the phone's notification access comes up after the link, and when asked. |
| shell → phone | `{"t":"get","what":"notifs"}` | Whenever a phone starts mirroring (its `caps` gain `notifs`, or the shell reloaded). |
| phone → shell | `{"t":"notif","n":n}` | Posted or updated. A new text pops up on the desktop. |
| phone → shell | `{"t":"notifGone","key"}` | Removed on the phone, or dropped when its app is blocked. |
| shell → phone | `{"t":"notifAct","key","a":"dismiss"\|"action"\|"reply","i":N,"text":"…"}` | `i` indexes `n.actions`; `reply` fills the action's free-form RemoteInput. |
| phone → shell | `{"t":"notifApps","list":[{"pkg":"…","name":"…","blocked":false}]}` | Seen apps (newest first) plus anything blocked, on connect when `hello` includes `notifFilter` and debounced (≤1/s) on changes. Any unsent `appIcon` is queued too. |
| shell → phone | `{"t":"notifFilter","pkg":"…","blocked":true}` | Block or unblock one package on the phone (persisted on the phone; blocking drops its mirrored notifications via `notifGone`). |
| phone → shell | `{"t":"live","p":{…}}` / `{"t":"liveGone","id"}` | A live update while the link is up: the same payload as an `iilive1:` relay, which the app then does not post. |

`n` is `{key, pkg, app, title, text, time, image?, avatar?, actions?: [{i, label, reply, hint}]}`;
`image` is content, a base64 JPEG of at most 480 px (a big picture, or a large icon that
is not square: a video thumbnail); `avatar` is a person, at most 128 px (a square large
icon, or the last message's sender in a chat), shown as the group's icon. App
icons go once per app per PC as files (`purpose: "appIcon"`, name `<package>.png`), kept
in `<state>/icons/`.

## Phone data

Needs `phoneData` in the shell's caps (Settings → ii tools → Phone data); the phone
announces `status` and, with the contacts permission, `contacts`.

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `{"t":"status","battery":{level,charging,plug,temp,health}\|null,"net":{type,signal},"ringer":"normal"\|"vibrate"\|"silent","alarm":{at,pkg}\|null,"peripherals":[{id,name,kind,level}]}` | On connect, when the next alarm changes (it brings the link up for that), on battery news while connected (at most every 30 s unless plugging changed), and when the ringer mode or the network type changes while connected. The Modes `phone` trigger reads `battery`, `net` and `ringer` from it. `alarm` goes to PhoneAlarmService, which then stops polling ADB. `peripherals` (optional; old shells ignore it) lists the phone's connected Bluetooth devices that report a battery level, only with the phone's `BLUETOOTH_CONNECT`: `id` is a hash of the address (never the MAC), `kind` is `earbuds`\|`watch`\|`headset`\|`speaker`\|`keyboard`\|`mouse`\|`other`, `level` 0–100; `[]` when none, so a disconnect clears them. Device changes are sent within 400 ms, level changes at most every 30 s. |
| shell → phone | `{"t":"get","what":"contacts","have":"<hash>"}` | On connect, with the version the PC keeps in `<state>/contacts.json`. |
| phone → shell | `{"t":"contacts","hash","list":[contact]}` | Only when `hash` differs. `contact` is the shape the shell's vCard reader gives (`id, displayName, givenName, familyName, organization, phones[{value,normalized,type}], emails[{value,type}], birthday{year,month,day}`) plus `photo`, the photo's hash or `""`. |
| shell → phone | `{"t":"get","what":"photos","keys":["<photo>",…]}` | The photos the PC lacks; each comes as a file, purpose `contactPhoto`, name `<photo>.jpg`, kept in `<state>/contacts/`. |

## Calendar

The phone's calendars (whatever the Android calendar provider holds: Google, Samsung,
Outlook, local) for the Timetable. The phone announces `calendar` with the calendar
permission and `calendarWrite` when it also lets the PC edit (edit permission and its
*Let the PC edit events* switch). Nothing runs on the phone until a PC asks; it keeps each
PC's window while that link is up and watches the provider only then.

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"get","what":"calendar","from":"YYYY-MM-DD","to":"YYYY-MM-DD","have":"<hash>"}` | On connect (with `have` empty, so the list always comes once per connection) and when the Timetable's window grows (`CalendarService.rangeStart/End`, debounced). The phone caps the window at 500 days. |
| phone → shell | `{"t":"calendar","hash","from","to","write":bool,"calendars":[calendar],"events":[instance],"series":{"<event>":details}}` | Only when `hash` differs, then again on every change in the provider (coalesced 1.5 s; 250 ms after an edit from the PC), to every PC whose list changed. Kept in `<state>/calendar.json`, shown read-only while the phone is away. |
| shell → phone | `{"t":"calendarEdit","id":n,"op":"create","calendar":"<id>","fields":fields}` | Needs `calendarWrite` and a writable calendar. |
| shell → phone | `{"t":"calendarEdit","id":n,"op":"update","event":"<event>","begin":ms,"scope":"all"\|"this"\|"future","fields":fields}` | `begin` is the instance's own start: `this` writes a provider exception for it, `future` ends the series before it and starts a new one there, `all` shifts the series by as much as that instance moved. |
| shell → phone | `{"t":"calendarEdit","id":n,"op":"delete","event":"<event>","begin":ms,"scope":…}` | `this` cancels the instance (exception with status cancelled), `future` ends the series before it. |
| phone → shell | `{"t":"calendarResult","id":n,"ok":bool,"error"?}` | `error`: `readOnly`, `permission`, `disabled`, `event` (gone), `calendar`, or the provider's message. The shell fails a pending edit itself after 15 s (`timeout`) or when the phone disconnects (`offline`). |

- `calendar`: `{id, name, account, provider: "google"|"samsung"|"outlook"|"local"|<type>, color: "#RRGGBB", writable, visible}`
  (`visible` is the phone's own visibility, the shell's default for showing it; calendars
  the phone does not sync, or that the user keeps on the phone in ii tools → Calendar,
  never appear).
- `instance`: `{event, calendar, title, allDay, begin, color, recurring?, declined?}` plus,
  all day, `start`/`end` dates (end exclusive) or, timed, `end` in epoch ms. Cancelled
  instances are left out.
- `details` (once per event): `{uid, description, location, organizer, status, timezone,
  recurrence: {freq, interval, byDay, until, count}|null, exdates: [ISO], alarms: [{minutesBefore, action}]}`,
  the shapes `ics.py read` gives. `uid` is the iCalendar UID, which is how khal (CalDAV)
  knows the same event: Google hides it from apps, so the phone rebuilds it from the
  event id (`<id>@google.com`, or base32hex-decoded when the id starts with `_`, as for
  events the shell created with `ii-…@local`).
- `fields`: `summary, description, location, status, allDay, start, end` (local ISO,
  dates when all day, end exclusive), `recurrence`, `alarms`, `exdates`, `uid` (create
  only; the account may keep it). Links, categories and colour tokens are khal-only.

## Phone usage (screen time)

Needs `usage` in the shell's `caps` (`iiTools.usage.enable`, off by default) and `usage` in the phone's `caps` (enabled in the app with `PACKAGE_USAGE_STATS` granted).

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"get","what":"phoneUsage","since":"YYYY-MM-DD"}` | Sent on connect (once `caps` include `usage`), when the usage app opens, and when the clock app's Bedtime tab opens. `since` is the newest day the PC already has (re-sends that day), or empty/oldest if none. |
| phone → shell | `{"t":"phoneUsage","days":[{"date":"YYYY-MM-DD","apps":[{"pkg":"…","name":"…","h":[24 ints]}],"sessions":[[startMs,endMs],…]}]}` | Daily foreground seconds per hour (`h` = 24 ints, 0–3600 per hour) per package (launchers, SystemUI, and ii tools itself omitted) and screen-interactive `[startMs, endMs]` intervals of that day. Max 30 days back. Sent on connect when the shell's `hello.caps` includes `usage`, on `get phoneUsage`, and for today on `ACTION_SCREEN_OFF` (runtime receiver while enabled, debounced at most once per 10 minutes). |

The shell stores each day in `<state>/phone_usage/<date>.json`, keeps 60 days, and reads days on demand. Launcher icons for phone apps use the existing `launcherIcons` capability (`get` `launcherIcons`).

## Vitals (health data)

The phone's health data for ii Vitals, read-only from Samsung Health's Data SDK and Health
Connect (one source per type and day, Samsung first). Needs `vitals` in the shell's `caps`
(`iiTools.vitals.enable`, off by default) and in the phone's (its *Share with the PC* switch,
off by default, with at least one source readable). Nothing flows otherwise.

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"get","what":"vitals","since":"YYYY-MM-DD"\|"","stepsFrom":"auto"\|"health"\|"phone"}` | `since` inclusive, `""` = from the oldest day. On connect and on *Sync now* with the newest day the PC keeps − 7 days (`""` when it has none); with `since:""` when `stepsFrom` changes (steps change on every day; also on the next connect when the last `meta.stepsFrom` is not the PC's) or after the PC's copy was deleted; again with the page's `next` while `more` is true. The phone keeps the latest `stepsFrom` per connection for its pushes. |
| phone → shell | `{"t":"vitals","meta":meta,"days":[day,…],"more":bool,"next":"YYYY-MM-DD"}` | Answer page, days ascending from `since`, at least one day, each message ≤ 900 000 bytes of UTF-8 JSON. `meta` is on the first page of every answer. |
| phone → shell | `{"t":"vitals","days":[day,…],"meta"?:meta}` | Push (no `more`): only days whose `hash` changed since sent on this connection (checked every 10 min while linked, and as soon as a source becomes readable); `meta` only when it changed. |
| phone → shell | `{"t":"vitals","error":"disabled"\|"permission"\|"unavailable","meta"?:meta}` | Instead of an answer when nothing can be read. |
| shell → phone | `{"t":"get","what":"vitalsRoute","id":"<exercise id>"}` | Only for sessions with `"route":true` the PC lacks, one at a time: after a sync, or when a workout sheet opens. Never while the phone's `meta.routes` is false. |
| phone → shell | `{"t":"vitalsRoute","id","points":[[epochMs,lat,lon,altM\|null],…]}` | Or `"points":null,"error":"off"\|"none"` (routes switched off on the phone, or the session has none). |

Days are local calendar days in the phone's zone; times are epoch ms; `minute` counts from
that day's local midnight (0–1439).

- `day`: `{date, tz: "+01:00" (offset at noon), hash, totals?, samples?, sessions?, measurements?, scores?, source?}`.
  `hash` is the first 16 hex of the SHA-256 of the canonical JSON of the day without `hash`.
  Only keys with data appear, and an empty kind is left out. Only days with data are sent,
  except today and a day the PC was sent before whose data is now gone: those come with no
  kinds, and the PC deletes its copy. `meta.oldest` may be missing until the phone has read
  everything once.

  | Kind | Entry per key | Filed under |
  | --- | --- | --- |
  | `totals` | `{day, hourly?: [24]}` | the day |
  | `samples` | `{min, max, avg, count, last: [epochMs, value], binMin: 1\|5, bins: [[minute, mean], …]}` (bins with data only; 1-min for heart rate when the source has it) | the reading's day |
  | `sessions` | `[{start, end, …}]`; `sleep`: `{start, end, score?, efficiency?, stages: [[offsetMin, durMin, "deep"\|"light"\|"rem"\|"awake"\|"asleep"], …]}`; `exercise`: `{id, type, title?, start, end, kcal?, distanceM?, steps?, hrAvg?, hrMax?, hrMin?, elevationM?, speedAvgMps?, route}` | sleep: the day it ends; others: the day they start |
  | `measurements` | `[{time, …fields}]` | the measurement's day |
  | `scores` | a number (0–100) | the day |

  `source`: `{key: "samsung"|"healthConnect"|"phone"}`. Exercise `id` is the first 16 hex
  of the SHA-256 of `"<source>:<record uid>"`; `type` is Health Connect's `EXERCISE_TYPE_*`
  name in lower snake case (`walking`, `strength_training`, …), `other` when unknown.

- Keys (shown only when present; a key not listed still flows and lands on More by its kind):

  | Kind | Keys |
  | --- | --- |
  | `totals` | `steps`, `distanceM`, `floors`, `elevationM`, `activeKcal`, `totalKcal`, `activeMin`, `wheelchairPushes`, `hydrationMl`, `intakeKcal`, `intakeProteinG`, `intakeFatG`, `intakeCarbsG`, `intakeSugarG`, `intakeFiberG`, `intakeSodiumMg`, `intakeCaffeineMg` |
  | `samples` | `heartRate`, `restingHeartRate`, `hrvRmssdMs`, `spo2Pct`, `respiratoryRate`, `skinTempC` (absolute; `skinTempDeltaC` for a Health Connect record without baseline), `speedMps`, `powerW`, `stepsCadence`, `cyclingCadenceRpm` |
  | `sessions` | `sleep`, `exercise`, `mindfulness` (`{start, end, type?}`), `menstruationPeriod` |
  | `measurements` | `body` (`weightKg?, bodyFatPct?, skeletalMuscleKg?, leanMassKg?, boneMassKg?, bodyWaterKg?, bmrKcal?, bmi?`), `height` (`m`), `bloodPressure` (`systolic, diastolic, pulse?, position?, site?`, mmHg), `bloodGlucose` (`mmolL, meal?, relation?, specimen?`), `bodyTemp` (`c, site?`), `basalBodyTemp` (`c`), `vo2Max` (`mlKgMin`), `menstruationFlow`, `ovulationTest`, `cervicalMucus`, `intermenstrualBleeding`, `sexualActivity` |
  | `scores` | `energy` |

- `meta`: `{sources: {samsung: "on"|"devModeOff"|"noPermission"|"notInstalled"|"notBuiltIn"|"error", healthConnect: "granted"|"partial"|"denied"|"unavailable"}, devices?: [{name, kind: "watch"|"phone"|"ring"|"other"}], goals?: {steps, activeMin, activeKcal, sleep: {bed: "HH:MM", wake: "HH:MM", durationMin}, waterMl, intakeKcal}, oldest?, newest?, profile?: {birthDate?, sex?, heightCm?, weightKg?}, stepsFrom?, routes?: bool, app?}`.
  Only `sources` is required. Profile values never go to logs.

`stepsFrom`: `auto` = Samsung when it reads steps, else Health Connect's top-priority app;
`health` = Health Connect's top-priority app even with Samsung on; `phone` = the phone's own
counter. Health Connect's priority list has no API: its "top-priority app" is the origin,
other than the phone's counter, with the most step records over the last 30 days.

The shell keeps the data in `~/.local/state/quickshell/user/vitals/` (0700, files 0600, each
replaced atomically by `scripts/vitals/vitals_store.py`): `meta.json` (last meta +
`receivedAt`), `days/<date>.json` (each day as received, rewritten only when its `hash`
changed), `index.json` (`{"v":2,"days":{date: summary}}`; an older `v` is re-summarized from the day files on load), `routes/<id>.json` (`{id, points}`)
and `sync.json` (`{lastSync, lastPage, resume, routes: {id: 1 stored | 0 none}}`; `resume` is
the `next` of an answer cut short, asked from on the next connect). A day that does
not match the shapes above is skipped whole, with the key at fault logged and no value.
After each sync, days older than `vitals.retentionDays` (0 = forever; today counts as one)
are pruned with their routes. `summary`: `{hash, t: {totals key: day}, s: {samples key: [min,
avg, max]}, last: {samples key: last}, n: {sessions key: count}, exMin, m: {measurements key:
last entry}, sc: {scores}, sleep?: {start, end, min, score?, pieces} (the night ending that
day: its longest session plus every session of that day chained to it by gaps of at most 3 h,
as Samsung splits a night at each wake-up; `min` sums the sessions, `score` is the longest
one's, `pieces` their `[start, end]`), rt?: [exercise ids with a route]}`.

## Do Not Disturb and the PC's live activity

| Direction | Message | |
| --- | --- | --- |
| both | `{"t":"dnd","on":bool}` | caps `dnd`. The phone reports its own changes (not those the PC asked for) and its state on connect; the shell tells the phone only when what it should be changes (the shell's DND, or a mode chosen in Settings), never again, so turning the phone's off by hand sticks. |
| shell → phone | `{"t":"pcLive","items":[item]}` | caps `pcLive`. Pushed whole on change, at most twice a second. `item` is `{id, kind: "record"\|"timer"\|"stopwatch"\|"alarm"\|"progress", title, text?, start?, end?, paused?, remaining?, total?, progress?, phase?, cycle?, cycles?, elapsedMs?, laps?, actions?: [{id, label}]}`; times are epoch ms, so the phone counts by itself. Pomodoro (`id: "pomodoro"`) adds `phase` (`"focus"\|"break"\|"longBreak"`), `cycle` (0-based) and `cycles`; stopwatch adds `laps` (cumulative ms) and, while paused, `elapsedMs`. |
| phone → shell | `cmd` `live` with `{id, action}` | A button: `rec` `stop`, `pomodoro` `pause`/`resume`, `stopwatch` `pause`/`resume`, a countdown's id `pause`/`resume`, `alarm` `snooze`/`stop`. |

## Focus and timers

Needs `focus` in the shell's `caps` (Settings → ii tools → Focus & timers, `iiTools.focus.enable`). Live state rides on `pcLive`; presets and pomodoro settings are requested only while the phone screen is open.

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `{"t":"get","what":"timers"}` → `{"t":"timers","presets":[seconds,…],"pomodoro":{"focus":s,"breakTime":s,"longBreak":s,"cycles":N}}` | Saved timer presets and pomodoro durations from the clock app, requested when the Focus screen opens. |
| phone → shell | `cmd` `focus`, arg `{"a":"pomodoro","op":"start"\|"pause"\|"resume"\|"toggle"\|"reset"\|"skip"}` | Controls `TimerService` pomodoro directly and flushes `pcLive`. |
| phone → shell | `cmd` `focus`, arg `{"a":"timerStart","seconds":N,"label"?:str}` | Starts a new countdown timer (1–604800 s). |
| phone → shell | `cmd` `focus`, arg `{"a":"timer","id":"<id>","op":"pause"\|"resume"\|"toggle"\|"reset"\|"extend"\|"remove","seconds"?:N}` | Controls one countdown (`extend` defaults to 60 s). `not_found` if gone. |
| phone → shell | `cmd` `focus`, arg `{"a":"stopwatch","op":"start"\|"pause"\|"resume"\|"toggle"\|"reset"\|"lap"}` | Controls the stopwatch and records laps. |
| phone → shell | `cmd` `focus`, arg `{"a":"alarm","op":"stop"\|"dismiss"\|"snooze","minutes"?:N}` | Stops or snoozes `AlarmService.ringingAlarm`. |

## Voice and meeting console

Needs `voice` in the shell's `caps` (Settings → ii tools → Voice console, `iiTools.voice.enable`). A tiny `voiceSummary` rides while connected for the home card; the full roster, `Privacy` sensor list, avatars, join/leave events, and speaking updates are active only while the phone subscribes (`sub voice`).

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"voiceSummary","inCall":bool,"channel":"…","mute":bool,"deaf":bool}` | Pushed on change while connected (`quiet`-holdable), for the home card without waking `Privacy` or fetching avatars. |
| phone → shell | `{"t":"sub","what":"voice","on":bool}` / `{"t":"unsub","what":"voice"}` | On while the Voice screen is visible; enables `Privacy.externalWanted` and pushes `voice`, `voiceSpeak` and missing avatars. |
| shell → phone | `{"t":"voice","channel":{"id","name"}\|null,"since":ms,"status","backend","self":{"id","mute","deaf","mode","pttShortcut","video","canMode","canUserVoice","canVideo"},"users":[{"id","name","avatar","mute","deaf","volume","localMute"}],"privacy":[{"kind","app"}]}` | Pushed whole only on change (40 ms coalesced; omits `speaking` so speaking bursts do not resend the roster). `canVideo` is `false` when the backend cannot toggle video (official Discord RPC has no video control; Vesktop companion does not advertise `"video"`). |
| shell → phone | `{"t":"voiceSpeak","ids":["<userId>",…]}` | Currently speaking user ids, coalesced to ~10/s while subscribed and in a call. |
| shell → phone | `{"t":"voiceEvent","kind":"join"\|"leave","id","name"}` | Transient join/leave notice for the current channel (initial room snapshot excluded). |
| shell → phone | `sendFile` purpose `voiceAvatar`, name `<id>_<hash>` | Discord avatar PNG (`128px`), cached in `~/.cache/quickshell/iilink/voiceavatars/` and sent once per image unless listed in `caps.have.voiceAvatar`. |
| phone → shell | `cmd` `voice`, arg `{"a":"mute"\|"deaf"\|"mode"\|"userVolume"\|"userMute"\|"video"\|"connect"\|"authorize",…}` | `mute`/`deaf`: optional `on` bool (toggles if omitted); `mode`: `"VOICE_ACTIVITY"`\|`"PUSH_TO_TALK"` (toggles if omitted); `userVolume`: `{id, vol}` (0–200); `userMute`: `{id, mute}`; `video`: returns `unsupported` while `canVideo` is `false`. |

## Performance panel

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `{"t":"sub","what":"perf","on":bool}` | caps `perf`. On while the phone's panel is on screen (sent again after a reconnect); a sampler runs only then. |
| shell → phone | `{"t":"perf","cpu":{name,usage,temp,clock,power,…},"gpu":{name,usage,temp,clock,memClock,power,fan,state,vramUsed,vramTotal,…},"ram":{used,total,swapUsed,swapTotal},"fps":{active,fps,frametime,frametimes,avg,low1,low01,stutters,stutterWorst,cap,elapsed,process,driver,…},"net":{online,target,toGateway,down,up,ping,jitter,loss}\|null,"battery":{percent,charging,energy,rate,timeLeft}\|null,"game":{name,resolution,running,driver,driverVersion,profile},"hud":{style,palette,title,uppercase,icons,fpsTarget,colorFps,hotTemp,window,cpuName,gpuName,show:{showFps:bool,…}},"gamemode":bool}` | Once a second: the game overlay HUD's sampler (`PerfSampler`, `perf_monitor.py`), frame statistics from MangoHud (`frametimes` the latest ~150 log rows, in ms). `power` falls back to MangoHud's reading when sysfs has none. `net` only while the HUD shows the network. `battery` only on a laptop. `game`: the focused game's window title and size, the GPU driver, and the power profile (`saver`/`balanced`/`performance`). `hud` is the HUD's settings (`Config.options.overlay.perfMonitor`): the phone draws the same rows (`show` carries every `show*` key), style (`bars`/`graph`/`text`), palette (`accent`/`container`/`mono`) and thresholds. |

## Phone performance

The reverse of the performance panel: the phone's own load for the Stats tab of the
Phone tab's bottom group. The phone announces `phonePerf` in its `caps` (while it
shares its data); without it the tab does not exist.

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"sub","what":"phonePerf","on":bool}` | On while the Stats panel is on screen; sent again when the phone re-announces its caps, and once more if 8 s pass without a sample (a phone silent after that is taken for an old app until it reconnects). |
| phone → shell | `{"t":"phonePerf","device":{model,maker,android},"uptime":ms,"ram":{total,avail,low},"storage":{total,free}\|null,"thermal":{status,headroom\|null},"battery":{level,charging,temp,mv,ma\|null}\|null,"net":{rx,tx}\|null,"cpu":{cores,freq?:[MHz],max?:[MHz]}}` | Every 2 s to each PC that watches, and only then; stops on `on:false` or when the link drops. `thermal.status` is `PowerManager`'s 0–6; `headroom` is `getThermalHeadroom(0)` (1.0 = the throttle point). `net` is bytes per second. `ma` is the battery current (positive charging on most phones). `cpu.freq` is absent where cpufreq is closed to apps. Storage is read every 30 s. |

With [Shizuku](https://shizuku.rikka.app/) running and allowed on the phone, `phonePerf` also
carries `"shell":{"cpu":{usage,cores:[0–1]},"temps":{cpu?,gpu?,ram?,modem?,npu?,skin?},"gpu"?:0–1,"procs"?:[{name,label?,cpu,rssKb}],"health"?:%,"storage"?:{apps,appData,photos,videos,audio,downloads,system,other},"hal"?:{skin?,usb?}}`:
what only the shell user reads. `cpu` is use since the last sample; `temps` the hottest
zone of each group in °C; `procs` the busiest processes over ~10 s (`cpu` as a share of the
whole phone, `label` the app's name); `health`, `storage` and `hal` (the thermal HAL's
named sensors) refresh about once a minute. Absent without Shizuku: the shell shows what it
has.

## The Phone tab's actions

KdeConnectService lists the paired phone as a device, `iitools:<id>`, and sends its
actions here instead of to KDE Connect:

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"act","a":"ring","on"?:bool}` | Find my phone: rings at alarm volume (put back after) until "Found it", for at most a minute. `"on":false` stops it (absent means on). |
| phone → shell | `{"t":"act","ringing":bool}` | Sent to the PC that asked when ringing starts or stops ("Found it", the minute running out, or `on:false`). The shell's ring buttons turn into *Stop ringing* while it rings; without it (older apps) they go back after a minute. |
| shell → phone | `{"t":"act","a":"ping","text"?}` | A notification. |
| shell → phone | `{"t":"act","a":"url","url"}` | `http(s)` only; offered as a notification (a background app may not open screens). |
| shell → phone | `{"t":"act","a":"text","text"}` | Onto the phone's clipboard, with a notification. |
| shell → phone | `sendFile` purpose `share` | Into the phone's Downloads, with a notification that opens it. |

## Media

Needs `media` in the shell's caps (Settings → ii tools → Phone media); the helper is told
with `{"op":"config","media":bool}` and handles these itself: each phone app playing
becomes an MPRIS player, `org.mpris.MediaPlayer2.iitools_<package>`, for as long as its
phone stays connected. The shell never sees these messages.

| Direction | Message | |
| --- | --- | --- |
| phone → helper | `{"t":"media","source":"<package>","app","title","artist","album","playing","position":ms,"length":ms,"rate","volume":0–100,"canPlay","canPause","canNext","canPrevious","canSeek","art"?:"<base64 JPEG>"}` | On every metadata or playback change, and all of them on connect. `art` only with a new track; kept as `<state>/media/<hash>.jpg` for `mpris:artUrl`. |
| phone → helper | `{"t":"mediaGone","source"}` | The session ended: the player goes. |
| helper → phone | `{"t":"mediaCmd","source","a":"play"\|"pause"\|"next"\|"previous"\|"seek"\|"volume","value"?}` | From the MPRIS methods (`seek` in ms, `volume` 0–100). |

## The PC's media

The other way: the shell's active player as a media player on the phone (its lock screen
and Quick Settings). Needs `pcMedia` in both caps (Settings → ii tools → PC media on the
phone; the app's own switch). The phone's own players (`iitools_` buses) are never sent.

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"pcMedia","on":true,"id":"<bus>","app","title","artist","album","playing","position":ms,"length":ms,"rate","canPlay","canPause","canNext","canPrevious","canSeek","art":"<md5>","track":"<md5>","url","queue":bool}` | On change (coalesced 150 ms) and on connect; `{"t":"pcMedia","on":false}` when nothing plays. The position is only re-sent when it jumps (a seek): the phone runs the clock from `position`, `playing` and `rate`. `queue`: this player shares its queue (below). |
| shell → phone | `sendFile` purpose `pcMediaArt`, name `<md5>` | The cover, once per image per connection, unless the phone lists it in `caps.have.pcMediaArt`; `art` names it. |
| phone → shell | `cmd` `pcMedia`, arg `{"a":"play"\|"pause"\|"toggle"\|"next"\|"previous"\|"seek","value"?:ms}` | The phone's buttons. `unsupported` for a seek the player cannot do. |

### The PC's lyrics

The phone's Media Mode shows the lyrics the shell already fetched for the PC's player
(`LyricsService`). Needs `pcLyrics` in the phone's caps, which the shell offers together with
`pcMedia`. The shell sends them only while the phone watches, and holds `LyricsService` open
for as long as a phone does.

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `cmd` `pcLyrics`, arg `{"a":"watch","on":true\|false}` | Media Mode opened or closed. The phone asks again after a reconnect. |
| shell → phone | `{"t":"pcLyrics","track":"<md5>","state":"synced"\|"plain"\|"instrumental"\|"searching"\|"none","source","offset":ms,"lines":[{"ms","end"?,"text","words"?:[{"ms","end","text"}]}],"plain"?}` | `track` is the same id as in `pcMedia` (`track`), so the phone drops lyrics that belong to another song. `lines` comes with `synced` (word timing when the source has it, each word keeping its trailing space), `plain` with `plain`. `offset` is the shell's own sync nudge (`background.mediaMode.lyricsOffsetMs`). Resent on any change. |

### The PC's queue

MPRIS carries no queue, so only players that share one have it: today ii Music, whatever its
source (YouTube Music, local files, a media server). Its MPRIS metadata names a unix socket
(`ii:queue`, in `$XDG_RUNTIME_DIR`), which the shell opens only while a phone watches
(`apps/music/MusicQueueLink.qml` has that side's messages). Needs `pcQueue` in the shell's caps,
offered together with `pcMedia`; `queue` in `pcMedia` says whether the current player has one.

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `cmd` `pcQueue`, arg `{"a":"watch","on":true\|false,"after"?:n}` | The queue is on the phone's screen or not, with `n` rows (0–400) wanted after the current one. Asked again with a larger `n` as the list is scrolled, and after a reconnect. |
| shell → phone | `{"t":"pcQueue","on":true,"index","total","start","more":bool,"items":[{"id","title","artist","length":ms,"art":"<md5>"}]}` | On `watch` and on every change of the queue or the current row: at most 400 rows, up to 20 of them before the current one. `index` (−1: none) and `start` (of `items[0]`) count from the queue's first row. `more`: the player adds songs by itself as it goes. `{"t":"pcQueue","on":false}` when the player has no queue. |
| phone → shell | `cmd` `pcQueue`, arg `{"a":"select","id"}` | Plays that row. `id` names the row, not the song, so a queue that moved meanwhile still plays what was tapped. `not_found` when the player is gone. |
| phone → shell | `cmd` `pcQueue`, arg `{"a":"art","keys":["<md5>"]}` | Covers for rows on screen that the phone does not keep (at most 64). |
| shell → phone | `sendFile` purpose `pcQueueArt`, name `<md5>` | One per cover asked for: a 160 px square JPEG. A cover that cannot be made is not answered. |

## The shell's look

The desktop wallpaper behind the phone's PC card, sent to one phone and to every web device
that asks (each keeps its own "already sent"). Needs `look` in the device's caps and
*Settings → ii tools → Wallpaper on phone* (`iiTools.look.enable`).

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `sendFile` purpose `look`, name `<md5>` | A JPEG of the wallpaper at most 1080 px wide (a video's first frame), made once per wallpaper (`<stateDir>/look`), sent once per image per connection, before the topic; not at all when the phone lists it in `caps.have.look`. |
| shell → phone | `{"t":"look","wall":"<md5>"}` | After the file, and again when the wallpaper changes. The phone keeps the last image for when the PC is away. |

## Drawing pad

The phone as a drawing pad for live draw (cap `draw` in the shell's hello whenever
Settings → ii tools → Drawing pad is on, even with live draw off, so the phone can say why). The pad stands for the focused screen and
takes its shape (`aspect`). Strokes go through live draw's own surface
(`LiveDraw.remoteStroke`), so smoothing, tools, the eraser and undo are the PC's.

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `{"t":"draw","a":"start"}` / `{"t":"draw","a":"stop"}` | The pad opened (live draw opens, pen down) / closed (live draw closes, the ink stays; also when the phone disconnects). |
| shell → phone | `{"t":"draw","open","tool","eraser","color","width","palette":[…],"aspect","canUndo","canRedo"}` | The pen as the PC uses it, on start and on every change while the pad is open. `{"t":"draw","err":"disabled"}` when the pad switch is off, `{"t":"draw","err":"liveDraw"}` when live draw itself is off (pushed again as soon as either changes while the pad is open). `open:false` means the PC's live draw is closed: strokes are ignored until the phone sends `start` again. |
| phone → shell | `{"t":"draw","a":"enableLiveDraw"}` | The phone's *Turn on*: turns live draw on in the shell's config (`liveDraw.enable`, or `tablet.liveDraw.enable` in the tablet family), opens it and answers with the pen. |
| phone → shell | `{"t":"draw","s":"down"\|"move"\|"up","p":[[x,y,pressure],…]}` | A stroke, x and y in 0–1 of the focused screen; `move` carries every sample since the last (the touch history). Pressure is the stylus's, 1 for a finger. With the eraser on, the points rub out instead. |
| phone → shell | `{"t":"draw","a":"tool","tool":"pen"\|"highlighter"\|"laser"\|"eraser"}`, `{"a":"color","color"}`, `{"a":"width","width"}`, `{"a":"undo"\|"redo"\|"clear"\|"close"}` | The pad's toolbar. |

## Presenter

The phone as a slide clicker (cap `present` in the shell's hello; Settings → ii tools →
Presenter, told to the helper with `{"op":"config","present":bool}`). Its keys are typed
by the helper's virtual keyboard into whatever has focus, so any presentation app follows;
the laser is a dot the shell draws over the focused screen (`PresenterLaser.qml`, an
Overlay surface with no input, mapped only while the dot shows).

| Direction | Message | |
| --- | --- | --- |
| phone → helper, shell | `{"t":"present","a":"start"}` / `{"t":"present","a":"stop"}` | The screen opened (the helper makes the virtual keyboard, no touchpad) / closed (also when the phone disconnects). |
| shell → phone | `{"t":"present","aspect":w/h}` | The focused screen's shape, for the laser pad. |
| phone → helper | `{"t":"present","key":"Left"\|"Right"\|"Page_Up"\|"Page_Down"\|"Home"\|"End"\|"F5"\|"Escape"\|"b"\|"w"}` | One key; anything else is dropped. The volume keys send Left and Right. |
| phone → shell | `{"t":"present","laser":[x,y]}` / `{"t":"present","laser":null}` | The laser at x, y (0–1 of the screen focused when it went down) on every touch event / off. |
| helper → phone | `{"t":"present","err":"disabled"\|"keyboard"}` | Off in Settings / the compositor has no virtual keyboard. |

## Second screen

The phone as a monitor (cap `screen` in the shell's hello; Settings → ii tools → Phone as a
monitor, `iiTools.screen`). Session tools (pointer warp, workspaces, panel family, launcher)
are announced with cap `screenTools` alongside `screen`. Two transports. **USB:** the video does not ride the link but a
plain socket the helper binds on 127.0.0.1, which `adb reverse` brings to the phone.
**Wi-Fi** (cap `screenWifi`, `iiTools.screen.wireless`): a side WebSocket on the link's own
TLS port (below), no adb at all. `transport` in `start` picks one; `auto` (the default, and
what an older phone that sends none gets) uses USB when `adb devices -l` lists the phone on
USB and Wi-Fi otherwise. The shell (`PhoneScreenService`) finds the phone in `adb devices -l` (a USB entry, by model),
makes the output (extend: `hyprctl output create headless II-PHONE` at the phone's size
times `res` — landscape by default or portrait when `orient` is `"portrait"`, `fps` and `scale`, placed against the screen that had focus on the chosen
`side`, centred, or the next free side; mirror: the focused screen) and maps the
helper's touchscreen (`ii-tools-screen`) onto it with `hl.device`, again after a config
reload. Whatever it made goes when the session ends.

| Direction | Message | |
| --- | --- | --- |
| phone → shell | `{"t":"screen","a":"start","mode":"extend"\|"mirror","orient":"landscape"\|"portrait","w":px,"h":px,"res":1\|0.75\|0.5,"fps":30\|60\|90\|120,"scale":1\|1.25\|1.5\|2,"side":"left"\|"right"\|"above"\|"below","bitrate":Mbps,"transport":"auto"\|"usb"\|"wifi","adaptive":bool}` | `w`×`h`: the phone's display pixels; extend uses `orient` (`"landscape"` default, or `"portrait"` for short×long) times `res`. The phone's settings; mirror uses only the bitrate (on Wi-Fi, the maximum when `adaptive`). A phone whose shell lacks `screenWifi` sends `usb`. |
| phone → shell | `{"t":"screen","a":"monitors"}` → `{"t":"screen","monitors":[{"name","label","w","h","focused"}]}` | The PC's screens, for mirror's choice (`"output"` in `start`, `""` for the focused one). |
| phone → shell | `{"t":"screen","a":"switch","output":name\|"next"}` | Mirror another screen without stopping: the capture starts again there (`{"op":"screen","a":"output","output"}` to the helper) and the phone gets `state: "size"` with `w`, `h`, `output`. |
| phone → shell | `{"t":"screen","a":"orient","to":"landscape"\|"portrait"}` | Extend only: swap width and height while live, re-apply the Hyprland rules, re-place centred against the anchor screen, and reply `state: "size"` with `w`, `h`, `output`, `orient`. The helper restarts capture automatically when the output's mode changes. |
| phone → shell | `{"t":"screen","a":"draw"}` | The floating toolbar: focus the phone's output and toggle live draw there. |
| phone → shell | `{"t":"screen","a":"pointer"}` | Cap `screenTools`. Warp the cursor to the centre of the session's output in layout coordinates (sent when entering trackpad mode). |
| phone → shell | `{"t":"screen","a":"workspace","to":"next"\|"prev"\|<id>}` | Cap `screenTools`. Focus the session's output and switch to the next or previous workspace of its page, empty ones included (the list in the tools push), or to workspace `<id>` (1–100) there. |
| phone → shell | `{"t":"screen","a":"family","to":"tablet"\|"ii"\|…\|"restore","float"?:bool}` | Cap `screenTools` (`float` with `screenWindows`). Switch panel family for the live session via an in-memory override (`PanelFamily.setSessionOverride`, leaving `Config.options.panelFamily` untouched so restarts return to the original family). When `float:true` on `"tablet"`, converts eligible tiled windows on the mirrored display to centered floating windows and restores them on exit/restore/output switch. |
| phone → shell | `{"t":"screen","a":"floatWindows","on":bool}` | Cap `screenWindows`. Toggle temporary floating & centered windows on the mirrored display (restored to tiled when turned off or when the session ends). |
| phone → shell | `{"t":"screen","a":"launcher"}` | Cap `screenTools`. Focus the session's output and toggle the current panel family's launcher (`tablet`: app drawer, `waffle`: Start menu, `ii`: overview/app drawer). |
| phone → shell | `{"t":"screen","a":"swipe","dir":"up"\|"down"}` | Cap `screenWindows`. State-aware vertical 3-finger swipe on the mirrored display: `"up"` closes Dashboard if open, else opens App Drawer/Overview; `"down"` closes App Drawer/Overview if open, else opens Dashboard. |
| phone → shell | `{"t":"screen","a":"winDrag","phase":"start"\|"move"\|"end","seq":int,"dx"?:float,"dy"?:float}` | Cap `screenWindows`. 4-finger drag of the focused window on the mirrored display using accumulated normalized delta (`dx`, `dy`): a floating one follows the fingers, a tiled one moves one place in the layout per 0.12. Older shells reply `{"t":"screen","winDragErr":"tiled"}` for a tiled one. |
| phone → shell | `{"t":"screen","a":"focusWindow","addr":"0x…"}` | Cap `screenWindows`. Focuses the given Hyprland window (switching to its workspace if needed). |
| phone → shell | `{"t":"screen","a":"inputMode","mode":"touch"\|"pad"}` | Cap `screenAssist`. How the phone drives the session; the shell shows its touch overlays (`MirrorTouchAssist.qml`) only in `touch`. |
| phone → shell | `{"t":"screen","a":"rightClick","x":0–1,"y":0–1}` | Cap `screenAssist`. Right click there on the session's output: the shell moves the cursor and the helper clicks (`{"op":"screen","a":"rightClick"}`). The phone sends no touch for the press that became it. |
| phone → shell | `{"t":"screen","a":"dragAssist","on":bool}` or `"toggle":true` | Cap `screenAssist`. The Drag Assist overlay. |
| shell → helper | `{"op":"screen","a":"dragWatch","output":string,"eager":bool}` | Mirror with touch input (`output` empty: off). Hyprland leaves a touch drag's focus on the window it began in, so the helper makes a virtual pointer on that output. When a single finger leaves its window (at once if `eager`, the overlay being open) the pointer goes to the overlay's left strip to ask whether a drag is on. |
| shell → helper | `{"op":"screen","a":"dragFollow"}` | The strip heard a drag: the pointer follows that finger until it lifts. |
| helper → shell | `{"ev":"screenDragStart"}` | It follows: the overlay widens its sides to a fingertip. |
| helper → shell | `{"ev":"screenDragEnd"}` | That finger lifted (the drop). The overlay closes. |
| phone → shell | `{"t":"screen","a":"winAction","op":"close"\|"toggleFloat"\|"fullscreen"\|"scratchpad"\|"toggleScratchpad"\|"swap"\|"moveToWs","addr"?,"dir"?:"l"\|"r"\|"u"\|"d","ws"?:int}` | Cap `screenAssist`. On `addr`, or the window in front on the session's output (the open scratchpad's first). |
| shell → phone | `{"t":"screen","workspaces":[{"id","name","active","windows"}],"windows":[{"addr","cls","title","active","ws"}],"family":"ii"\|"tablet"\|…,"savedFamily":""\|"ii"\|…,"floatWindows":bool}` | Cap `screenTools`. Pushed when a session goes live and on change (coalesced ~100 ms): non-special workspaces on the session's output sorted by `id`, open normal windows (mirrored monitor first, recent focus order, up to 16), the active panel family, `savedFamily`, and `floatWindows`. |
| shell → phone | `{"t":"screen","state":"starting"\|"ready"\|"live"\|"size"\|"stopped","transport"?,"port"?,"token"?,"w"?,"h"?,"mode"?,"output"?,"orient"?,"encoder"?,"reason"?}` | `ready` carries `transport` (`usb`: the port to connect to on 127.0.0.1; `wifi`: no port, open `/iilink/1/screen`), the one-time token, `mode`, `output`, `orient`, and `screens`; `w`×`h` is the picture. `size` updates `w`, `h`, `output` (and `orient` when present) after `switch`, `orient`, or `adjust`. |
| shell → phone | `{"t":"screen","err":"disabled"\|"adb"\|"usb"\|"unauthorized"\|"busy"\|"encoder"\|"timeout"\|"output"\|"bind"\|"encoder_exit"\|"wireless"}` | `adb`: no adb on the PC; `usb`: the phone is not on USB with debugging; `unauthorized`: debugging not allowed for this PC; `wireless`: Wi-Fi asked for and `iiTools.screen.wireless` is off. |
| phone → shell | `{"t":"screen","a":"stop"}` | Leaving the picture ends it. |

Helper ops: `{"op":"screen","a":"start","transport"?:"usb"|"ws","dev","sid","output","token","w","h","bitrate","rate","fps"?,"adaptive"?:bool}` /
`{"op":"screen","a":"output","output"}` / `{"op":"screen","a":"stop"}`; events
`{"ev":"screen","dev","sid","port"}` (USB, `port` > 0) or
`{"ev":"screen","dev","sid","port":0,"transport":"ws"}` (`ws`),
`{"ev":"screenLive","dev","sid","encoder"}` (`nvenc`, `vaapi` or `x264`),
`{"ev":"screenRate","dev","sid","bitrate"}` (bps, when adaptive bitrate or live quality changes the target) and
`{"ev":"screenEnd","dev","sid","reason"}` (`stopped`, `closed`, `timeout`, `bad_arg`, `bind`, `encoder`, `encoder_exit`).

Offline dictation in mirror and extend reuses the typed text frame (kind 2) on both transports. The phone recognizes speech locally and replaces line breaks and tabs with spaces before sending incremental text. A leading NUL in kind 2 marks a dictation fragment. Each fragment is an append, including any separating spaces. The phone retains the unfinished word and only sends the remaining suffix at the end. Legacy keyboards skip NUL as a control character. Current helpers paste the UTF-8 payload with a physical Ctrl+V instead of assigning sequential keycodes which XWayland clients may misinterpret. Ordinary keyboard frames remain unmarked. Audio stays on the phone. Cancelling stops future fragments without deleting text.

On the USB socket (screen.rs): the phone sends the token and `\n`, then touch frames `[1][n]`
and n × `[u8 id][u16 x][u16 y]` (every finger down, 0–65535 of the picture), typed text
`[2][u16 n][utf-8]` and named keys `[3][u8 n][name][u8 mods]` (1 shift, 2 ctrl, 4 alt,
8 super) for a keyboard of its own the helper makes on the first key. The PC sends
`[u32 length][u8 kind][u64 pts µs][Annex-B H.264]`, kind 0 the SPS/PPS, 1 a frame, 2 a key
frame, 10 an HEVC config (VPS/SPS/PPS: the phone switches decoder there; the start's
`codec:"hevc"` asks for it, H.264 stays the fallback). The pts is the PC's CLOCK_MONOTONIC
in µs: each frame's capture time with `ii-wf-recorder` (scripts/wf-recorder-ii: key frames
on `idr` without a restart, its `--ii-rate` instead of `-r`'s fps filter), else the send
time, so the phone can time every frame against `pong`'s `now`.
wf-recorder captures and encodes (FLV out, one tag per frame, `g=240`) every
refresh (`-D`, a hardware cursor damages nothing) at the session's fps (`-r`, from the
shell's `rate`; without it a 180 Hz screen sends 180 fps and NVENC's CBR overshoots by that
ratio). A still screen costs ~100-byte frames. The phone has 60 s to connect; the session ends when the socket closes.

On the Wi-Fi side WebSocket `/iilink/1/screen` (link's TLS port, `transport:"ws"`):

- First message within 5 s: text `{"t":"hello","token":"…"}` (60 s from slot creation to
  connect, else `screenEnd` `timeout`; wrong token closes).
- Reconnect grace: if the socket drops, the output and touchscreen stay up and the encoder
  stops; the phone has 10 s to reconnect with the same token (encoder restarts with a fresh
  key frame), else `screenEnd` `closed`. Shell `stop` or a new `start` aborts at once.
- PC → phone binary: `[u8 kind][u64 pts µs BE][Annex-B H.264]` (same packet as USB without
  the `u32` length).
- Phone → PC binary: the same `[1]`/`[2]`/`[3]` input frames as USB, one per WS message.
- PC → phone text (immediately when an encoder goes live):
  `{"t":"encoder","encoder":"nvenc"|"vaapi"|"x264","refresh":bool}` so the phone knows
  whether intra refresh is active before the first frames arrive.
- PC → phone text (every 1 s while live):
  `{"t":"stats","bitrate":bps,"max":bps,"kbps":measured_out_kbps,"fps":frames_sent_last_s,"dropped":frames_dropped_last_s,"encoder":"nvenc"|"vaapi"|"x264","refresh":bool,"fec":pct|null,"cap":ms|null,"capmax":ms|null}`
  (`cap`/`capmax`: capture → send, mean and max over the second, with ii-wf-recorder).
- Phone → PC text:
  - `{"t":"ping","id":n}` → `{"t":"pong","id":n,"now":µs}` through the same ordered writer
    queue as video so RTT includes queued video. `now` is the PC's CLOCK_MONOTONIC (the
    pts clock): the lowest-RTT pong gives the phone the offset to its own monotonic clock,
    and each frame's send → decoded latency (the phone logs it each second, tag `iiStream`).
  - `{"t":"quality","bitrate":bps,"adaptive":bool}` → live max (clamped 1–80 Mbit/s) and
    adaptive toggle; encoder restarts only if the target bitrate changes.
  - `{"t":"idr","force"?:bool}` → restarts the encoder (or requests a key frame with
    `ii-wf-recorder`) at most once per 500 ms. Ignored while intra refresh is active unless
    `"force":true` (used when the phone never decoded a key frame or stalled).
  - `{"t":"udp","on":false}` → immediately stops sending video/audio over UDP and falls
    back to the WebSocket (used if UDP packets stop arriving while the PC is sending).
  - `{"t":"net","loss":pct,"lost":frames}` (UDP sessions, every 1 s) → the parity follows
    (below). With adaptive on, two seconds within 3 s that each lost ≥ 3 frames the parity
    couldn't rebuild lower the bitrate ×0.7 (UDP has no queue to back up, so this is its
    congestion signal); it steps back up after 30 s without (10 s on the WebSocket), as
    each change restarts a VA-API encoder.

Video over UDP (`screenUdp` in the shell's caps; udp.rs on the PC, ScreenUdp.kt on the
phone). A hello with `"udp":true` makes the PC send `{"t":"udp","port":p,"key":base64,"sid":n}`
over the socket: a fresh AES-256-GCM key for the session, the link's own UDP port (the one
discovery answers on; first byte `0xA7` tells the two apart). The phone then sends a sealed
hello every 500 ms (`[0xA7][2][u64 counter]` + sealed `u32 sid` + tag, nonce `[u32 1][counter]`);
the PC sends video to the address of the newest valid one and goes back to the WebSocket
when none came for 3 s (or never: UDP blocked). Each frame (the WebSocket's payload as is)
is cut into 1100-byte shards, blocks of up to 128 with Reed–Solomon parity (GF(2^8),
reed-solomon-erasure's matrix), each shard one datagram: `[0xA7][1][u64 counter][u32 frame]
[u32 frame_len][u8 block][u8 blocks][u8 shard][u8 k][u8 m][0]` (associated data) + the sealed
shard + tag, nonce `[u32 0][counter]`. Large frames are paced to 200 Mbit/s. The phone rebuilds
a block from any k of its k + m shards, hands frames out in order, and gives up on one a later
frame overtook 30 ms ago (then holds the picture and asks for a key frame). Parity starts at
20%, then 3× the reported loss over a 10% floor (+10 after a lost frame, at most 60%), raised
at once and lowered 2 points a second; `stats` carries it as `fec`.
The PC's sound rides the same socket when the hello also has `"udpAudio":true` (a PC without
it ignores the key and keeps the sound on the WebSocket): each sound packet goes out as
`[0xA7][3][u64 counter][u8 capture]` (associated data, the counter shared with the shards)
+ sealed `[u16 len][packet]…` + tag, the packet as on the WebSocket (`[9][u64 pts][Opus]`)
together with the two before it, oldest first, so two datagrams lost in a row cost nothing.
The OpusHead stays on the WebSocket, its pts the capture's number (1–255, wrapping; a new
capture each time the source changes); the phone drops packets of any other capture and any
pts it already played. Datagrams count toward the phone's loss report like shards.
- Low latency and adaptive bitrate: packets pass through a bounded non-blocking queue.
  Congestion (oldest queued packet > 200 ms or more than 200 ms of the target bitrate queued) drops
  non-key frames (`kind == 1`, counted in `dropped`) until the next key frame or encoder
  restart (`kind == 0` and `kind == 2` are never dropped). When `adaptive`, two congestion
  events within 3 s step down ×0.7 (down to 2 Mbit/s) and 10 s without congestion step up
  ×1.25 (up to max), at most once per 2 s, emitting `screenRate`. Either way, a drop
  streak of 250 ms without a key frame restarts the encoder once for one. The socket has
  `TCP_NOTSENT_LOWAT` 32 KiB, so a slow link backs up into this queue instead of the
  kernel's send buffer, where its age could not be seen. A socket that drops lifts every
  finger on the PC. Intended restarts (rate
  change, `idr`, output switch) do not count toward the 5-in-30 s `encoder_exit` limit. Over Wi-Fi NVENC and x264 use
  intra refresh (`g = fps` is the refresh period; one key frame per encoder start): a frame
  dropped on either side heals within a second, so a refreshing encoder resumes sending as
  soon as the backlog is gone and ignores `idr`. VA-API has no refresh and keeps key frames
  every `fps` frames. `nvenc` passes `delay=0`.

### The PC's sound on the phone (Wi-Fi sessions)

Cap `screenAudio`. Phone → shell `{"t":"screen","a":"audio","on":bool}`; the shell answers
`{"t":"screen","audio":bool}` (also when it fails or the capture ends). With
`iiTools.screen.keepPcAudio` on (the default; Settings → ii tools → *keep the PC's sound*)
both play: the helper captures the default sink's monitor (`<sink>.monitor`, or
`@DEFAULT_MONITOR@`) and the shell sends it again when the default sink changes; the user's
sink and streams are never touched. Off, the sound goes to the phone alone: a null sink
`ii_tools_phone` ("Phone") becomes the default and every stream moves to it; off, the end
of the session, or the capture dying restore the previous default and unload it (a shell
that restarts mid-session unloads a leftover one). Helper op
`{"op":"screen","a":"audio","on":bool,"source":"<monitor>"}` (a new source restarts the capture), event
`{"ev":"screenAudio","dev","sid","on"}`: `on:true` once the first sound packet goes out (a
capture that fails at once never reports on; ffmpeg's errors go to the log as
`screen audio: …`), `on:false` when it ends. The shell gives an `on` it is still waiting for
5 s, then answers `audio:false`; an `on` sent while the session is still starting waits for
`ready`. ffmpeg captures the monitor as Opus (48 kHz stereo,
128 kbit/s, 10 ms frames, Ogg unwrapped by the helper). On the screen socket, ahead of any
queued video (at most 50 packets wait; the oldest goes, never an unsent header; a new header
drops what is left of the old capture): `[8][u64 0][OpusHead]` (again after a reconnect or a
sink change; its pts is the capture's number, see *Video over UDP*) and `[9][u64 pts µs][Opus
packet]` (over UDP instead when the phone takes it there). The phone keeps 40–200 ms in hand, following
the packets' arrival jitter and growing after an underrun; it skips whole packets before
decoding when far behind, fills a short pts gap with a faded last frame then silence, and
reopens the decoder from the last OpusHead if it fails. USB sessions have no sound.

## Touchpad and keyboard

The phone as this PC's touchpad and keyboard (cap `touchpad` in the shell's hello;
Settings → ii tools → Touchpad and keyboard, told to the helper with
`{"op":"config","touchpad":bool}`). The helper handles these itself, on an input thread:
the shell never sees them.

| Direction | Message | |
| --- | --- | --- |
| phone → helper | `{"t":"pad","a":"start","w":mm,"h":mm}` | The touchpad screen opened: a uinput multitouch touchpad of that size (40 units/mm, 5 slots, BTN_LEFT/RIGHT/MIDDLE) and a Wayland virtual keyboard. libinput then gives it the user's touchpad settings and gestures. Again on a resize. |
| phone → helper | `{"t":"pad","f":[[id,x,y],…],"ts"?:ms}` | Every finger down, x and y in 0–1; `[]` when all are lifted. Moves go at most every 8 ms (the newest wins, and only the newest while the socket still has a backlog); a change of fingers and `[]` go at once. `ts` is the phone's uptime in ms: the helper replays frames at that cadence with a small adaptive delay (≤ 40 ms) instead of all at once when the network bunches them, drops stale moves when far behind (never a change of fingers), and splits a jump over 8 mm into steps so libinput does not discard it. Without `ts` (older apps) frames are written as they come. |
| phone → helper | `{"t":"pad","btn":"left"\|"right"\|"middle","down":bool}` | The on-screen buttons. |
| phone → helper | `{"t":"kbd","text":"…"}` | Uses standard evdev codes and a US XKB map for printable ASCII, named keys and shortcuts. Unicode text uses temporary clipboard paste. A single worker orders text and edits per keyboard. |
| phone → helper | `{"t":"kbd","key":"Return"\|"BackSpace"\|"Left"\|…\|"a","mods":["ctrl","alt","super","shift"]}` | A named key (XKB names from a fixed list) or one character, with modifiers. |
| phone → helper | `{"t":"pad","a":"stop"}` | The screen closed; both devices go. Also when the phone disconnects. |
| helper → phone | `{"t":"pad","err":"uinput"\|"keyboard"\|"disabled","msg"?}` | `uinput`: no write access to /dev/uinput (the `input` group); the keyboard still works. |

## Files on the phone

The phone's storage in the PC's file manager, as with KDE Connect (cap `files` on both
sides; Settings → ii tools → Phone files). The phone runs an SFTP server (Apache SSHD)
only while asked; the link carries what sshfs needs, so nothing is guessed or trusted
on the LAN.

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"files","a":"start"}` | Start (or keep) the server and issue a new password. |
| phone → shell | `{"t":"files","port","user":"iitools","password","hostKey":"ecdsa-sha2-nistp256 AAAA…","paths":["/storage/emulated/0",…],"names":[…]}` | The shell writes `[addr]:port hostKey` to `<state>/files_known_hosts` and mounts `sshfs -o password_stdin,StrictHostKeyChecking=yes,UserKnownHostsFile=…` at `$XDG_RUNTIME_DIR/ii-tools/<phone name>`, then `gio open`s the first path. |
| phone → shell | `{"t":"files","err":"permission"\|"disabled"\|"no_storage"\|"failed"}` | `permission`: the phone also shows a notification that opens *All files access*. |
| shell → phone | `{"t":"files","a":"stop"}` | The PC let go. The server also stops when the link drops; the shell unmounts (`fusermount3 -uz`) when the phone disconnects. |

The host key is the phone's own (EC P-256, made once, in the app's private files); the
password is 168 random bits, new on every start, checked by hash in constant time. The
server listens on the first free port of 1739–1764 and serves `/` with only the storage
volumes reachable (KDE Connect's `NativeStorageFileSystemFactory`).

## Gallery

The phone's photos and videos on the PC, read only (nothing is ever deleted or changed
from the PC; cap `gallery` on both sides: the shell puts it in `hello.caps` while
`iiTools.gallery.enable` is on, and the phone puts it in `caps` while its Gallery switch
is on and it holds `READ_MEDIA_IMAGES` or `READ_MEDIA_VISUAL_USER_SELECTED`; without
`READ_MEDIA_VIDEO` it lists no videos).

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"gallery","a":"albums"}` | Answer: `{"t":"gallery","a":"albums","list":[{"id":"<bucket id>","name","count","cover":<item id>}]}` — one per `BUCKET_ID` with images and videos, newest first (by its newest item). |
| shell → phone | `{"t":"gallery","a":"list","req":N,"album":""\|"<bucket id>","before":{"taken":ms,"id":id}\|null,"n":200}` | Answer: `{"t":"gallery","a":"list","req":N,"album","items":[item],"more":bool}`. Newest first (`ORDER BY taken DESC, id DESC`); `before` is an exclusive keyset cursor. `n` at most 500 (default 200); `req` is echoed so stale answers are dropped. |
| shell → phone | `{"t":"gallery","a":"thumbs","ids":[…]}` | Up to 128 ids. Replaces the phone's pending thumbnail queue (any upload in flight finishes). Each thumbnail arrives as a file (`purpose: "galleryThumb"`, `<id>.jpg`, 256×256 JPEG quality 80). Missing ids answer `{"t":"gallery","a":"gone","ids":[…]}`. |
| shell → phone | `{"t":"gallery","a":"get","id":N}` | Full image as a file (`purpose: "galleryFull"`, `<id>.<ext>`): JPEG/PNG/WebP/GIF as stored; anything else (HEIC/HEIF/AVIF/DNG…) decoded honoring orientation to JPEG quality 92 (`<id>.jpg`). Queued ahead of thumbnails. Refusals: `{"t":"gallery","a":"get","id":N,"err":"video"\|"too_large"\|"not_found"\|"read"}` (`video`: opened over SFTP instead; `too_large`: over 64 MiB). |
| phone → shell | `{"t":"gallery","a":"new","items":[item]}` / `{"t":"gallery","a":"gone","ids":[…]}` / `{"t":"gallery","a":"changed"}` | Live `ContentObserver` updates on images and videos, debounced 1.5 s. `changed` covers bulk changes without URIs (the shell re-reads the first page). |
| phone → shell | `{"t":"gallery","err":"disabled"\|"permission"}` | Reply to any gallery request when the phone's switch is off or media permission is missing. |

`item` is `{id, kind: "image"|"video", name, mime, w, h, size, taken, dur, album, path}`:
`id` is MediaStore `_ID` (unique across images and videos); `taken` is ms (`DATE_TAKEN` if
`> 0`, else `DATE_MODIFIED * 1000`); `dur` is ms (`0` for images); `w`/`h` are display
dimensions (swapped when `ORIENTATION` is 90 or 270); `album` is `<bucket id>`; `path` is
the phone's absolute path (`DATA`), used to open videos through the SFTP mount.

## Phone wallpaper

The phone's own wallpaper, for whatever on the PC draws the phone (cap `phoneWall` on both
sides: the shell puts it in `hello.caps` while `iiTools.phoneWall.enable` is on, and the
phone puts it in `caps` while its *Show my wallpaper on the PC* switch is on, off by
default). The phone names its images and the PC asks only for the ones it lacks.

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"get","what":"phoneWall"}` | When a phone that has the cap connects, or gains it. |
| phone → shell | `{"t":"phoneWall","home":"<md5>"\|"","lock":"<md5>"\|"","why":""\|"permission"\|"live"}` | The answer, and again when the wallpaper changes while connected. `lock` is `""` when the lock screen shows the home image (or has a live wallpaper of its own). `home` is `""` when there is no image to send, and `why` says so: `live` (a live wallpaper has none) or `permission` (Android 13+ lets only an app with *All files access* read it); the shell keeps the last images then. |
| shell → phone | `{"t":"get","what":"phoneWallImage","keys":["<md5>",…]}` | The images this PC does not have. |
| phone → shell | file, purpose `phoneWall`, name `<md5>.jpg` | One per key, to the PC that asked: a JPEG of at most 1440 px in height, named by the md5 of its bytes. Refused with `bad_arg` when it was not the one asked for or its bytes are not those of its name, `too_large` over 8 MiB, `disabled`. |

The shell (`PhoneWallService`, `phone_wall.sh`) keeps them in `<state>/phonewall/<dev>/`
(0700), so they are there while the phone is away, and says which are in use in
`index.json` beside them: `{"home":"<file>"\|"","lock":"<file>"\|"","why":""}`. Readers, in
any process, watch that file: it is replaced in one step and only once every image it names
is there. The images go when the wallpaper changes, the phone stops sharing or is unpaired,
or the shell's switch goes off.

## Webcam

The phone's camera as a PC webcam: a v4l2loopback device (`/dev/videoN`, every app lists it) or, with no loopback module, a PipeWire camera node (`iiTools.camera.output`: `auto`, `v4l2`, `pipewire`; cap `camera` on both sides: the shell puts it in `hello.caps` while `iiTools.camera.enable` is on, and the phone puts it in `caps` while it has a camera). Live camera controls reuse `lens`, `aspect`, `quality`, `torch`, `zoom`, and `stabilize` as reported by the phone.

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"camera","a":"request"}` | Ask the phone to start the webcam stream (starts immediately if foregrounded/running, else posts a notification). |
| shell → phone | `{"t":"camera","a":"stop"}` | Stop asking or stop the active stream. |
| shell → phone | `{"t":"camera","a":"set",…}` | Change any subset of `lens` (`"front"`\|`"wide"`\|`"main"`\|`"tele"`), `aspect` (`"4:3"`\|`"16:9"`), `quality` (`"720p"`\|`"1080p"`), `torch` (bool), `zoom` (float), `stabilize` (bool), `mirror` (bool). Phone applies it and pushes `status`. |
| shell → phone | `{"t":"camera","state":"ready","token":"<hex 32>","sid":N,"usb":bool}` | Answer to `start`: helper is armed and waiting for the camera socket. `usb`: the phone is on a USB cable and the shell ran `adb reverse` of the link's port, so the phone connects to 127.0.0.1 first (Wi-Fi jitters by tens of ms), then the link's own host. |
| shell → phone | `{"t":"camera","state":"live","device":"/dev/videoN","sid":N}` | `ffmpeg` is writing decoded frames into `/dev/videoN`. |
| shell → phone | `{"t":"camera","state":"stopped","reason":"…","sid":N}` | PC side ended (`stopped`, `closed`, `timeout`, `decoder`, `device`). |
| shell → phone | `{"t":"camera","err":"disabled"\|"deps"\|"device"\|"busy"}` | `start` refused on the PC side. |
| phone → shell | `{"t":"camera","a":"start","w":1440,"h":1080,"fps":30}` | Phone is about to stream (`w`×`h` encoded landscape size). |
| phone → shell | `{"t":"camera","a":"stop"}` | Phone stopped streaming. |
| phone → shell | `{"t":"camera","status":{…}}` | Phone camera capabilities and state (`state`, `error`, `lens`, `lenses`, `aspect`, `quality`, `w`, `h`, `fps`, `zoom`, `zoomMin`, `zoomMax`, `torch`, `hasTorch`, `stabilize`, `mirror`, `rotation`), pushed after `hello` and on every change. |
| phone → shell | `{"t":"camera","asking":bool,"reason"?}` | Whether the phone is waiting for the user to confirm the PC's `request` (a notification; it expires after a minute). `asking:false` with `reason:"notifications"`: the app's notifications are off, so the user has to open the webcam on the phone. |

The H.264 stream travels over a second WebSocket to `/iilink/1/camera` on the helper port (same pinned TLS certificate): the phone authenticates with `{"t":"hello","token":"<token>"}`, sends metadata `{"t":"meta","w":1440,"h":1080,"rot":0\|90\|180\|270,"fps":30,"mirror":bool}` (`mirror`: the phone's own switch; with ii tools the PC adds none, its sidebar switch sets the phone's), and streams binary frames `[u8 kind][u64 pts µs BE][Annex-B bytes]` (`kind` 0 = codec config, 1 = frame, 2 = key frame; helper requests key frames with `{"t":"key"}`), which the helper pipes into `ffmpeg` toward `/dev/videoN`.

## Wireless mirroring radio keep-awake

Needs `mirrorRadio` in both caps (always announced by the shell; enabled by default on the phone, controllable in Settings → Connection and PC link).

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"mirror","on":bool}` | `true` when any wireless scrcpy session starts (mirror, embed, record, or app window), `false` when the last one ends. Resent if `on` when the link reconnects and `caps` arrive. |

While `on` is `true`, the phone holds `WIFI_MODE_FULL_LOW_LATENCY` (plus a `WIFI_MODE_FULL_HIGH_PERF` fallback lock) and sends a tiny UDP keep-awake datagram (`iim\n`, 4 bytes) every 50 ms to the PC link host on its UDP discovery port (`helper.port`) until `on:false`, link loss, or a 3 h safety timeout. Because the datagram does not start with `iilink?`, the helper's discovery listener silently ignores it without logging or replying.

## Files

A file is a header, then its bytes as binary frames (the app sends 256 KiB each):

```
{"t":"file","id":N,"name":"photo.jpg","size":S,"purpose":"wallpaper","target":"desktop"|"lock"|"both"}
```

The helper writes the bytes to `<state>/incoming/<dev>-<id>.part` (0600) and, once `size`
bytes arrived, renames it and emits `{"ev":"file","dev","id","path","name","purpose","target"}`.
The shell moves or deletes it and answers `ok` / `err` with the same `id`. The helper
itself refuses with `err`: `bad_arg` (no size, or an invalid gallery name), `too_large`
(over 64 MiB), `write` (more bytes than announced, disk error). A new header drops an
unfinished file, and so does the connection closing. One file at a time per phone (the
phone serializes uploads).

### Fast lane

The phone's *Faster* transfers (cap `fileLane` on both sides; the shell always has it, the
phone while the setting is on): a file of at least 1 MiB moves on a TLS socket of its own
instead of the WebSocket, at the network's speed and up to 16 GiB (lane.rs, FileLane.kt).

- The lane connects to the link's TCP port and writes `IIL1` in the clear (a TLS
  ClientHello starts with `0x16`, so the helper tells the two apart by the first byte), then
  TLS under the same pinned certificate, then the 32-byte token. After that the bytes of
  the file as they are, in order, nothing else; TCP resends what is lost. A token is good
  once, for 15 s. No byte for 20 s ends the lane.
- A file from the phone ends with one byte back once it is on disk (`0` landed, `1`
  failed; the outcome itself comes over the WebSocket). The phone closes only after it:
  closing with the server's TLS session ticket unread makes its kernel reset the socket,
  and the reset discards whatever the helper had not read yet.
- **Phone → PC:** the header carries `"lane":true`. The helper starts the file as usual
  (`fileStart`, the 16 GiB limit instead of 64 MiB; never for `galleryThumb`) and answers
  `{"t":"lane","id":N,"token":"<64 hex>"}`; the phone sends the bytes down the lane, and
  everything else (`fileProgress`, `file`, the shell's `ok`/`err`) is as above. A phone
  that cannot reach the lane sends the header again without `lane` (up to 64 MiB), which
  withdraws the offer. An offer not taken in 15 s is dropped with `err` `timeout`.
- **PC → phone:** for a phone with `fileLane` in its `caps`, `sendFile` of a file of at
  least 1 MiB sends the header with `"lane":"<token>"` and no binary frames; the phone pulls
  the bytes over the lane (`fileSendProgress`), and `fileSent` follows once they are written. A phone that
  cannot reach it answers `{"t":"lane","id":N,"err":"connect"}` and gets the file over the
  WebSocket (up to 64 MiB), else `fileSendFailed`. The phone answers `ok`/`err` as before,
  `too_large` too when its storage cannot hold the file.

### Fast lane over UDP

TCP takes every lost packet for a full network and slows down. To a PC with the cap
`fileLaneUdp` the phone sends the file as UDP datagrams beside the lane instead (UdpLane.kt,
lane_udp.rs), at the rate the PC confirms, and sends again only what is missing. Phone → PC
only; over USB the lane stays TCP, as `adb reverse` carries nothing else. The header, the
token and the `ok`/`err` are those of the fast lane. The helper says it can (`laneUdp` in
`ready`) and the shell turns that into the cap.

The lane opens with `IIU1` instead of `IIL1`, then TLS and the token as above. Then:

1. Phone → PC: `u16`, the phone's UDP port.
2. PC → phone: `u16`, a port of the PC's for this file, then 16 bytes of key for the data and
   16 for the answers. Port 0: no UDP here, step 4 from byte 0.
3. The file goes over UDP while the lane stays open.
4. Only if UDP stops, phone → PC: `u64`, the position it goes on from, then the rest of the
   file on the lane. The position is never past what the PC has in order; what it already has
   is skipped.
5. PC → phone: one byte, `0` landed or `1` failed.

The phone gives up on UDP when no datagram is answered in 700 ms, or nothing is confirmed for
2 s. Until it hears the phone, the PC sends it empty answers, which opens the PC's firewall for
the way back without a rule of its own.

Numbers are big-endian. A datagram is `[u8 0xA8][u8 type][u64 number]`, the AEAD's associated
data, then the content sealed with AES-128-GCM and its tag. The nonce is four zero bytes and the
number, never used twice under one key: what is sent again takes a new number.

| Type | Way | Content |
| --- | --- | --- |
| 1 data | phone → PC | `[u32 chunk][u16 chunk size]`, then the bytes. Chunk `n` starts at `n × size`. |
| 2 probe | phone → PC | Zeros up to the size being tried: 1472 bytes (1452 on IPv6, or a VPN's MTU), then 1200. |
| 3 answer | PC → phone | `[u16 largest probe][u32 chunks in order from the start][u32 first chunk without room yet, 0 before any][u32 µs since the last datagram][u64 one past the highest number][u64 base]`, then one bit per number from the base, high bit first. Every number before the base arrived, or is older than the last 8192. |

An answer goes every 2 ms while data comes and every 50 ms otherwise. A lost one does not
matter: the next says all it did.

| `purpose` | Needs | The shell |
| --- | --- | --- |
| `share` | `iiTools.share.enable` | moves it to `~/Downloads` under its own name (`name (1).ext` when taken, mode 0644), then `target` `downloads` says so in a notification (Open / Show in folder), `shelf` adds it to the FileShelf, `ai` (images only) attaches it to the AI chat and opens it. |
| `clip` | `iiTools.clipboard.enable` | converts to `image/png` if needed, runs `wl-copy --type image/png`, then deletes it. |
| `contactPhoto` | `iiTools.phoneData.enable` | moves `<photo>.jpg` to `<state>/contacts/`. |
| `appIcon` | — | moves `<package>.png` to `<state>/icons/`, for the notifications. |
| `launcherIcon` | — | moves `<package>.png` (192 px, full bleed: an adaptive icon's safe zone fills it, unmasked) to `~/.cache/quickshell/phone_app_icons/iitools_<dev>/`, the Android Apps page's cache, which masks it to the chosen shape. Asked with `{"t":"get","what":"launcherIcons","pkgs":[…]}` (up to 64 per message; cap `launcherIcons`) for the listed apps that have none. |
| `screenshot` | `iiTools.screenshots.enable` | a phone screenshot: to `~/Pictures/Screenshots/Phone/<name>`, onto the clipboard, and into the screenshot preview. The other way the phone (cap `shots`) saves it to its gallery (Pictures/ii tools) with a notification. |
| `wallpaper` | `iiTools.wallpaper.enable` | moves it to the wallpapers folder as `phone-<date>-<name>`, then `Wallpapers.select` / `selectLockscreen`. `bad_arg` unless the name is an image, `busy` while one is being filed. |
| `galleryThumb` | `iiTools.gallery.enable` | handled by the helper itself (never emitted as `fileStart`/`file`): validates `^[0-9]{1,19}\.jpg$`, writes to `$XDG_CACHE_HOME/quickshell/phone_gallery/<dev>/thumbs/<name>` (default `~/.cache`, dirs 0700, files 0600, via `.part` + rename), replies `{"t":"ok","id"}`, and coalesces ids into `galleryThumbs` (at most every 100 ms per phone, flushed on disconnect). |
| `galleryFull` | `iiTools.gallery.enable` | handled by the helper itself (never emitted as `fileStart`/`file`): validates `^[0-9]{1,19}\.(jpg\|jpeg\|png\|webp\|gif)$`, writes to `$XDG_CACHE_HOME/quickshell/phone_gallery/<dev>/full/<name>` (dirs 0700, files 0600, via `.part` + rename), replies `{"t":"ok","id"}`, and emits `galleryProgress`, `galleryFile`, or `galleryAbort`. |

Actions in `iilink/1`, all toggles:

| Action | On while | Running it while on |
| --- | --- | --- |
| `lock` | the PC is locked | refused (`locked`): unlocking stays with the PC's own authentication |
| `lockAod` | locked with the AOD up | leaves the AOD for the lock screen, still locked |
| `oledSaver` | the desktop AOD is up (not locked) | leaves it; refused while locked |
| `mediaMode` | media mode is open | closes it |
| `scratchpad` | the scratchpad is shown | hides it |

Adding a message never needs a version bump: unknown `t` values are ignored on both
sides. Changing the meaning of an existing one does: that is `iilink/2`, on a new path.

## PC link (PC ↔ PC)

Two shells talk directly, helper to helper, on the same port and path: the PC that dials
sends `pcPair` or `pcAuth` as its first frame instead of a phone's `pair`/`auth`. The
phone only introduces them, once; after that it is not needed.

**Introduction (phone ↔ both shells):**

| Direction | Message | Meaning |
| --- | --- | --- |
| phone → shell B | `{"t":"pcPairOpen","id":N}` | Open a PC pairing window (2 min, one-time secret). |
| shell B → phone | `{"t":"pcPairInfo","id":N,"secret","fp","port","name","hosts":[…]}` or `{"t":"pcPairInfo","id":N,"err":"disabled"}` | What A needs to dial B. |
| phone → shell A | `{"t":"pcPairJoin","id":M,"fp","port","secret","name","hosts":[…]}` | Dial B and pair. `hosts`: where the phone reaches B first, then B's own list and tailnet. |
| shell A → phone | `{"t":"pcPairResult","id":M,"ok":true,"name"}` or `{"ok":false,"code":"unreachable\|certificate\|protocol\|bad_secret\|expired\|not_pairing\|disabled\|same_pc"}` | The outcome. |

`hello` carries `pcLinks: [fp…]` (the PCs already linked) and the cap `pcLink` while
*Settings → ii tools → Other PCs → Link with other PCs* is on.

**Between the helpers:**

| Direction | Frame | Meaning |
| --- | --- | --- |
| A → B (first) | `{"t":"pcPair","secret","name","fp","port","hosts","id","token"}` | `id`/`token`: the credential B will dial A with (A keeps its hash). |
| B → A | `{"t":"pcPaired","id","token","name","fp","port","hosts"}` | The credential A will dial B with. |
| either (first) | `{"t":"pcAuth","id","token"}` → `{"t":"pcAuthOk","name"}` or `{"t":"authErr","code"}` | Later sessions. Only the PC with the lower fingerprint dials back (backoff 2 s → 5 min, asleep while connected); an `unknown_device`/`bad_token` answer makes it forget the other. |
| both | `{"t":"pcHello","name","port","hosts"}` | On every session: name and addresses kept current. |
| both | `{"t":"pcUnpaired"}` | The other side unlinked: forget it. |
| both | `{"t":"clip","text"}` / `{"t":"clip","mime":"image/png","data":"<base64>"}` | Universal clipboard. The receiving helper writes an image to `<state>/pcclip/` and hands the shell the path. |

| both | `{"t":"shelf","items":[{id,name,image,video,thumb:"<base64 jpeg>"}]}` | The shelf, newest first (24 at most), on every change and on connect. `id` is the MD5 of the path. The receiving helper writes thumbnails to `<state>/pcshelf/<fp>/thumbs/` and hands the shell `thumbPath`. |
| both | `{"t":"shelfGet","id"}` → `file` (purpose `shelf`) or `{"t":"shelfGone","id"}` | A shelf file, only when the other PC drags or opens it. |
| both | `{"t":"file","id","purpose":"shelf\|put","name","size"}` + binary frames | A file: written to `<state>/pcshelf/<fp>/<purpose>/<id>/<name>` (the name stripped of folders), progress as `pcFileProgress`, then `pcMsg {t:"file",id,purpose,name,path}` or `{t:"fileFailed"}`. `put` (dropped on *Send to <PC>*) moves to Downloads and onto the shelf. Up to 4 GiB, read from disk only as fast as the socket drains (a bounded lane, messages first). |
| both | `{"t":"mediaHandoff","url","position","title","app"}` | Continue a web page playing on the other PC (the player's *Continue on* button, or `qs ipc call iiLink continueOnPc`). |

`pcHello` also carries `wake` (the LAN adapters), kept as the peer's `wake`, so either PC can
wake the other (`pcWake`). A phone asks any connected PC to wake another with
`{"t":"wakeFor","targets":[{mac,broadcast}]}` (cap `wakeRelay`), which is what makes Wake work
from away over Tailscale.

**Without the phone:** `pcPairOpen {code:true}` makes the secret a 6-digit code; one wrong
`pcPair` closes the window (`pcPairClosed`). `pcDiscover` broadcasts `iilink?` on the link's
port and answers `pcFound {list:[{fp,name,port,addr}]}`; both screens show the first 8 hex of
the fingerprint so a stranger answering the broadcast is caught.

The dialer pings every 60 s; a socket silent for 200 s is dropped. Each PC pins the other's
certificate fingerprint from the introduction. Credentials live in `<state>/pcs.json` (0600).

**Helper ↔ shell:** ops `pcPairOpen {req}`, `pcPairJoin {req,fp,hosts,port,secret,name}`,
`pcSend {pc: fp|"*", m}`, `pcUnpair {pc}`, `pcSendFile {pc,path,id,purpose,name?}`, `pcShelf {items}`,
`pcWake {pc}`, `wake {targets}`, `pcDiscover`, `pcPairClose`, `config {pcLink: bool}` (off until the shell says);
events `pcPeers {list:[{fp,name,hosts,pairedAt,lastSeen}]}`, `pcConnected {pc,name}`,
`pcDisconnected {pc}`, `pcPairOpen {req,secret,fp,port,name,hosts | err}`,
`pcPaired {pc,name,req?}`, `pcPairFailed {req,code}`, `pcMsg {pc,m}`, `pcFileProgress {pc,id,p}`,
`pcFileSent {pc,id,ok}`, `pcPairClosed {reason}`, `pcFound {list}`, `pcWoke {pc,ok}`, `woke {ok}`.

## Helper ↔ shell (stdin/stdout NDJSON)

| Helper → shell | |
| --- | --- |
| `{"ev":"ready","port","fp","name","addrs":[…],"wake":[{iface,mac,broadcast,wifi}],"discovery":bool,"laneUdp":true}` | Listening. `wake`: the LAN adapters, wired first. `laneUdp`: this helper takes files over UDP, so the shell adds `fileLaneUdp` to its caps. |
| `{"ev":"peers","list":[{id,name,model,pairedAt,lastSeen}]}` | At start and on every change. |
| `{"ev":"pairing","url","qr":["0101…",…],"expires":ms}` | A pairing window opened. |
| `{"ev":"paired","dev":{id,name,model}}` | Sent after `peers`, before `pairingEnd`. |
| `{"ev":"pairingEnd","reason":"paired"\|"cancel"\|"timeout"}` | |
| `{"ev":"connected","dev","addr","name","model"}` / `{"ev":"disconnected","dev"}` | |
| `{"ev":"msg","dev","m":{…}}` | A message from an authenticated phone. |
| `{"ev":"fileStart","dev","id","name","size","purpose","target"}` | A file header was accepted; bytes follow. |
| `{"ev":"fileProgress","dev","id","received"}` | At most every 1 % and 150 ms. |
| `{"ev":"fileSendStart","dev","id","size"}` | A `sendFile` was taken, before its first byte. |
| `{"ev":"fileSendProgress","dev","id","sent","size"}` | A file on its way to a phone over a lane, at most every 250 ms. Over the WebSocket (small files) there is none. |
| `{"ev":"fileAbort","dev","id"}` | A file dropped before its end (bad chunk, new header, socket closed). |
| `{"ev":"file","dev","id","path","name","purpose","target"}` | A file arrived whole (see *Files*). |
| `{"ev":"galleryThumbs","dev","ids":[…]}` | Coalesced `galleryThumb` item ids (numbers), at most every 100 ms per phone and flushed on disconnect. |
| `{"ev":"galleryProgress","dev","id","received","size"}` | `galleryFull` progress (`id` is the item id), at most every 1 % and 150 ms. |
| `{"ev":"galleryFile","dev","id","path"}` | A `galleryFull` file landed in the gallery cache (`id` is the item id). |
| `{"ev":"galleryAbort","dev","id"}` | A `galleryFull` transfer dropped before its end (`id` is the item id). |
| `{"ev":"camera","dev","sid","token"}` | Helper armed a camera session and generated a one-time socket token. |
| `{"ev":"cameraLive","dev","sid","w","h","sink"}` | The camera is up: the writer started on the first key frame (`w`×`h` the session's size after rotation; `sink` `v4l2` or `pipewire`). Once per session. |
| `{"ev":"cameraEnd","dev","sid","reason"}` | Camera helper session ended once per armed session (`stopped`\|`closed`\|`timeout`\|`decoder`\|`device`). |
| `{"ev":"error","code"?,"msg"}` | E.g. `code: "port"` when the port is taken. |

| Shell → helper | |
| --- | --- |
| `{"op":"pair"}`, `{"op":"pairCancel"}` | |
| `{"op":"unpair","id"}` | Also tells the phone `unpaired`, closes it, and removes `<cache>/quickshell/phone_gallery/<id>/`. |
| `{"op":"send","dev":"<id>"\|"*","m":{…}}` | |
| `{"op":"kick","dev"}` | Close a connection. |
| `{"op":"sendFile","dev","id","path","name"?,"purpose","delete"?}` | A file to a phone: the same `file` header and binary frames, the other way. `fileSent` / `fileSendFailed` with the id once queued; `delete` removes the file then. |
| `{"op":"cancelFile","dev","id"}` | Gives up a `sendFile` going over a lane; `fileSendFailed` follows. |
| `{"op":"camera","a":"arm","dev","sid","device":"/dev/videoN","mirror":bool,"rotate":0\|90\|180\|270}` or `{…,"sink":"pipewire"}` | Arm a session (one at a time; a new one ends the old with `stopped`). v4l2: `ffmpeg -f h264 -i pipe:0 … -f v4l2 <device>`, plus the PipeWire node below fed the same pictures on a queue of its own (best effort: it may drop pictures or die without ending the session), because a loopback device with `exclusive_caps=1` is output-only until written and sends no uevent when it turns into a camera, so WirePlumber never makes it a source and PipeWire apps (Firefox, OBS, the camera portal) would not see it; skipped when `pw-dump` already lists a `Video/Source` with that `api.v4l2.path`; a size the device refuses (an app holds it) is scaled and padded into the old one. PipeWire: `gst-launch-1.0 fdsrc ! rawvideoparse ! videoconvert ! pipewiresink mode=provide` with `media.class=Video/Source`, `media.role=Camera`, node `ii-tools-camera`. `rotate` adds to the phone's `rot`. Two stages: the decoder (`ffmpeg`, H.264 → raw I420 at the session's size, turned, mirrored, fitted) restarts on any picture change; the writer (the device or the node) stays open the whole session and repeats the last picture every 200 ms while none comes, so the camera never vanishes; a writer that ends anyway (an app opening the device) is opened again at the same size, and only the third end in 30 s ends the session with `device`. The writers' and the decoder's errors go to the shell's log (`camera writer: …`, `camera decoder: …`). The first picture fixes the size; a later aspect or turn is fitted into it. A dropped socket has 20 s to reconnect with the same token (the phone retries by itself); `{"t":"bye"}` on the socket ends at once. |
| `{"op":"camera","a":"config","mirror":bool,"rotate":0\|90\|180\|270}` | Update `ffmpeg` mirror/rotation live (restarts `ffmpeg`). |
| `{"op":"camera","a":"stop"}` | Stop the armed/running camera helper session. |
| `{"op":"mic","a":"arm","dev","sid"}` / `{"op":"mic","a":"stop"}` | The phone's microphone session (see Microphone). |

`peers` always comes before `pairingEnd`: the shell keeps the helper alive only while a
phone is paired or a pairing is open, and must never see neither.

The shell also exposes `qs -c ii ipc call iiLink pair|cancelPairing|unpair <id>|status`.

## Microphone

The phone as a PC microphone: a PipeWire source `ii-tools-mic` ("ii tools microphone", `media.class=Audio/Source`) that every app lists and `PhoneMicService` / EasyEffects take as an input. Cap `mic` on both sides: the shell puts it in `hello.caps` while `iiTools.mic.enable` is on, the phone puts it in `caps` while it has a microphone. `iiTools.mic.useDroidcam` keeps the old scrcpy / DroidCam backends instead.

The audio is raw PCM, not a codec: 48 kHz mono `s16le` is 768 kbit/s, nothing for Wi-Fi or a cable, and no encoder or decoder adds a frame of delay. It travels like the webcam's video: a second WebSocket on the link's port at `/iilink/1/mic`, authenticated by a one-time token from a shell `arm`. The first text message is `{"t":"hello","token":"…"}`, then `{"t":"meta","rate":48000}` (8000–48000), then binary messages of whole 16-bit samples (the phone sends 20 ms each). `{"t":"bye"}` ends the session at once. A dropped socket has 20 s to reconnect with the same token; the source stays up, silent, meanwhile. The helper queues about 240 ms for `pw-cat` and drops the rest, so a stalled reader costs a click and never a growing delay. The source appears with the first chunk and goes away with the session.

| Direction | Message | |
| --- | --- | --- |
| shell → phone | `{"t":"mic","a":"request"}` | Ask the phone to start (starts at once with its Mic screen open, else posts a notification). |
| shell → phone | `{"t":"mic","a":"stop"}` | Stop asking or stop the stream. |
| shell → phone | `{"t":"mic","state":"ready","token":"<hex 32>","sid":N}` | Answer to `start`: the helper is armed and waits for the socket. |
| shell → phone | `{"t":"mic","state":"live","sid":N}` | The source exists and audio is flowing into it. |
| shell → phone | `{"t":"mic","state":"stopped","reason":"…","sid":N}` | PC side ended (`stopped`, `closed`, `timeout`, `device`). |
| shell → phone | `{"t":"mic","err":"disabled"\|"busy"}` | `start` refused on the PC side. |
| phone → shell | `{"t":"mic","a":"start"}` | The phone is about to stream. |
| phone → shell | `{"t":"mic","a":"stop"}` | The phone stopped. |
| phone → shell | `{"t":"mic","err":"permission"\|"mic"\|"network"\|"offline"\|"timeout"}` | The phone could not start or lost the stream; the shell shows it and ends the session. |
| phone → shell | `{"t":"mic","status":{"state","error","muted","rate"}}` | Pushed after `hello` and on every change. |
| phone → shell | `{"t":"mic","asking":bool,"reason"?}` | As the webcam's: the phone waits for the user to confirm the PC's `request`; `reason:"notifications"` when it cannot ask. |

Helper op: `{"op":"mic","a":"arm","dev","sid"}` arms a session (one at a time; a new one ends the old with `stopped`) and answers `{"ev":"mic","dev","sid","token"}`; `{"op":"mic","a":"stop"}` ends it. Events: `micLive` (`rate`) at the first chunk, `micEnd` (`reason`) exactly once. The source is `pw-cat --playback --raw` into a node, so there is no kernel module, no null sink and nothing for the shell to route.

## Web access

The listener has two modes. Behind Tailscale Serve it is the plain one described next. With `{"op":"web","a":"start","mode":"local","name":"<name>","port":47211,"setupPort":47212,"dir":"<webDir>"}` it is HTTPS on every interface at `https://<name>.local:<port>`, with a certificate the helper makes and keeps in `<state-dir>/webtls/<name>/` (`webtls.rs`) and a name it answers itself over mDNS (`mdns.rs`). The routes, cookies and messages are the same in both.

- `up` then carries `mode`, `origin`, `fingerprint` (SHA-256 of the root, hex) and `certExpires`; `error` carries `code`: `badName`, `certBroken` (never replaced silently: `{"op":"web","a":"certReset","name"}` does it), `cert` or `port`.
- `{"ev":"webName","state":"ok"|"taken"|"off","by","msg"}`: whether the name could be announced; `taken` when another address already answers for it.
- `pair` opens a 15-minute window and, only while it lasts, a plain HTTP server on `setupPort` (`websetup.rs`) with the installation guide (`webDir/setup/`), `/info.json`, `/ca.mobileconfig` and `/ca.crt`. `{"ev":"webSetup","urls":[…],"err"}` says where it is; an empty list, that it closed. It never serves `/web/v1`, and never shows the fingerprint: that is only on the PC's screen.
- `{"ev":"webStep","step":"opened"|"profile"|"trusted"}`: how far the device being paired got, each once per window and never back. `opened`: the guide's page; `profile`: the certificate file; `trusted`: the guide's test image or an unpaired `/web/v1/session` arrived over the app's address, so the name, the network and the certificate work (behind Tailscale, only this one). Settings shows the matching step.
- The root's key signs one intermediate and is dropped. Both authorities carry critical name constraints: only `<name>.local`, no IP address.
- Connections without a session: at most 48, and 16 per address.

A plain HTTP/1.1 and WebSocket listener on `127.0.0.1:<port>` (default 47211), started only while web access is on (`{"op":"web","a":"start",…}`). Tailscale Serve terminates HTTPS in front of it; the native TLS port (47210), `peers.json`, `conns`, and Android pairing are unchanged. Web devices live in `webpeers.json` (0600, `[{id, name, model, tokenHash, pairedAt, lastSeen}]`, bare `id`) and use `web:<id>` ids everywhere on the shell wire. One-shot removal while stopped: `ii_link web-unpair --state-dir DIR --id web:<id>`.

Limits: 16 KiB headers, 4 KiB request body, 10 s request read timeout, 10 s response write timeout (60 s for static files), 32 open web connections, `Transfer-Encoding` rejected, `Connection: close` on HTTP responses. Every HTTP response sends `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, the strict CSP (`default-src 'self'; img-src 'self' blob: data:; media-src 'self' blob:; style-src 'self' 'unsafe-inline'; connect-src 'self'; worker-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'`), and `Cache-Control: no-store` (`public, max-age=31536000, immutable` only for hashed static files under `/assets/`, never `sw.js` or `index.html`). `Host` must match an allowed origin's `host[:port]` (case-insensitive, default ports 80/443 equal to absent), else `421`; `POST` and WebSocket upgrades require an allowed `Origin`, else `403`.

| Route | Behavior |
| --- | --- |
| `GET`/`HEAD /…` | Static files from `dir` (canonicalized inside `dir`, percent-decoded, `..` and symlinks outside refused). Unknown paths without an extension fall back to `index.html`; with an extension, `404`. |
| `POST /web/v1/pair` | Body `{"name","model"}`. Open window only (`409 {"err":"not_pairing"}` otherwise); same browser's provisional cookie replaces its pending request; up to 4 pending (`429 {"err":"busy"}`). Replies `200 {"code":"482 913","expires":ms}` and sets `__Host-ii-pair`. |
| `GET /web/v1/pair` | Long-polls up to 25 s for `{"state":"pending"\|"approved"\|"refused"\|"expired"}`. `approved` issues `__Host-ii-web` (`Max-Age=34560000`) and re-sets `__Host-ii-pair` with `Max-Age=120` so a lost response can be polled again until the session cookie is first used (on `/web/v1/session` or `/web/v1/events`) or the 60 s window ends; `refused`/`expired` clear `__Host-ii-pair`. An approved peer whose session is never used within 60 s is revoked. |
| `GET /web/v1/session` | `200 {"id":"web:<id>","name","host"}` with a valid `__Host-ii-web` cookie, else `401 {"err":"no_session"}`. |
| `POST /web/v1/logout` | Revokes the session's peer, closes its sockets (events with `4003` and any media sockets), clears `__Host-ii-web`, replies `204`. |
| `GET /web/v1/events` | Checks session (`401` before upgrade), `Origin`, and `Sec-WebSocket-Version: 13`, then upgrades to `iilink/1` (no `auth` frame). A newer tab closes the older socket with `4001` (`replaced`); revoking closes with `4003` (`revoked`). |
| `GET /web/v1/screen` | Media WebSocket matching `/iilink/1/screen` (8 MiB message, 4 MiB frame). Same `Host`/`Origin`/session checks before upgrade; does not count as or replace `/web/v1/events`. First message within 5 s is `{"t":"hello","token":"…"}`, accepted only if the armed slot's `dev` matches the cookie's `web:<id>` (native `/iilink/1/*` sockets refuse `web:` slots). UDP (`udp`/`udpAudio`) and HEVC are never used on web sessions. |
| `GET /web/v1/camera` | Media WebSocket matching `/iilink/1/camera` (same upgrade checks, limits, and `dev` matching as `/web/v1/screen`). |
| `GET /web/v1/mic` | Media WebSocket matching `/iilink/1/mic` (same upgrade checks, limits, and `dev` matching as `/web/v1/screen`). |

Web screen flow control: because the helper's TCP terminates at Tailscale Serve, `TCP_NOTSENT_LOWAT` does not see the real network. The client sends `{"t":"got","bytes":N}` on `/web/v1/screen` with the cumulative binary bytes received on that connection (at most every 50 ms; values decreasing or exceeding sent bytes are ignored). The helper pauses video sends when in-flight bytes would exceed `bitrate/8 × 0.3 s` (clamped 128 KiB–4 MiB), always allowing one frame when no video is in flight; audio does not wait for the window and `pong` stays ordered in the video queue. A window blocked for 5 s without a new `got` drops the connection (10 s reconnect grace). Revoke, `POST /web/v1/logout`, and `{"op":"web","a":"stop"}` close that device's media sockets and end its sessions (`screenEnd`/`cameraEnd`/`micEnd` emitted once).

Inbound frames on `/web/v1/events` pass a strict allowlist before reaching the shell (everything else is silently dropped): `cmd` (the 29 contract actions, never `unlockBio` or `modeAction`), `ping`, `sub`/`unsub` (`perf`, `display`, `focus`, `voice`, `clipHistory`), `get` (`apps`, `appIcons`, `timers`, `clipHistory`, `clipThumbs`), `icons`, `pad`, `kbd`, `present`, `draw`, `screen`, `camera`, `mic`, `file` (`share`, `clip`, `wallpaper` only; no `lane`), and `caps`. `send` routes `web:<id>` and `web:*` to web sockets (`*` stays phones only); `sendFile` to `web:<id>` always sends over WebSocket.

| Shell → helper | |
| --- | --- |
| `{"op":"web","a":"start","port":47211,"dir":"…","origins":["https://…"]}` | Start listener, update `dir`/`origins` on the same port, or rebind on a new port. |
| `{"op":"web","a":"stop"}` | Close listener, all web sockets, and any open pairing window. |
| `{"op":"web","a":"pair"}` / `{"op":"web","a":"pairCancel"}` | Open (5 min) or cancel a web pairing window. |
| `{"op":"web","a":"approve"\|"refuse","req":"<id>"}` | Approve (closing the window as `paired` and expiring other requests) or refuse one pending request. |
| `{"op":"web","a":"revoke","id":"web:<id>"}` | Remove a web peer and close its socket with `4003` (`revoked`). |

| Helper → shell | |
| --- | --- |
| `{"ev":"web","state":"up","port":N}` / `{"ev":"web","state":"down"}` / `{"ev":"web","state":"error","msg"}` | Listener state (bind errors never exit the helper). |
| `{"ev":"webPeers","list":[{id,name,model,pairedAt,lastSeen}]}` | At startup (after `pcPeers`) and on every change; `id` prefixed `web:`. |
| `{"ev":"webPairing","expires":ms}` / `{"ev":"webPairingEnd","reason":"cancel"\|"timeout"\|"paired"}` | |
| `{"ev":"webRequest","req","name","model","code"}` / `{"ev":"webRequestGone","req"}` | |
| `{"ev":"webConnected","dev":"web:<id>","name","model"}` / `{"ev":"webDisconnected","dev":"web:<id>"}` | |

## Routines: the shell's actions for the phone, and the phone's for the shell

Needs `remote` in the shell's caps; the shell announces `modeActions`, the phone `ctl`.

| Direction | Message | Meaning |
|---|---|---|
| phone → shell | `{"t":"get","what":"modeActions"}` | Asks for the catalog of Modes & Routines actions (the app asks on every `hello`, and keeps the last answer so rules can be edited with the PC off). |
| shell → phone | `{"t":"modeActions","list":[{id,label,icon,category,categoryLabel,form,choices?}]}` | The registry of the shell's own Modes actions, minus those that would hand the phone a shell (`shell`, `launch`, `closeApps`, `hyprland`, `file`, `wallpaper`, `suspend`, EasyEffects…) and those not available on this machine. `form` says how the value is entered: `none`, `switch` (bool), `choice` (`choices: [{v,l}]`), `percent` (0–100), `kelvin`, `volume` (`{level,muted}`), `workspace` (`{action:"go",target,back}`), `text`. `mode` and `routine` are `choice` with the ids (a bare id; `""` stops the active mode). |
| phone → shell | `{"t":"cmd","id":n,"a":"modeAction","arg":{"type":"brightness","value":40}}` | Runs one action exactly as a mode would (`Modes.applyActions`); `{type, value}` is a mode's action verbatim. Replies `ok`, or `err` with `unavailable` / `failed` / `unknown_action`. |
| shell → phone | `{"t":"act","a":"ctl","kind":"dnd"\|"ringer"\|"volume"\|"torch"\|"brightness"\|"rotate"\|"media"\|"notify"\|"speak"\|"vibrate"\|"ring",…}` | What the PC's routines do on the phone (the Modes "Phone control" action). Fields by kind: `dnd{on}`, `ringer{mode}`, `volume{stream:"media"\|"ring"\|"alarm"\|"call",level}`, `torch{on}`, `brightness{level}`/`{auto:true}`, `rotate{auto}`, `media{cmd}`, `notify{title,text}`, `speak{text}`, `vibrate{ms}`. Skipped when the phone lacks the permission (brightness and rotation need "change system settings", silent needs Do Not Disturb access) or the user turned the feature off (cap `ctl` is then not announced). |

