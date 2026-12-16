#!/bin/bash
set -euo pipefail

# Ensure PATH includes Homebrew, local bins, ollama for Alfred's minimal env
export PATH="/opt/homebrew/bin:/usr/local/bin:/Users/yeahboi/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
# Resolve this script's real location (the Alfred workflow entry is a symlink into this repo)
SELF="$0"
while [ -L "$SELF" ]; do
  _t="$(readlink "$SELF")"
  case "$_t" in /*) SELF="$_t" ;; *) SELF="$(dirname "$SELF")/$_t" ;; esac
done
SCRIPT_DIR="$(cd "$(dirname "$SELF")" && pwd)"
# Clickable notification helper (see CalNotifier.swift / build-notifier.sh)
NOTIFIER_BIN="$SCRIPT_DIR/CalNotifier.app/Contents/MacOS/CalNotifier"
# Define absolute fallbacks
TERMINAL_NOTIFIER_BIN="${TERMINAL_NOTIFIER_BIN:-$(which terminal-notifier 2>/dev/null || echo /opt/homebrew/bin/terminal-notifier)}"
PYTHON_BIN="${PYTHON_BIN:-$(which python3 2>/dev/null || echo /usr/bin/python3)}"
WHITTLE_SERVER_BIN="${WHITTLE_SERVER_BIN:-/Users/yeahboy/DEV/whittle-engine/tg_server}"
WHITTLE_MODEL="${WHITTLE_MODEL:-/Users/yeahboy/models/whittle/whittle-9b-WTG2_0.whittlebin}"
WHITTLE_URL="${WHITTLE_URL:-http://127.0.0.1:8080}"

# Alfred cal workflow - Whittle 9B via tg_server (OpenAI-compatible) + Apple Calendar
# Input: $1 or {query} via Alfred, also handles multi-arg join
QUERY="$*"
# Alfred passes {query} as single arg; if typed via "cal text", $1 is full query
# Also handle if called via osascript with separate args
if [ -z "${QUERY// /}" ]; then
  # Try to read from $1 explicitly as Alfred does {query}
  QUERY="${1:-}"
fi

# Handle Alfred placeholder literally not expanded (scriptargtype mismatch)
if [ "$QUERY" = "{query}" ]; then
  QUERY=""
fi

# Trim
QUERY="$(echo "$QUERY" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"

# Normalize to NFC: macOS often supplies decomposed Unicode (e.g. Z + combining caron),
# which the model's tokenizer rejects ("tokenize failed").
QUERY=$(QUERY="$QUERY" "$PYTHON_BIN" -c 'import os, unicodedata; print(unicodedata.normalize("NFC", os.environ.get("QUERY", "")), end="")')

LOG="/tmp/cal-ornith.log"
CAL_DEFAULT="janmichek13@gmail.com"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }

log "=== NEW REQUEST ==="
log "QUERY: $QUERY"
# Immediate feedback so Alfred does not appear to hang for 20s while ornith thinks
if [ -x "$NOTIFIER_BIN" ]; then
  "$NOTIFIER_BIN" post "" "Calendar ⏳" "Parsing with Whittle…" "${QUERY:0:80}" "cal-parsing" 2>/dev/null || true
else
  "$TERMINAL_NOTIFIER_BIN" -title "Calendar ⏳" -subtitle "Parsing with Whittle…" -message "${QUERY:0:80}" -appIcon "/System/Applications/Calendar.app/Contents/Resources/AppIcon.icns" -group "cal-parsing" 2>/dev/null || true
fi

if [ -z "$QUERY" ]; then
  "$TERMINAL_NOTIFIER_BIN" -title "Calendar" -subtitle "❌ No input" -message "Type: cal <text>  e.g. cal Dentist tomorrow 3pm" -sound Basso -appIcon "/System/Applications/Calendar.app/Contents/Resources/AppIcon.icns" 2>/dev/null || osascript -e 'display notification "Type: cal <text>" with title "Calendar" subtitle "No input" sound name "Basso"'
  log "Empty query, notified"
  exit 0
fi

# Build prompt
CURRENT_DATE=$(date '+%Y-%m-%d %H:%M')
CURRENT_DAY=$(date '+%A')
TZ_NAME="CEST"
# Provide timezone info

SYSTEM_PROMPT="You are a calendar event parser. Your ONLY output is valid JSON. No markdown, no explanation, no triple backticks.

Current date/time: $CURRENT_DATE $TZ_NAME ($CURRENT_DAY, Europe/Prague, UTC+2). Use this as reference for relative dates like \"tomorrow\", \"next Monday\", \"příští úterý\", \"za týden\".

Rules:
- Default calendar: $CAL_DEFAULT. Only use different calendar if text explicitly mentions GIGZ, EVENTZ, ROUTINES. Valid calendars: janmichek13@gmail.com, GIGZ, EVENTZ, ROUTINES. If unclear or not mentioned, use $CAL_DEFAULT. Never output null or empty for calendar.
- If no time in text → allDay=true, start=\"YYYY-MM-DD\", end=\"YYYY-MM-DD\". Default duration is 1 day: a single-day event MUST have end equal to start (Calendar treats all-day end date as inclusive). Only explicit multi-day ranges get a later end (e.g. \"5.9.-7.9.\" → start 2026-09-05 end 2026-09-07).
- If time present but no end → end = start + 1 hour.
- If time range like \"18:00-22:00\" or \"14:00 - 15:30\" → use both times.
- Location: extract if present (address, venue, city, \"Praha\", \"Brno\", \"Zoom\", etc), else \"\".
- Description: original input text truncated to 500 chars (keep as much as possible).
- Summary: the event name ONLY (max 80 chars). NEVER include date or time words from the text (tomorrow, today, monday, saturday, next week, 15:00, 3pm, 20.12., zítra, pondělí...) - those belong in start/end. E.g. \"barber saturday\" -> \"Barber\"; \"tomorruw barber\" -> \"Barber\"; \"zubař zítra 15:00\" -> \"Zubař\". Capitalize it. If messy webpage, invent a clear title.
- Dates: parse Czech format 3.9.2026, 3. září, 15.9., English 15th Sep, relative, etc. Output MUST be \"YYYY-MM-DD HH:MM\" for timed, \"YYYY-MM-DD\" for allDay. Never output ISO with T or Z. Year 2026 if not specified.
- If no date at all in text → use tomorrow ($CURRENT_DATE+1day) as start, allDay=true.
- All fields required. calendar always filled, location may be \"\", description auto-filled.

Output JSON schema exactly:
{\"summary\":\"...\",\"start\":\"...\",\"end\":\"...\",\"location\":\"...\",\"description\":\"...\",\"calendar\":\"...\",\"allDay\":false}

Examples:
Input: \"Zubní kontrola zítra 15:00 Praha klinika\"
Output: {\"summary\":\"Zubní kontrola\",\"start\":\"2026-08-29 15:00\",\"end\":\"2026-08-29 16:00\",\"location\":\"Praha klinika\",\"description\":\"Zubní kontrola zítra 15:00 Praha klinika\",\"calendar\":\"janmichek13@gmail.com\",\"allDay\":false}

Input: \"Dovolená 5.9. - 10.9. Chorvatsko\"
Output: {\"summary\":\"Dovolená\",\"start\":\"2026-09-05\",\"end\":\"2026-09-10\",\"location\":\"Chorvatsko\",\"description\":\"Dovolená 5.9. - 10.9. Chorvatsko\",\"calendar\":\"janmichek13@gmail.com\",\"allDay\":true}

Input: \"AI Hackathon 15.9. 18:00-22:00 Parallel Polis Prague\"
Output: {\"summary\":\"AI Hackathon\",\"start\":\"2026-09-15 18:00\",\"end\":\"2026-09-15 22:00\",\"location\":\"Parallel Polis, Prague\",\"description\":\"AI Hackathon 15.9. 18:00-22:00 Parallel Polis Prague\",\"calendar\":\"janmichek13@gmail.com\",\"allDay\":false}"

# Replace placeholder with actual date
SYSTEM_PROMPT=$(echo "$SYSTEM_PROMPT" | sed "s/\\\$CURRENT_DATE/$CURRENT_DATE/g" | sed "s/\\\$CAL_DEFAULT/$CAL_DEFAULT/g")

USER_PROMPT="Parse this text into JSON:

\"\"\"$QUERY\"\"\""

FULL_PROMPT="$SYSTEM_PROMPT

$USER_PROMPT"

log "Calling Whittle 9B..."
# Ensure the local tg_server (OpenAI-compatible) is running with the model
ensure_whittle_server() {
  curl -s --max-time 2 "$WHITTLE_URL/v1/config" >/dev/null 2>&1 && return 0
  log "tg_server not responding, starting it"
  nohup "$WHITTLE_SERVER_BIN" "$WHITTLE_MODEL" --ctx 65536 > /tmp/whittle-server.log 2>&1 &
  local i
  for i in $(seq 1 30); do
    curl -s --max-time 2 "$WHITTLE_URL/v1/config" >/dev/null 2>&1 && { log "tg_server up after ${i}s"; return 0; }
    sleep 1
  done
  log "tg_server failed to start"
  return 1
}

# One chat completion; prints message content (may be empty on failure)
call_whittle() {
  local effort=$1 max_time=$2 payload
  payload=$(EFFORT="$effort" "$PYTHON_BIN" -c 'import json,os,sys; print(json.dumps({"model":"whittle-9b","messages":[{"role":"user","content":sys.stdin.read()}],"reasoning_effort":os.environ["EFFORT"],"stream":False}))' <<< "$FULL_PROMPT")
  curl -s --max-time "$max_time" -H 'Content-Type: application/json' -d "$payload" "$WHITTLE_URL/v1/chat/completions" \
    | "$PYTHON_BIN" -c 'import json,sys
try:
    d=json.load(sys.stdin)
    if "error" in d:
        print("server error: " + str(d["error"].get("message")), file=sys.stderr)
    else:
        print(d["choices"][0]["message"].get("content") or "")
except Exception:
    print("")'
}

PI_OUTPUT=""
PI_EXIT=0
if ensure_whittle_server; then
  PI_OUTPUT=$(call_whittle high 90 2>>"$LOG") || true
  log "whittle high output: $PI_OUTPUT"
  if [ -z "$PI_OUTPUT" ]; then
    log "whittle high failed/empty, trying medium effort fallback"
    PI_OUTPUT=$(call_whittle medium 60 2>>"$LOG") || true
    log "fallback medium output: $PI_OUTPUT"
  fi
else
  PI_EXIT=1
fi

# Extract JSON via python (handles markdown wrapping, extra text)
JSON=$(echo "$PI_OUTPUT" | "$PYTHON_BIN" -c "
import sys, re, json
text = sys.stdin.read()
# Strip ANSI/terminal control sequences (ollama spinner etc.)
text = re.sub(r'\x1b\[[0-9;?]*[a-zA-Z]', '', text)
text = text.replace('\r', '')
# Remove markdown code fences
text = re.sub(r'\\\\\`\\\\\`\\\\\`[a-z]*', '', text)
text = re.sub(r'\\\\\`\\\\\`\\\\\`', '', text)
# Find JSON object with summary
m = re.search(r'\{[^{}]*\"summary\"[^{}]*\}', text, re.DOTALL)
if not m:
    # fallback: largest braces
    m = re.search(r'\{.*\}', text, re.DOTALL)
if m:
    j = m.group(0)
    # Try to clean: remove control chars, fix trailing commas
    j = j.strip()
    # Replace curly quotes? keep
    print(j)
else:
    print('')
" 2>&1)

log "Extracted JSON: $JSON"

if [ -z "$JSON" ] || [ "$JSON" = "" ]; then
  log "No JSON extracted"
  "$TERMINAL_NOTIFIER_BIN" -title "Calendar ❌" -subtitle "Parse failed" -message "Could not parse: $QUERY" -sound Basso -appIcon "/System/Applications/Calendar.app/Contents/Resources/AppIcon.icns" 2>/dev/null || osascript -e 'display notification "Could not parse" with title "Calendar" subtitle "Parse failed" sound name "Basso"'
  # Also log full model output for debug
  echo "$PI_OUTPUT" >> "$LOG"
  exit 1
fi

# Validate and normalize via python, then create event
# This python script will: parse JSON, sanitize, call cal-create.sh, and output result
PYTHON_RESULT=$(echo "$JSON" | QUERY="$QUERY" python3 -c "
import json, sys, os, re, subprocess, shlex
from datetime import datetime, timedelta

query = os.environ.get('QUERY','')
text = sys.stdin.read().strip()
try:
    data = json.loads(text)
except Exception as e:
    print(f'JSON_ERROR:{e}', file=sys.stderr)
    sys.exit(1)

# Normalize fields
summary = data.get('summary','').strip() or 'Untitled Event'
start = data.get('start','').strip()
end = data.get('end','').strip()
location = data.get('location','') or ''
description = data.get('description','') or query
calendar = data.get('calendar','').strip() or 'janmichek13@gmail.com'
allDay = data.get('allDay', False)

# Validate calendar
valid = ['janmichek13@gmail.com','GIGZ','EVENTZ','ROUTINES']
if calendar not in valid:
    # try case-insensitive or fallback
    low = calendar.lower()
    mapping = {c.lower():c for c in valid}
    if low in mapping:
        calendar = mapping[low]
    elif 'gigz' in low:
        calendar = 'GIGZ'
    elif 'eventz' in low:
        calendar = 'EVENTZ'
    elif 'routines' in low:
        calendar = 'ROUTINES'
    else:
        calendar = 'janmichek13@gmail.com'

# Sanitize summary
summary = summary[:80].replace('\"','').replace(\"'\",'')

# Date handling: ensure format YYYY-MM-DD HH:MM or YYYY-MM-DD
# Handle ISO T/Z: convert
def normalize_date(d, is_end=False):
    d = d.strip().replace('T',' ').replace('Z','').strip()
    # Remove seconds if present and keep HH:MM
    # If contains 'T' we already replaced
    # If has seconds like 18:00:00 -> trim to 18:00
    m = re.match(r'(\d{4}-\d{2}-\d{2})[ ](\d{1,2}:\d{2}):\d{2}', d)
    if m:
        d = f\"{m.group(1)} {m.group(2)}\"
    # If has only date but allDay false? Keep as is
    # Validate format
    for fmt in ['%Y-%m-%d %H:%M','%Y-%m-%d']:
        try:
            dt = datetime.strptime(d, fmt)
            # If allDay and we have time, strip time
            if allDay and ' ' in d:
                return dt.strftime('%Y-%m-%d')
            if not allDay and ' ' not in d:
                # timed but only date -> add 10:00?
                return dt.strftime('%Y-%m-%d 10:00')
            return d
        except:
            continue
    # Try other common: D.M.YYYY
    for fmt in ['%d.%m.%Y %H:%M','%d.%m.%Y','%d.%m. %H:%M','%Y/%m/%d %H:%M']:
        try:
            dt = datetime.strptime(d, fmt)
            if allDay:
                return dt.strftime('%Y-%m-%d')
            else:
                return dt.strftime('%Y-%m-%d %H:%M')
        except:
            continue
    return d

start_norm = normalize_date(start)
end_norm = normalize_date(end)

# If allDay, ensure start/end are YYYY-MM-DD
if allDay:
    # Strip time if present
    start_norm = start_norm.split(' ')[0]
    end_norm = end_norm.split(' ')[0]
    # If end before start, fix
    try:
        s = datetime.strptime(start_norm,'%Y-%m-%d')
        e = datetime.strptime(end_norm,'%Y-%m-%d')
        if e < s:
            end_norm = start_norm
    except:
        pass
else:
    # Timed: ensure both have time
    if ' ' not in start_norm:
        start_norm = start_norm + ' 10:00'
    if ' ' not in end_norm:
        # default +1 hour from start
        try:
            s = datetime.strptime(start_norm,'%Y-%m-%d %H:%M')
            e = s + timedelta(hours=1)
            end_norm = e.strftime('%Y-%m-%d %H:%M')
        except:
            end_norm = start_norm
    # Ensure end after start and handle ornith 24h hallucination: if query has single time and end is 24h after start, fix to 1h
    try:
        s = datetime.strptime(start_norm,'%Y-%m-%d %H:%M')
        e = datetime.strptime(end_norm,'%Y-%m-%d %H:%M')
        if e <= s:
            e = s + timedelta(hours=1)
            end_norm = e.strftime('%Y-%m-%d %H:%M')
        elif (e - s).total_seconds() == 86400:
            import re as _re
            times = _re.findall(r'\d{1,2}:\d{2}', query)
            has_range = bool(_re.search(r'\d{1,2}:\d{2}\s*[-–—]\s*\d{1,2}:\d{2}|\d{1,2}:\d{2}\s*do\s*\d{1,2}:\d{2}', query, _re.I))
            if len(times) == 1 and not has_range:
                e = s + timedelta(hours=1)
                end_norm = e.strftime('%Y-%m-%d %H:%M')
    except:
        pass

# Prepare for cal-create.sh: allDay param is \"true\" or \"false\" (lower string)
allday_str = 'true' if allDay else 'false'

# Escape for bash
def esc(s):
    return s.replace('\"','').replace('\`','').replace('\$','')

summary_esc = summary
location_esc = location[:150]
description_esc = (description[:500] + ('...' if len(description)>500 else '')).replace('\"','\"').replace('\n',' | ')

# Output for bash to consume: tab-separated values
# Use json to preserve but also print key markers
print(f'SUMMARY:{summary}')
print(f'START:{start_norm}')
print(f'END:{end_norm}')
print(f'LOCATION:{location}')
print(f'DESCRIPTION:{description_esc}')
print(f'CALENDAR:{calendar}')
print(f'ALLDAY:{allday_str}')

# Also output JSON for logging
print(f'NORM_JSON:{json.dumps({\"summary\":summary,\"start\":start_norm,\"end\":end_norm,\"location\":location,\"description\":description_esc,\"calendar\":calendar,\"allDay\":allDay}, ensure_ascii=False)}')
" 2>&1
)
PY_EXIT=$?
log "Python normalize exit $PY_EXIT result: $PYTHON_RESULT"
if [ $PY_EXIT -ne 0 ]; then
  log "Python failed"
  "$TERMINAL_NOTIFIER_BIN" -title "Calendar ❌" -subtitle "Parse error" -message "$PYTHON_RESULT" -sound Basso -appIcon "/System/Applications/Calendar.app/Contents/Resources/AppIcon.icns" 2>/dev/null || true
  exit 1
fi

# Parse fields
SUMMARY=$(echo "$PYTHON_RESULT" | grep '^SUMMARY:' | cut -d: -f2-)
START=$(echo "$PYTHON_RESULT" | grep '^START:' | cut -d: -f2-)
END=$(echo "$PYTHON_RESULT" | grep '^END:' | cut -d: -f2-)
LOCATION=$(echo "$PYTHON_RESULT" | grep '^LOCATION:' | cut -d: -f2-)
DESCRIPTION=$(echo "$PYTHON_RESULT" | grep '^DESCRIPTION:' | cut -d: -f2-)
CALENDAR=$(echo "$PYTHON_RESULT" | grep '^CALENDAR:' | cut -d: -f2-)
ALLDAY=$(echo "$PYTHON_RESULT" | grep '^ALLDAY:' | cut -d: -f2-)
NORM_JSON=$(echo "$PYTHON_RESULT" | grep '^NORM_JSON:' | cut -d: -f2-)

log "Normalized: $NORM_JSON"
log "Creating event: cal=$CALENDAR summary=$SUMMARY start=$START end=$END loc=$LOCATION allDay=$ALLDAY"

# Create event directly via AppleScript (no external skill dependency)
create_calendar_event() {
  osascript - "$1" "$2" "$3" "$4" "$5" "$6" "$7" <<'APPLESCRIPT' 2>&1
on run argv
  set calName to item 1 of argv
  set evSummary to item 2 of argv
  set startStr to item 3 of argv
  set endStr to item 4 of argv
  set evLocation to item 5 of argv
  set evDescription to item 6 of argv
  set isAllDay to ((item 7 of argv) is "true")

  set startDate to my parseCalDate(startStr)
  set endDate to my parseCalDate(endStr)

  if isAllDay then
    set startDate to my startOfDay(startDate)
    set endDate to my startOfDay(endDate)
    if endDate < startDate then set endDate to startDate
  else
    if endDate ≤ startDate then set endDate to startDate + 1 * hours
  end if

  tell application "Calendar"
    launch
    set targetCal to missing value
    repeat with c in calendars
      if name of c is calName then
        set targetCal to c
        exit repeat
      end if
    end repeat
    if targetCal is missing value then
      repeat with c in calendars
        if (name of c) contains calName then
          set targetCal to c
          exit repeat
        end if
      end repeat
    end if
    if targetCal is missing value then error "Calendar not found: " & calName

    if isAllDay then
      set newEvent to make new event at end of events of targetCal with properties {summary:evSummary, start date:startDate, end date:endDate, allday event:true, location:evLocation, description:evDescription}
    else
      set newEvent to make new event at end of events of targetCal with properties {summary:evSummary, start date:startDate, end date:endDate, location:evLocation, description:evDescription}
    end if
    return "Created event: " & (uid of newEvent)
  end tell
end run

on parseCalDate(s)
  set y to (text 1 thru 4 of s) as integer
  set m to (text 6 thru 7 of s) as integer
  set d to (text 9 thru 10 of s) as integer
  set hh to 0
  set mm to 0
  if (length of s) ≥ 16 then
    set hh to (text 12 thru 13 of s) as integer
    set mm to (text 15 thru 16 of s) as integer
  end if
  set theDate to current date
  set day of theDate to 1
  set year of theDate to y
  set month of theDate to m
  set day of theDate to d
  set hours of theDate to hh
  set minutes of theDate to mm
  set seconds of theDate to 0
  return theDate
end parseCalDate

on startOfDay(theDate)
  set hours of theDate to 0
  set minutes of theDate to 0
  set seconds of theDate to 0
  return theDate
end startOfDay
APPLESCRIPT
}

CREATE_OUT=$(create_calendar_event "$CALENDAR" "$SUMMARY" "$START" "$END" "$LOCATION" "$DESCRIPTION" "$ALLDAY")
CREATE_EXIT=$?
log "cal-create exit $CREATE_EXIT out: $CREATE_OUT"

if [ $CREATE_EXIT -ne 0 ] || echo "$CREATE_OUT" | grep -qi "error"; then
  log "Create failed, trying default calendar fallback"
  if [ "$CALENDAR" != "$CAL_DEFAULT" ]; then
    CREATE_OUT=$(create_calendar_event "$CAL_DEFAULT" "$SUMMARY" "$START" "$END" "$LOCATION" "$DESCRIPTION" "$ALLDAY")
    CREATE_EXIT=$?
    CALENDAR="$CAL_DEFAULT"
    log "Fallback create exit $CREATE_EXIT out: $CREATE_OUT"
  fi
fi

if echo "$CREATE_OUT" | grep -q "Created event"; then
  EVENT_UID=$(echo "$CREATE_OUT" | sed -n 's/.*Created event: //p' | tr -d '\r\n' | xargs)
  log "Success UID $EVENT_UID"

  # Play Glass once for a new event
  afplay /System/Library/Sounds/Glass.aiff 2>/dev/null || true

  # Prepare notification text
  if [ "$ALLDAY" = "true" ]; then
    DATE_STR="$START"
    if [ "$START" != "$END" ]; then
      DATE_STR="$START → $END (all-day)"
    else
      DATE_STR="$START (all-day)"
    fi
  else
    DATE_STR="$START → $END"
  fi

  # Escape for notification
  NOTIF_TITLE="Calendar ✓  $SUMMARY"
  NOTIF_SUBTITLE="$DATE_STR • $CALENDAR"
  if [ -n "$LOCATION" ]; then
    NOTIF_MSG="📍 $LOCATION"
  else
    NOTIF_MSG="📝 $DESCRIPTION"
    NOTIF_MSG=$(echo "$NOTIF_MSG" | cut -c1-120)
  fi

  # Click action: open the created event's detail in Calendar.
  # ical://ekevent/<uid>?method=show&options=more is Calendar's own deep link
  # (maps to showEvent:openInspector:inspectorType:).
  UID_ENC=$("$PYTHON_BIN" -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$EVENT_UID")
  CLICK_URL="ical://ekevent/${UID_ENC}?method=show&options=more"

  # Dismiss parsing notification
  "$NOTIFIER_BIN" remove "cal-parsing" 2>/dev/null || "$TERMINAL_NOTIFIER_BIN" -remove "cal-parsing" 2>/dev/null || true

  # Send silent notification (Glass already played above); clicking it opens the event
  if [ -x "$NOTIFIER_BIN" ] && "$NOTIFIER_BIN" post "$CLICK_URL" "$NOTIF_TITLE" "$NOTIF_SUBTITLE" "$NOTIF_MSG" "cal-$EVENT_UID" 2>/dev/null; then
    log "Notification posted via CalNotifier"
  else
    "$TERMINAL_NOTIFIER_BIN" -title "$NOTIF_TITLE" -subtitle "$NOTIF_SUBTITLE" -message "$NOTIF_MSG" -open "$CLICK_URL" -group "cal-$EVENT_UID" -appIcon "/System/Applications/Calendar.app/Contents/Resources/AppIcon.icns" 2>/dev/null \
    || osascript -e "display notification \"$NOTIF_MSG\" with title \"$NOTIF_TITLE\" subtitle \"$NOTIF_SUBTITLE\"" 2>/dev/null
    log "Notification posted via fallback"
  fi

  log "Notification sent for $EVENT_UID"

  # Also log success to stdout for Alfred debug
  echo "Created: $SUMMARY ($START) in $CALENDAR UID:$EVENT_UID"
  exit 0
else
  log "Create failed final: $CREATE_OUT"
  "$TERMINAL_NOTIFIER_BIN" -title "Calendar ❌" -subtitle "Create failed" -message "$CREATE_OUT" -sound Basso -appIcon "/System/Applications/Calendar.app/Contents/Resources/AppIcon.icns" 2>/dev/null || osascript -e "display notification \"$CREATE_OUT\" with title \"Calendar\" subtitle \"Create failed\" sound name \"Basso\""
  echo "Failed: $CREATE_OUT"
  exit 1
fi
