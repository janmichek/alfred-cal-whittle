#!/usr/bin/env python3
"""Cal Whittle entry point: text -> Whittle -> normalized event -> Calendar."""
import json
import sys

from calwhittle.actions import click_helper, create_event, notify, remove_notification
from calwhittle.config import CAL_DEFAULT, log
from calwhittle.events import normalize_event
from calwhittle.model import build_prompt, call_model, ensure_server, extract_json
from calwhittle.query import normalize_input, resolve_relative_dates


def main(args):
    original = normalize_input(args)
    # Speed optimization: resolve relative dates ("zítra", "příští úterý",
    # "za týden", "next monday") to ISO dates before the model sees them.
    # At reasoning_effort=off the model is fast (~2.7s vs ~25s at high) but
    # unreliable at weekday math; with explicit dates its parses are accurate.
    query = resolve_relative_dates(original)
    log("=== NEW REQUEST ===")
    log(f"QUERY: {query}" + (f" (from: {original})" if query != original else ""))

    if not query:
        notify("Calendar", "❌ No input", "Type: cal <text>  e.g. cal Dentist tomorrow 3pm", sound="Basso")
        log("Empty query, notified")
        return 0

    notify("Calendar ⏳", message=f"Parsing: {query[:80]}", group="cal-parsing")

    output = ""
    if ensure_server():
        prompt = build_prompt(query)
        # No reasoning by default (~2.7s vs ~25s); safe because relative dates
        # were already resolved above. Low effort only as fallback.
        output = call_model(prompt, "off", 45)
        log(f"whittle off output: {output}")
        if not output:
            log("whittle off failed/empty, retrying with low effort")
            output = call_model(prompt, "low", 90)
            log(f"fallback low output: {output}")

    data = extract_json(output)
    if data is None:
        log("No JSON extracted")
        log(output)
        notify("Calendar ❌", "Parse failed", f"Could not parse: {query}", sound="Basso")
        return 1

    event = normalize_event(data, original)
    log(f"Normalized: {json.dumps(event, ensure_ascii=False)}")
    log(f"Creating event: cal={event['calendar']} summary={event['summary']} start={event['start']} end={event['end']} loc={event['location']} allDay={event['all_day']}")

    created, result = create_event(event)
    if not created and event["calendar"] != CAL_DEFAULT:
        log(f"Create failed ({result}), retrying with default calendar")
        event["calendar"] = CAL_DEFAULT
        created, result = create_event(event)
    log(f"create {'ok' if created else 'failed'}: {result}")

    if not created:
        notify("Calendar ❌", "Create failed", result, sound="Basso")
        print(f"Failed: {result}")
        return 1

    uid = result.split("Created event:")[-1].strip()
    remove_notification("cal-parsing")

    title = f"✅ Event added: {event['summary']}"
    if event["all_day"]:
        subtitle = f"{event['start']} → {event['end']} (all-day)" if event["start"] != event["end"] else f"{event['start']} (all-day)"
    else:
        subtitle = f"{event['start']} → {event['end']}"
    message = f"📍 {event['location']}" if event["location"] else ""
    notify(title, subtitle, message, sound="Glass", execute=click_helper(uid), group=f"cal-{uid}")

    log(f"Notification sent for {uid}")
    print(f"Created: {event['summary']} ({event['start']}) in {event['calendar']} UID:{uid}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
