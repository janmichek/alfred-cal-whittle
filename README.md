![Cal Whittle](title.png)

# Cal Whittle

Cal Whittle turns plain language into calendar events. Type `cal <any text>` in Alfred and it creates the matching event in Apple Calendar, powered by a local LLM.

Everything runs locally on macOS.

## Flow

```mermaid
flowchart TD
    A["Alfred: cal ..."] --> B["cal-handler.sh<br/>tiny launcher"]
    B --> C["cal_handler.ts<br/>prompt, model call, normalization"]
    C --> D["Whittle 9B (tg_server, localhost:8080)<br/>parses text → JSON"]
    C --> E["AppleScript"]
    E --> F["Apple Calendar event"]
    F --> G["Notification<br/>click opens the event"]
```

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
5. **Point it at your local Whittle server** (default `http://127.0.0.1:8080`, auto-started if not running). Put these in `.env` next to the workflow (or export them):
   ```sh
   WHITTLE_SERVER_BIN=~/DEV/whittle-engine/tg_server
   WHITTLE_MODEL=~/models/whittle/whittle-9b-WTG2_0.whittlebin
   WHITTLE_URL=http://127.0.0.1:8080
   ```
6. **Set your calendar name**: put `CAL_DEFAULT` (and optionally `CAL_CALENDARS`, a comma-separated list) in `.env` to match a calendar in Apple Calendar.
7. **Grant permissions on first run**: macOS will ask to let Alfred control Calendar and access your calendars (also under System Settings → Privacy & Security → Automation / Calendars).

Node.js 23+ is required (the workflow runs TypeScript natively via Node's type stripping): get it from [nodejs.org](https://nodejs.org/).

Then try it: `cal Dentist tomorrow 3pm`.

## Stack

| Piece | Role |
|---|---|
| Bash | `cal-handler.sh` entry point (PATH + exec) |
| TypeScript | `cal_handler.ts` main flow plus `calwhittle/` modules (prompt, model call, JSON extraction, date normalization, Calendar creation, notifications), run by Node |
| Whittle 9B via `tg_server` | local LLM, OpenAI-compatible API |
| AppleScript | creates the event in Calendar |
| terminal-notifier | success/error notifications |

## Layout

```
cal-handler.sh                  Alfred entry point (PATH + exec node)
cal_handler.ts                  main flow
calwhittle/
  config.ts                     env/.env, constants, logging
  query.ts                      input normalization, relative dates
  model.ts                      prompt, server check, model call, JSON extraction
  events.ts                     event normalization (dates, calendars)
  actions.ts                    Calendar creation, notifications, click helper
data/
  prompt.template               prompt text
  create_event.applescript      Calendar AppleScript
package.json                    ESM marker for Node
tests/                          end-to-end tests with stubs
```

## Usage

```
cal Dentist tomorrow 3pm Prague
```

- No time given → all-day event
- Timed event with no end → 1 hour
- Default calendar `janmichek13@gmail.com`; also recognizes `GIGZ`, `EVENTZ`, `ROUTINES`

Logs: `/tmp/cal-whittle.log` and `/tmp/whittle-server.log`.

Tests: `bash tests/run_tests.sh` (the model, notifications and Calendar are stubbed).
