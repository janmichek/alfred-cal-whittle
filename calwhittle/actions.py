"""Side effects: create the Calendar event, notify, click helper."""
import subprocess
import urllib.parse
from pathlib import Path

from .config import BASE_DIR, NOTIF_ICON, OSASCRIPT_BIN, TERMINAL_NOTIFIER_BIN

EVENT_APPLESCRIPT = (BASE_DIR / "data" / "create_event.applescript").read_text()


def create_event(event):
    args = [
        OSASCRIPT_BIN, "-", event["calendar"], event["summary"], event["start"], event["end"],
        event["location"], event["description"], "true" if event["all_day"] else "false",
    ]
    try:
        result = subprocess.run(args, input=EVENT_APPLESCRIPT, text=True, capture_output=True)
    except OSError as error:
        return False, str(error)
    output = (result.stdout + result.stderr).strip()
    return result.returncode == 0 and "Created event" in output, output


def notify(title, subtitle="", message="", sound="", execute="", group=""):
    args = [TERMINAL_NOTIFIER_BIN, "-title", title, "-message", message, "-appIcon", str(NOTIF_ICON)]
    if subtitle:
        args += ["-subtitle", subtitle]
    if sound:
        args += ["-sound", sound]
    if execute:
        args += ["-execute", execute]
    if group:
        args += ["-group", group]
    try:
        if subprocess.run(args, capture_output=True).returncode == 0:
            return
    except OSError:
        pass
    script = f'display notification "{message}" with title "{title}" subtitle "{subtitle}"'
    try:
        subprocess.run([OSASCRIPT_BIN, "-e", script], capture_output=True)
    except OSError:
        pass


def remove_notification(group):
    try:
        subprocess.run([TERMINAL_NOTIFIER_BIN, "-remove", group], capture_output=True)
    except OSError:
        pass


def click_helper(uid):
    path = Path(f"/tmp/cal_click_{uid}.sh")
    url = "ical://ekevent/" + urllib.parse.quote(uid, safe="") + "?method=show&options=more"
    path.write_text(f'#!/bin/bash\nopen "{url}" 2>/dev/null || open -a Calendar\n')
    path.chmod(0o755)
    return str(path)
