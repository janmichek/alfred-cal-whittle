#!/bin/bash
# End-to-end tests for cal-launcher.sh.
#
# The model server, terminal-notifier and AppleScript are replaced by stubs, so
# nothing touches the network, notifications or Calendar. Each case feeds a
# canned model reply in and checks the arguments the handler would hand to
# Calendar.
#
# Run: bash tests/run_tests.sh
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HANDLER="$ROOT/cal-launcher.sh"
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/cal-launcher-tests.XXXXXX")"
STUB_DIR="$SANDBOX/stubs"
SERVER_PID=""
STATUS=0
PASS=0
FAIL=0

cleanup() {
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null
    wait "$SERVER_PID" 2>/dev/null
  fi
  rm -f /tmp/cal_click_TEST-UID-123.sh
  rm -rf "$SANDBOX"
}
trap cleanup EXIT

mkdir -p "$STUB_DIR"

cat > "$STUB_DIR/terminal-notifier" <<'EOF'
#!/bin/bash
{ printf '%s\n' "$@"; echo "---"; } >> "$STUB_DIR/notifications.log"
exit 0
EOF
chmod +x "$STUB_DIR/terminal-notifier"

# Event creation (osascript - <args...>) is logged as one field per line;
# everything else (beep, display notification) goes to osascript.log.
cat > "$STUB_DIR/osascript" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "-" ]; then
  shift
  { echo "CALL"; for arg in "$@"; do printf '%s\n' "$arg"; done; } >> "$STUB_DIR/events.log"
  echo "Created event: TEST-UID-123"
else
  { echo "CALL"; for arg in "$@"; do printf '%s\n' "$arg"; done; } >> "$STUB_DIR/osascript.log"
fi
exit 0
EOF
chmod +x "$STUB_DIR/osascript"

# --- mock model server -------------------------------------------------------
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
: > "$SANDBOX/reply.txt"
MOCK_REPLY="$SANDBOX/reply.txt" MOCK_REPLY_FALLBACK="$SANDBOX/reply_fallback.txt" \
  MOCK_REQUESTS="$SANDBOX/requests.log" \
  python3 "$ROOT/tests/mock_whittle.py" "$PORT" &
SERVER_PID=$!
for _ in $(seq 1 100); do
  curl -sf "http://127.0.0.1:$PORT/v1/config" >/dev/null 2>&1 && break
  sleep 0.05
done
if ! kill -0 "$SERVER_PID" 2>/dev/null; then
  echo "Could not start mock model server" >&2
  exit 1
fi

