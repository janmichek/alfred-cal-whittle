"""Configuration, constants and logging.

Values come from the environment, then `.env`, then defaults, so Alfred,
tests or a one-off shell can override any single value.
"""
import os
import re
import shutil
from datetime import datetime
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent


def load_env_file(path):
    """Export KEY=VALUE lines from .env without overriding the environment."""
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        key, _, value = line.removeprefix("export ").partition("=")
        key, value = key.strip(), value.strip()
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", key) or key in os.environ:
            continue
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        os.environ[key] = value


if (BASE_DIR / ".env").is_file():
    load_env_file(BASE_DIR / ".env")


def env(name, default=""):
    return os.environ.get(name) or default


# Local Whittle model server (OpenAI-compatible)
WHITTLE_URL = env("WHITTLE_URL", "http://127.0.0.1:8080").rstrip("/")
WHITTLE_SERVER_BIN = env("WHITTLE_SERVER_BIN")
WHITTLE_MODEL = env("WHITTLE_MODEL")
WHITTLE_MODEL_NAME = env("WHITTLE_MODEL_NAME", "whittle-9b")
WHITTLE_LOG = env("WHITTLE_LOG", "/tmp/whittle-server.log")

# Apple Calendar
CAL_DEFAULT = env("CAL_DEFAULT")
CAL_CALENDARS = [c.strip() for c in env("CAL_CALENDARS", CAL_DEFAULT).split(",") if c.strip()]
CAL_TIMEZONE = env("CAL_TIMEZONE", "Europe/Prague")
_LOCAL_TZ = datetime.now().astimezone()
CAL_TZ_NAME = env("CAL_TZ_NAME", _LOCAL_TZ.strftime("%Z"))
CAL_UTC_OFFSET = env("CAL_UTC_OFFSET", _LOCAL_TZ.strftime("%z")[:3] + ":" + _LOCAL_TZ.strftime("%z")[3:])
CAL_LOG = env("CAL_LOG", "/tmp/cal-whittle.log")

# External commands
TERMINAL_NOTIFIER_BIN = env("TERMINAL_NOTIFIER_BIN") or shutil.which("terminal-notifier") or "/opt/homebrew/bin/terminal-notifier"
OSASCRIPT_BIN = env("OSASCRIPT_BIN", "osascript")
NOTIF_ICON = BASE_DIR / ("icon.icns" if (BASE_DIR / "icon.icns").is_file() else "icon.png")


def log(message):
    with open(CAL_LOG, "a") as handle:
        handle.write(f"[{datetime.now():%Y-%m-%d %H:%M:%S}] {message}\n")
