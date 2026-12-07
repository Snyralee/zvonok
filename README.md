<p align="center">
  <img src="docs/images/icon.png" width="112" alt="Bell app icon">
</p>

<h1 align="center">Bell</h1>

<p align="center">
  School timetable on your iPhone home screen: the current lesson, time to the bell and what's next.<br>
  Widgets, Live Activity, lesson notifications and Shortcuts. Works offline, no accounts.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-16%2B-000000?logo=apple" alt="iOS 16+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift · SwiftUI">
  <a href="https://github.com/Snyralee/zvonok/actions/workflows/build.yml"><img src="https://github.com/Snyralee/zvonok/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="https://github.com/Snyralee/zvonok/releases"><img src="https://img.shields.io/github/v/release/Snyralee/zvonok?include_prereleases&label=release" alt="Release"></a>
  <img src="https://img.shields.io/badge/languages-EN%20%C2%B7%20RU-4C6EF5" alt="English · Russian">
</p>

<p align="center">
  <b>English</b> · <a href="README.ru.md">Русский</a>
</p>

<p align="center">
  <a href="#install-with-altstore">Install</a> ·
  <a href="#schedule-files">Schedule files</a> ·
  <a href="#widgets">Widgets</a> ·
  <a href="#live-activity-and-shortcuts">Live Activity and Shortcuts</a> ·
  <a href="#build-it-yourself">Build it yourself</a>
</p>

<p align="center">
  <img src="docs/images/en-today.png" width="200" alt="Today">
  <img src="docs/images/en-week.png" width="200" alt="Week">
  <img src="docs/images/en-editor.png" width="200" alt="Editor: one-day changes">
  <img src="docs/images/en-settings.png" width="200" alt="Settings">
</p>

> [!NOTE]
> **This is a beta.** It has been tested on a real device only on iOS 16 (iPhone X).
> On iOS 18 and iOS 26 it has only been built and tested in simulators in CI.

## What it does

| | |
|---|---|
| **Today** | The current lesson with a ring counting down to the bell, the next lesson and the whole day with breaks. |
| **Week** | Any day of the week at a glance, with one-day changes marked. |
| **Editor** | Edit bells and lessons in the app, or change a single date: replace or cancel a lesson, add one, move it to another room, switch the day to a shortened bell schedule, or cancel the whole day. |
| **Home screen widgets** | Small, medium and large. The large one shows the rest of the day; on iOS 17+ it has ‹ › buttons to look at other days. |
| **Lock Screen widgets** | Circular, rectangular and inline (iOS 16+). |
| **Live Activity** | The lesson and a live timer to the bell on the Lock Screen (iOS 16.1+). |
| **Notifications** | When a lesson starts or 1–10 minutes before (with the room) and, if you want, at the end of a lesson. Planned 7 days ahead; nothing for cancelled lessons, days off and holidays. |
| **Shortcuts** | Start or stop the Live Activity, get the current lesson as text, refresh everything from an automation. |
| **Your data** | Two JSON files you write once and import. Export, templates, and a History of the last 20 versions of each file. |
| **Looks** | Light, dark or automatic theme with six accent colors, for the app and the widgets. Liquid Glass on iOS 26. English and Russian. |

## Install with AltStore

