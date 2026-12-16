![Cal Whittle](title.png)

# Cal Whittle

Alfred workflow: type `cal <any text>` and get an Apple Calendar event.

Everything runs locally on macOS.

## Install

1. **Install Alfred** (workflows require the [Powerpack](https://www.alfredapp.com/powerpack/)): [alfredapp.com](https://www.alfredapp.com/)
2. **Install terminal-notifier** (notifications) via [Homebrew](https://brew.sh/):
   ```sh
   brew install terminal-notifier
   ```
   ([terminal-notifier on GitHub](https://github.com/julienXX/terminal-notifier))
3. **Get the workflow:**
   ```sh
   git clone https://github.com/janmichek/alfred-cal-whittle.git
   cd alfred-cal-whittle
   ```
4. **Import into Alfred** by zipping the folder and double-clicking the result (or drag the folder into Alfred → Preferences → Workflows):
   ```sh
   zip -r CalWhittle.alfredworkflow . -x '*.git*' 'tests/*'
   open CalWhittle.alfredworkflow
   ```
   For development, symlink the repo into Alfred's workflows folder instead, so edits take effect immediately. After importing once, replace the imported workflow folder with a symlink:
   ```sh
   WF=~/Library/Application\ Support/Alfred/Alfred.alfredpreferences/workflows
   ls "$WF"   # find the user.workflow.<UID> folder for Cal Whittle
   rm -rf "$WF/user.workflow.<UID>"
   ln -s "$PWD" "$WF/user.workflow.<UID>"
   ```
5. **Point it at your local Whittle server** (default `http://127.0.0.1:8080`, auto-started if not running). Either edit the paths at the top of `cal-handler.sh` or export:
   ```sh
   WHITTLE_SERVER_BIN=~/DEV/whittle-engine/tg_server
   WHITTLE_MODEL=~/models/whittle/whittle-9b-WTG2_0.whittlebin
   WHITTLE_URL=http://127.0.0.1:8080
   ```
6. **Set your calendar name** in `cal-handler.sh` (`CAL_DEFAULT` and the valid calendars list) to match a calendar in Apple Calendar.
7. **Grant permissions on first run**: macOS will ask to let Alfred control Calendar and access your calendars (also under System Settings → Privacy & Security → Automation / Calendars).

Python 3 ships with macOS; if missing, get it from [python.org](https://www.python.org/downloads/).

Then try it: `cal Dentist tomorrow 3pm`.

## Flow

```
 Alfred "cal ..."
        │
        ▼
 cal-handler.sh ──► Whittle 9B (tg_server, localhost:8080)
        │              parses text → JSON
        ▼
   Python ── validates JSON, fixes dates/times
        │
        ▼
   AppleScript ──► Apple Calendar event
        │
        ▼
   Notification (click opens the event)
```

## Stack

| Piece | Role |
|---|---|
| Bash | `cal-handler.sh` orchestrates everything |
| Whittle 9B via `tg_server` | local LLM, OpenAI-compatible API |
| Python 3 | JSON extraction and date normalization |
| AppleScript | creates the event in Calendar |
| terminal-notifier | success/error notifications |

## Usage

```
cal Dentist tomorrow 3pm Prague
```

- No time given → all-day event
- Timed event with no end → 1 hour
- Default calendar `janmichek13@gmail.com`; also recognizes `GIGZ`, `EVENTZ`, `ROUTINES`

Logs: `/tmp/cal-ornith.log` and `/tmp/whittle-server.log`.