# --- helpers -----------------------------------------------------------------
expect_eq() { # description expected actual
  if [ "$2" = "$3" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    echo "FAIL: $1"
    echo "  expected: [$2]"
    echo "  actual:   [$3]"
  fi
}

expect_match() { # description pattern file
  if grep -q "$2" "$3" 2>/dev/null; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    echo "FAIL: $1"
    echo "  pattern [$2] not found in $3"
  fi
}

expect_no_match() { # description pattern file
  if grep -q "$2" "$3" 2>/dev/null; then
    FAIL=$((FAIL + 1))
    echo "FAIL: $1"
    echo "  unexpected [$2] in $3"
  else
    PASS=$((PASS + 1))
  fi
}

run_handler() { # query [fallback-reply]
  : > "$STUB_DIR/notifications.log"
  : > "$STUB_DIR/events.log"
  : > "$STUB_DIR/osascript.log"
  : > "$SANDBOX/requests.log"
  printf '%s' "${2:-}" > "$SANDBOX/reply_fallback.txt"
  CAL_LOG="$SANDBOX/cal.log" \
  CAL_DEFAULT="janmichek13@gmail.com" \
  CAL_CALENDARS="janmichek13@gmail.com,GIGZ,EVENTZ,ROUTINES" \
  STUB_DIR="$STUB_DIR" \
  TERMINAL_NOTIFIER_BIN="$STUB_DIR/terminal-notifier" \
  OSASCRIPT_BIN="$STUB_DIR/osascript" \
  PYTHON_BIN="$(command -v python3)" \
  WHITTLE_URL="http://127.0.0.1:$PORT" \
  WHITTLE_SERVER_BIN="/usr/bin/false" \
  bash "$HANDLER" "$1" > "$SANDBOX/stdout.txt" 2> "$SANDBOX/stderr.txt"
  STATUS=$?
}

event_field() { # 1=calendar 2=summary 3=start 4=end 5=location 6=description 7=allDay
  awk '/^CALL$/{block=""} {block = block $0 "\n"} END{printf "%s", block}' "$STUB_DIR/events.log" \
    | sed -n "$(( $1 + 1 ))p"
}

# --- 1. timed event ----------------------------------------------------------
printf '%s' '{"summary":"Dentist","start":"2026-08-29 15:00","end":"2026-08-29 16:00","location":"Praha klinika","description":"Dentist tomorrow 3pm Praha klinika","calendar":"janmichek13@gmail.com","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "Dentist tomorrow 3pm Praha klinika"
expect_eq "timed: exit status" "0" "$STATUS"
expect_eq "timed: calendar" "janmichek13@gmail.com" "$(event_field 1)"
expect_eq "timed: summary" "Dentist" "$(event_field 2)"
expect_eq "timed: start" "2026-08-29 15:00" "$(event_field 3)"
expect_eq "timed: end" "2026-08-29 16:00" "$(event_field 4)"
expect_eq "timed: location" "Praha klinika" "$(event_field 5)"
expect_eq "timed: description" "Dentist tomorrow 3pm Praha klinika" "$(event_field 6)"
expect_eq "timed: allDay" "false" "$(event_field 7)"
expect_match "timed: success notification" "Event added" "$STUB_DIR/notifications.log"
expect_match "timed: query sent to model" "Dentist .*3pm Praha klinika" "$SANDBOX/requests.log"
expect_match "timed: reasoning off requested" '"reasoning_effort":"off"' "$SANDBOX/requests.log"

# --- 2. all-day multi-day event ----------------------------------------------
printf '%s' '{"summary":"Dovolená","start":"2026-09-05","end":"2026-09-10","location":"Chorvatsko","description":"Dovolená 5.9. - 10.9. Chorvatsko","calendar":"janmichek13@gmail.com","allDay":true}' > "$SANDBOX/reply.txt"
run_handler "Dovolená 5.9. - 10.9. Chorvatsko"
expect_eq "all-day: exit status" "0" "$STATUS"
expect_eq "all-day: start" "2026-09-05" "$(event_field 3)"
expect_eq "all-day: end" "2026-09-10" "$(event_field 4)"
expect_eq "all-day: allDay" "true" "$(event_field 7)"

# --- 3. markdown-fenced JSON with chatter around it ---------------------------
printf '%s' 'Sure, here you go:
```json
{"summary":"AI Hackathon","start":"2026-09-15 18:00","end":"2026-09-15 22:00","location":"Parallel Polis","description":"AI Hackathon 15.9. 18:00-22:00 Parallel Polis Prague","calendar":"EVENTZ","allDay":false}
```
Enjoy!' > "$SANDBOX/reply.txt"
run_handler "AI Hackathon 15.9. 18:00-22:00 Parallel Polis Prague"
expect_eq "fenced: exit status" "0" "$STATUS"
expect_eq "fenced: summary" "AI Hackathon" "$(event_field 2)"
expect_eq "fenced: start" "2026-09-15 18:00" "$(event_field 3)"
expect_eq "fenced: calendar" "EVENTZ" "$(event_field 1)"

# --- 4. calendar names are normalized ----------------------------------------
printf '%s' '{"summary":"Gym","start":"2026-09-01 07:00","end":"2026-09-01 08:00","location":"","description":"gym","calendar":"gigz","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "gym tomorrow 7am"
expect_eq "calendar alias: GIGZ" "GIGZ" "$(event_field 1)"

printf '%s' '{"summary":"Gym","start":"2026-09-01 07:00","end":"2026-09-01 08:00","location":"","description":"gym","calendar":"Some Unknown Calendar","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "gym tomorrow 7am"
expect_eq "calendar fallback: default" "janmichek13@gmail.com" "$(event_field 1)"

# --- 5. 24h end time corrected when the text has a single time ----------------
printf '%s' '{"summary":"Dentist","start":"2026-08-29 15:00","end":"2026-08-30 15:00","location":"","description":"Dentist tomorrow 15:00","calendar":"janmichek13@gmail.com","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "Dentist tomorrow 15:00"
expect_eq "24h end fix: end" "2026-08-29 16:00" "$(event_field 4)"

# --- 6. unparseable model output ---------------------------------------------
printf '%s' 'I am not JSON at all' > "$SANDBOX/reply.txt"
run_handler "something unparseable"
expect_eq "no json: exit status" "1" "$STATUS"
expect_eq "no json: no event created" "" "$(event_field 2)"
expect_match "no json: failure notification" "Parse failed" "$STUB_DIR/notifications.log"

# --- 7. empty input ----------------------------------------------------------
: > "$SANDBOX/reply.txt"
run_handler ""
expect_eq "empty query: exit status" "0" "$STATUS"
expect_match "empty query: notification" "No input" "$STUB_DIR/notifications.log"
expect_eq "empty query: no model call" "" "$(cat "$SANDBOX/requests.log")"

# --- 8. literal {query} placeholder is treated as empty ----------------------
run_handler "{query}"
expect_eq "{query}: exit status" "0" "$STATUS"
expect_match "{query}: notification" "No input" "$STUB_DIR/notifications.log"

# --- 9. retry with low effort when the off-effort call returns nothing -------
: > "$SANDBOX/reply.txt"
run_handler "Call mom friday 8pm" '{"summary":"Call mom","start":"2026-09-04 20:00","end":"2026-09-04 21:00","location":"","description":"Call mom friday 8pm","calendar":"janmichek13@gmail.com","allDay":false}'
expect_eq "fallback: exit status" "0" "$STATUS"
expect_eq "fallback: summary" "Call mom" "$(event_field 2)"
expect_eq "fallback: two model calls" "2" "$(grep -c . "$SANDBOX/requests.log")"
expect_match "fallback: off effort first" '"reasoning_effort":"off"' "$SANDBOX/requests.log"
expect_match "fallback: low effort second" '"reasoning_effort":"low"' "$SANDBOX/requests.log"

# --- 10. missing end time becomes start + 1h ---------------------------------
printf '%s' '{"summary":"Standup","start":"2026-09-01 09:00","end":"","location":"","description":"standup","calendar":"janmichek13@gmail.com","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "standup tomorrow 9am"
expect_eq "missing end: start unchanged" "2026-09-01 09:00" "$(event_field 3)"
expect_eq "missing end: end is start + 1h" "2026-09-01 10:00" "$(event_field 4)"

# --- 11. timed event with a date-only start -> 10:00, +1h --------------------
printf '%s' '{"summary":"Lunch","start":"2026-09-02","end":"","location":"","description":"lunch","calendar":"janmichek13@gmail.com","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "lunch with Anna"
expect_eq "date-only start: defaults to 10:00" "2026-09-02 10:00" "$(event_field 3)"
expect_eq "date-only start: end is +1h" "2026-09-02 11:00" "$(event_field 4)"

# --- 12. all-day event: times are stripped to dates --------------------------
printf '%s' '{"summary":"Holiday","start":"2026-09-03 08:00","end":"2026-09-03 09:00","location":"","description":"holiday","calendar":"janmichek13@gmail.com","allDay":true}' > "$SANDBOX/reply.txt"
run_handler "holiday 3.9."
expect_eq "all-day: start time stripped" "2026-09-03" "$(event_field 3)"
expect_eq "all-day: end time stripped" "2026-09-03" "$(event_field 4)"

# --- 13. all-day event with end before start --------------------------------
printf '%s' '{"summary":"Trip","start":"2026-09-05","end":"2026-09-01","location":"","description":"trip","calendar":"janmichek13@gmail.com","allDay":true}' > "$SANDBOX/reply.txt"
run_handler "trip 5.9."
expect_eq "all-day: end before start fixed" "2026-09-05" "$(event_field 4)"

# --- 14. ISO timestamps from the model are normalized ------------------------
printf '%s' '{"summary":"Call","start":"2026-09-15T18:00:00Z","end":"2026-09-15T19:30:00Z","location":"","description":"call","calendar":"janmichek13@gmail.com","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "call 15.9. 18:00"
expect_eq "iso start: normalized" "2026-09-15 18:00" "$(event_field 3)"
expect_eq "iso end: normalized" "2026-09-15 19:30" "$(event_field 4)"

# --- 15. summary sanitizing --------------------------------------------------
printf '%s' '{"summary":"He said \"Hi\"","start":"2026-09-01 09:00","end":"2026-09-01 10:00","location":"","description":"x","calendar":"janmichek13@gmail.com","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "he said hi"
expect_eq "summary: quotes stripped" "He said Hi" "$(event_field 2)"

printf '%s' '{"start":"2026-09-01 09:00","end":"2026-09-01 10:00","location":"","description":"x","calendar":"janmichek13@gmail.com","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "no title"
expect_eq "summary: missing falls back to Untitled Event" "Untitled Event" "$(event_field 2)"

# --- 16. long description is truncated to 500 chars + ellipsis ---------------
LONG_DESC=$(printf 'x%.0s' $(seq 1 600))
printf '{"summary":"Long","start":"2026-09-01 09:00","end":"2026-09-01 10:00","location":"","description":"%s","calendar":"janmichek13@gmail.com","allDay":false}' "$LONG_DESC" > "$SANDBOX/reply.txt"
run_handler "long description"
DESC_FIELD=$(event_field 6)
expect_eq "long description: length" "503" "${#DESC_FIELD}"
expect_eq "long description: ellipsis" "..." "${DESC_FIELD: -3}"

# --- 17. whitespace-only input ----------------------------------------------
run_handler "   "
expect_eq "whitespace query: exit status" "0" "$STATUS"
expect_match "whitespace query: notification" "No input" "$STUB_DIR/notifications.log"

# --- 18. relative dates are pre-resolved before the model sees them ---------
# Czech words often end in a non-ASCII letter, which ASCII \b would not match.
printf '%s' '{"summary":"Kino","start":"2026-12-18 20:00","end":"2026-12-18 21:00","location":"","description":"pozítří kino 20:00","calendar":"janmichek13@gmail.com","allDay":false}' > "$SANDBOX/reply.txt"
run_handler "pozítří kino 20:00"
IN_TWO_DAYS=$(python3 -c 'from datetime import date, timedelta; print(date.today() + timedelta(days=2))')
expect_eq "date pre: exit status" "0" "$STATUS"
expect_match "date pre: pozítří resolved to $IN_TWO_DAYS" "$IN_TWO_DAYS kino 20:00" "$SANDBOX/requests.log"
expect_no_match "date pre: raw pozítří not sent" "pozítří" "$SANDBOX/requests.log"

# --- summary ----------------------------------------------------------------
echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