Bell is not in the App Store. You install it yourself with [AltStore](https://altstore.io) and a free Apple ID.
These steps are for Windows; on a Mac use AltServer for macOS instead.

1. **Install iTunes and iCloud from Apple's website**, not from the Microsoft Store: AltServer does not work
   with the Microsoft Store versions.
2. **Install AltServer** from [altstore.io](https://altstore.io) and start it. It lives in the system tray.
3. Connect the iPhone with a cable, unlock it and tap **Trust**. In iTunes, open the iPhone and turn on
   **Sync with this iPhone over Wi-Fi** (AltStore needs it later to renew apps without the cable).
4. In the AltServer tray menu choose **Install AltStore → your iPhone** and sign in with your Apple ID.
5. On the iPhone: **Settings → General → VPN & Device Management** → trust your Apple ID.
   On iOS 16 and later also turn on **Settings → Privacy & Security → Developer Mode** (the iPhone restarts).
6. **Add the Bell source** in AltStore: **Sources → +** and paste

   ```
   https://raw.githubusercontent.com/Snyralee/zvonok/main/altstore/source.json
   ```

   Then open Bell in the source and tap **Free** to install it. AltStore shows new versions there too.

   Or download `Zvonok.ipa` from [Releases](https://github.com/Snyralee/zvonok/releases) and install it
   with **My Apps → +** in AltStore.

### Renewal every 7 days

Apps signed with a free Apple ID stop opening after 7 days. AltStore renews them automatically
in the background when:

- AltServer is running on the computer,
- the iPhone and the computer are on the same Wi-Fi network,
- Wi-Fi sync is on in iTunes (step 3).

You can always renew by hand: **AltStore → My Apps → Refresh All**. If an app has expired, your schedule
is not lost: refresh it and it opens again with all the data.

> [!IMPORTANT]
> **Free Apple ID limits**
> - Signatures last **7 days**, see above.
> - At most **3 sideloaded apps** at a time, and AltStore itself is one of them.
> - At most **10 App IDs in 7 days**. Bell uses **2** (the app and its widget extension).
> - **No push notifications.** The Live Activity can't update itself at a bell; see
>   [Live Activity and Shortcuts](#live-activity-and-shortcuts).
>
> AltStore changes the bundle ID and the App Group when it signs the app. Bell finds its App Group by itself,
> so widgets and the app share data without any setup. **Settings → Diagnostics** shows what it found.

## Schedule files

Bell reads two files: **`bells.json`** (when lessons start and end) and **`lessons.json`** (what lessons there are).
You write them once per school year; one-day changes can go into `lessons.json` or be made in the app's editor.

```mermaid
flowchart LR
    B["bells.json<br>bell times, presets,<br>school year, holidays"] --> I(["Import in Bell"])
    L["lessons.json<br>subjects, week,<br>one-day changes"] --> I
    I --> A["App"] & W["Widgets"] & LA["Live Activity"] & N["Notifications"]
```

**Getting started.** On first launch Bell offers **Import an example** (to try it) and
**Download bells template** / **Download lessons template** (to start your own). Ready-made examples are in [`Examples/`](Examples):
[bells](Examples/bells.example.en.json) and [lessons](Examples/lessons.example.en.json)
(Russian: [bells](Examples/bells.example.ru.json), [lessons](Examples/lessons.example.ru.json)).

**Importing.** **Settings → Data → Import file…**, or open a `.json` file from Files, Telegram, Mail and so on
and choose **Bell** in the share sheet. The type is detected by the `"type"` field, so the file names don't matter.
Before the import Bell shows what it found and every problem:

- **errors** block the import: invalid JSON, no `type`, a bad time, overlapping bells, an unknown preset…
  The message says where: `bells[3]`, `changes[0].lessons[1]`.
- **warnings** let you import anyway: a lesson number that has no bell, an unknown SF Symbol, a `short` longer than 2 characters.

Each import and each save in the editor keeps the previous version in **History** (20 versions per file).
When you import `lessons.json` again and both the app and the file have one-day changes, Bell asks:
**Keep my changes**, **Take changes from the file** or **Delete all changes**.
**Export** shares both current files, with all changes made in the app.

### Common rules

- UTF-8 JSON. Every file has `"type"` and `"version": 1`.
- Time is `"HH:mm"`, 24-hour: `"8:10"` and `"08:10"` both work, minutes always have two digits.
- Dates are `"YYYY-MM-DD"`. Times and dates are in the iPhone's time zone.
- Weekday keys: `mon`, `tue`, `wed`, `thu`, `fri`, `sat`, `sun`.
- Lesson numbers `n` are whole numbers from **0**. Lesson **0** is a *zero period* (before the first lesson).

### `bells.json`

A short but complete file:

```json
{
  "type": "bells",
  "version": 1,
  "title": "Example School",
  "bells": [
    { "n": 1, "start": "09:00", "end": "09:40" },
    { "n": 2, "start": "09:50", "end": "10:30" },
    { "n": 3, "start": "10:50", "end": "11:30" }
  ]
}
```

Breaks are the gaps between lessons: here 10 and 20 minutes. They are not written anywhere.

<details>
<summary><b>All <code>bells.json</code> fields</b></summary>

| Field | Required | What it is |
|---|---|---|
| `type` | yes | Always `"bells"`. |
| `version` | yes | Always `1`. |
| `title` | no | A name shown in the app, e.g. `"Example School, morning shift"`. |
| `bells` | yes | The usual bell grid: an array of `{ "n", "start", "end" }`. |
| `weekdayOverrides` | no | A different grid for some weekdays: `{ "sat": [ …grid… ] }`. |
| `presets` | no | Named grids for special days: `{ "Short day": [ …grid… ] }`. A one-day change can switch a date to a preset. |
| `schoolYear` | no | `{ "start": "2026-09-01", "end": "2027-05-26" }`. Outside it Bell shows summer holidays. |
| `holidays` | no | An array of `{ "from", "to", "title" }` (a period, both days included) or `{ "date", "title" }` (one day). `title` is required. |

**A grid** is an array of `{ "n": 1, "start": "09:00", "end": "09:40" }`:

- `start` is earlier than `end`;
- `n` goes up and the lessons don't overlap;
- a grid can't be empty.

**The zero period.** Put `{ "n": 0, … }` in the grid, and Bell shows it only on days where `lessons.json`
has a lesson with `"n": 0`. On other days the day starts with lesson 1.

**Which grid is used** on a date, the first that exists:
the date's own `bells` in `changes` → its `bellsPreset` → `weekdayOverrides` for that weekday → `bells`.

The full example: [`Examples/bells.example.en.json`](Examples/bells.example.en.json).
</details>

### `lessons.json`

```json
{
  "type": "lessons",
  "version": 1,
  "title": "Class 10B",
  "subjects": {
    "phys": { "name": "Physics", "short": "Ph", "symbol": "atom", "room": "312" },
    "alg":  { "name": "Algebra", "symbol": "function" },
    "pe":   { "name": "PE", "room": "Gym" }
  },
  "week": {
    "mon": [ "alg", "phys", { "subject": "alg", "room": "214", "note": "test" } ],
    "tue": [ "phys", null, "pe" ],
    "wed": [ { "n": 0, "subject": "Homeroom", "room": "105" }, "alg", "alg" ]
  }
}
```

Here Monday has lessons 1–3, Tuesday has Physics at 1 and PE at 3 (lesson 2 is free),
Wednesday starts with a zero period. Thursday to Sunday are days off.

<details>
<summary><b>All <code>lessons.json</code> fields</b></summary>

| Field | Required | What it is |
|---|---|---|
| `type` | yes | Always `"lessons"`. |
| `version` | yes | Always `1`. |
| `title` | no | E.g. the class name. |
| `subjects` | no | A dictionary of subjects, so the week can say `"phys"` instead of repeating details. |
| `week` | yes | Lessons for each weekday. A missing or empty day is a day off. |
| `changes` | no | One-day changes, see below. |

**A subject** (`"phys": { … }`):

| Field | Required | What it is |
|---|---|---|
| `name` | yes | The full name: `"Physics"`. |
| `short` | no | 1–2 characters for the small tile. By default the first letter of `name`. |
| `symbol` | no | An [SF Symbol](https://developer.apple.com/sf-symbols/) name for the tile, e.g. `"atom"`, `"function"`, `"globe"`. Unknown names fall back to `short` (with a warning). |
| `room` | no | The usual room. |
| `teacher` | no | The teacher. |

**A day** is an array. Each item is one of:

- `"phys"`: a subject key, or just a name like `"Homeroom"` that is not in `subjects`;
- `{ "subject": "phys", "n": 3, "room": "214", "teacher": "…", "note": "test" }`: only `subject` is required,
  `note` is shown next to the lesson;
- `null`: a free period. It takes a number, so the next lesson moves down by one.

Without `n`, a lesson takes the number after the previous item (the first one is 1).
Write `"n"` to skip numbers or to add a zero period. Numbers in a day must not repeat.

**Room:** the lesson's `room`, otherwise the subject's `room`, otherwise none.

The full example: [`Examples/lessons.example.en.json`](Examples/lessons.example.en.json).
</details>

### One-day changes: `changes`

A list in `lessons.json`, one entry per date. The editor in the app writes the same entries.

```json
"changes": [
  {
    "date": "2026-12-14",
    "lessons": [
      { "n": 3, "action": "replace", "subject": "Chemistry", "room": "301" },
      { "n": 6, "action": "cancel" },
      { "n": 8, "action": "add", "subject": "Class meeting", "start": "14:55", "end": "15:35" }
    ]
  },
  { "date": "2026-12-15", "bellsPreset": "Short day" },
  { "date": "2026-12-18", "cancelDay": true },
  {
    "date": "2026-12-22",
    "bells": [ { "n": 1, "start": "10:00", "end": "10:40" }, { "n": 2, "start": "10:50", "end": "11:30" } ],
    "lessons": [ { "n": 2, "action": "room", "room": "401" } ]
  }
]
```

<details>
<summary><b>All <code>changes</code> fields</b></summary>

| Field | Required | What it is |
|---|---|---|
| `date` | yes | `"YYYY-MM-DD"`. Each date appears only once. |
| `cancelDay` | no | `true`: no lessons that day. All other fields are ignored. |
| `bellsPreset` | no | The name of a preset from `bells.json` for this date. |
| `bells` | no | A grid just for this date. Wins over `bellsPreset`. |
| `lessons` | no | Changes to single lessons, see below. |

**Lesson changes**, `{ "n": …, "action": … }`:

| `action` | Fields | What it does |
|---|---|---|
| `replace` | `subject`, optional `room`, `teacher` | Another lesson instead of lesson `n`. Marked *changed*. |
| `room` | `room` | The same lesson in another room. |
| `cancel` | — | Lesson `n` is cancelled: shown struck out. |
| `add` | `subject`, optional `room`, `teacher`, `start`, `end` | A new lesson `n`. Needs `start` and `end` when the day's grid has no bell `n`. Must not overlap other lessons. |

- `replace`, `room` and `cancel` need lesson `n` to exist in that day's `week`.
- `note` is not used in changes (Bell warns about it).
- Changes older than 30 days are deleted automatically.
</details>

## Widgets

<table>
  <tr>
    <td valign="top" width="50%">
      <img src="docs/images/en-widget-small.png" width="170" alt="Small widget"><br><br>
      <img src="docs/images/en-widget-medium.png" width="360" alt="Medium widget">
    </td>
    <td valign="top" width="50%">
      <img src="docs/images/en-widget-large.png" width="360" alt="Large widget">
    </td>
  </tr>
</table>

Add them like any widget: touch and hold the home screen → **+** → **Bell**. Lock Screen widgets
(circular, rectangular, inline) are added in the Lock Screen editor.

**What a widget shows depends on the time of day:**

| Mode | When | What you see |
|---|---|---|
| **Up next** | Before school | The first lesson with its room; the ring counts down to its start. |
| **Now** | During a lesson | The lesson, lesson number, a ring with the minutes until the bell and the next lesson. A replaced lesson says **Changed**. |
| **Break** | Between lessons | The next lesson with its room; the ring counts down to it. |
| **Last** | The last lesson of the day | Like **Now**, and the next line says when you are free. |
| **Done** | After the last bell | The next school day: how many lessons, from when to when, and the first lesson. |
| **Day off** | Weekends, public holidays, cancelled days | Days until school and the first lesson of the next school day. |
| **Holidays** | Holidays and summer | The holiday's title, the days left and when school starts again. |

Changed and added lessons are marked with a ◆ in all sizes.
The large widget also lists the rest of the day; on iOS 17+ its ‹ › buttons show other days.
The widgets adapt to the tinted home screen on iOS 18 and to the clear and Liquid Glass styles on iOS 26.

Theme, accent color and **Show rooms** are in **Settings → Appearance**. **Widget preview** there shows
every size at any moment of the day, so you can check the widgets without waiting for a bell.

## Live Activity and Shortcuts

<p align="center">
  <img src="docs/images/en-live-activity.png" width="420" alt="Live Activity on the Lock Screen">
</p>

The Live Activity shows the current lesson, a timer to the bell and the next lesson on the Lock Screen.
Start it with **Start Live Activity** on the Today screen, turn on **Settings → Live Activity → Start from the app**,
or use the Shortcuts action **Start Schedule on Lock Screen**. It is not started on days without lessons and
ends 5 minutes after the last lesson.

**The limitation.** With a free Apple ID there are no push updates, so the Live Activity can't switch to the next
lesson by itself. It is recalculated only when the app gets time: when you open it, in a background refresh
(when iOS allows), when you save a change and when any Shortcuts action runs. Between updates the timer and the
progress bar keep moving; after a bell without an update it says **“Bell! Open the app to update”**.
On iOS 16 a Live Activity can only be started by an app on screen, so the start action opens Bell for a moment.

> [!TIP]
> **Make it update at the bells** with personal automations in the Shortcuts app
> (**Automation → New Automation**; on iOS 16 **Create Personal Automation**):
> 1. **Time of Day** 7:30, **Weekly** on school days → action **Start Schedule on Lock Screen** →
>    turn off **Ask Before Running** (**Run Immediately** on iOS 17+).
> 2. One more **Time of Day** automation for each important bell (for example 10:30 and 12:20) →
>    **Update Widgets and Live Activity**, also without asking.
>
> The same guide is in the app: **Settings → Live Activity → Automation in Shortcuts**.

**Shortcuts actions:**

| Action | What it does |
|---|---|
| **Start Schedule on Lock Screen** | Starts the Live Activity, or updates it if it is already running. |
| **Stop Schedule on Lock Screen** | Removes the Live Activity. |
| **Current Lesson** | Returns text like “Physics, Room 312, until 10:30”, to speak or send. |
| **Update Widgets and Live Activity** | Recalculates widgets, lesson notifications and the Live Activity. |

## Build it yourself

### Without a Mac: GitHub Actions

Every push builds an unsigned `.ipa` on a macOS runner.

1. **Fork** this repository.
2. Open the **Actions** tab of your fork and enable workflows.
3. Choose **Build** → **Run workflow** (or push any commit).
4. When the run is green, download the **Zvonok-ipa** artifact at the bottom of the run page and unzip it.
5. Install `Zvonok.ipa` with **AltStore → My Apps → +**.

The workflow also runs the unit tests and takes screenshots on iOS 26 and iOS 18 simulators,
and checks that every UI string is translated (`scripts/check_strings.py`).

<details>
<summary><b>On a Mac: Xcode</b></summary>

**You need** Xcode 26 (CI uses Xcode 26.6) and [Homebrew](https://brew.sh).

```sh
brew install xcodegen
git clone https://github.com/Snyralee/zvonok.git
cd zvonok
xcodegen generate
open Zvonok.xcodeproj
```

The `.xcodeproj` is generated from `project.yml` and is not in the repository: run `xcodegen generate` again after
pulling changes, and put your own settings into `project.yml`, or they are lost on the next generation.

**Simulator.** Choose the **Zvonok** scheme and any iPhone simulator with iOS 16 or later, then **Run**.
No team is needed. If Xcode asks for signing, pick **Sign to Run Locally**.

**Your own device.** `com.snyralee.*` IDs belong to the author's account, so use your own:

1. In `project.yml` set `PRODUCT_BUNDLE_IDENTIFIER` of **Zvonok** to your ID, e.g. `com.example.zvonok`,
   and of **ZvonokWidgets** to the same ID plus `.widgets`.
2. Set the App Group to `group.<your app ID>` in `App/Zvonok.entitlements`, `Widgets/ZvonokWidgets.entitlements`
   and in the `AppGroupID` key of `App/Info.plist` and `Widgets/Info.plist`.
3. In `project.yml` under `settings.base` set `DEVELOPMENT_TEAM` to your Team ID and
   `CODE_SIGN_STYLE: Automatic`. Or choose your team in Xcode in **Signing & Capabilities** of **both**
   targets, Zvonok and ZvonokWidgets (this lasts until the next `xcodegen generate`).
4. `xcodegen generate`, connect the iPhone, choose it and **Run**.

The App Group ID doesn't have to match anything in the code: Bell reads it from the provisioning profile
at runtime, then from `AppGroupID` in Info.plist. That is also why it keeps working when AltStore or
another signing tool changes the IDs. **Settings → Diagnostics** shows which group was found.

**Tests.**

- **Zvonok** scheme, **Product → Test** (⌘U): the unit tests (`ZvonokTests`).
- **ZvonokScreenshots** scheme: UI tests (`ZvonokUITests`) that open the app in demo mode and take screenshots.

```sh
xcodebuild test -project Zvonok.xcodeproj -scheme Zvonok \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO
python3 scripts/check_strings.py
```

**An `.ipa` like the one CI builds** (unsigned, for AltStore):

```sh
xcodebuild -project Zvonok.xcodeproj -scheme Zvonok -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -archivePath build/Zvonok.xcarchive archive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""

APP=build/Zvonok.xcarchive/Products/Applications/Zvonok.app
# Ad-hoc signature with entitlements: AltStore reads the App Group from it.
codesign --force --sign - --timestamp=none --entitlements Widgets/ZvonokWidgets.entitlements "$APP/PlugIns/ZvonokWidgets.appex"
codesign --force --sign - --timestamp=none --entitlements App/Zvonok.entitlements "$APP"

mkdir -p build/ipa/Payload && cp -R "$APP" build/ipa/Payload/
(cd build/ipa && zip -qry ../Zvonok.ipa Payload)
```
</details>

### Project layout

| Folder | What's inside |
|---|---|
| `App/` | The app: screens, editor, import, notifications, Live Activity control, Shortcuts actions. |
| `Widgets/` | The widget extension: home screen and Lock Screen widgets, Live Activity views. |
| `Shared/` | Code for both: the schedule engine, models, JSON import, storage in the App Group, widget UI, strings. `Shared/Compat` holds every iOS 17/18/26-only API. |
| `Tests/`, `UITests/` | Unit tests and screenshot UI tests. |
| `Examples/` | Example `bells.json` and `lessons.json` in English and Russian, also bundled in the app. |

No third-party dependencies. iOS 16 APIs at the base; newer ones only behind `#available` in `Shared/Compat`.
