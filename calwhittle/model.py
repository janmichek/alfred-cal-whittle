"""Whittle model server: prompt, health check, auto-start, completion, JSON extraction."""
import json
import re
import subprocess
import time
import urllib.request
from datetime import datetime
from string import Template

from .config import (
    BASE_DIR, CAL_CALENDARS, CAL_DEFAULT, CAL_TIMEZONE, CAL_TZ_NAME, CAL_UTC_OFFSET,
    WHITTLE_LOG, WHITTLE_MODEL, WHITTLE_MODEL_NAME, WHITTLE_SERVER_BIN, WHITTLE_URL, log,
)

PROMPT = Template((BASE_DIR / "data" / "prompt.template").read_text())


def build_prompt(query):
    now = datetime.now()
    system = PROMPT.substitute(
        CURRENT_DATE=now.strftime("%Y-%m-%d %H:%M"),
        CURRENT_DAY=now.strftime("%A"),
        TZ_NAME=CAL_TZ_NAME,
        TIMEZONE=CAL_TIMEZONE,
        UTC_OFFSET=CAL_UTC_OFFSET,
        CAL_DEFAULT=CAL_DEFAULT,
        CALENDARS=", ".join(CAL_CALENDARS),
    )
    return f'{system}\n\nParse this text into JSON:\n\n"""{query}"""'


def server_up():
    try:
        with urllib.request.urlopen(WHITTLE_URL + "/v1/config", timeout=2):
            return True
    except OSError:
        return False


def ensure_server():
    if server_up():
        return True
    if not (WHITTLE_SERVER_BIN and WHITTLE_MODEL):
        log("tg_server not responding and WHITTLE_SERVER_BIN/WHITTLE_MODEL are not set")
        return False
    log("tg_server not responding, starting it")
    with open(WHITTLE_LOG, "ab") as output:
        subprocess.Popen(
            [WHITTLE_SERVER_BIN, WHITTLE_MODEL, "--ctx", "65536"],
            stdout=output, stderr=output, start_new_session=True,
        )
    for second in range(1, 31):
        if server_up():
            log(f"tg_server up after {second}s")
            return True
        time.sleep(1)
    log("tg_server failed to start")
    return False


def call_model(prompt, effort, timeout):
    payload = json.dumps({
        "model": WHITTLE_MODEL_NAME,
        "messages": [{"role": "user", "content": prompt}],
        "reasoning_effort": effort,
        "max_tokens": 512,
        "stream": False,
    }).encode()
    request = urllib.request.Request(
        WHITTLE_URL + "/v1/chat/completions", data=payload,
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            data = json.load(response)
    except (OSError, ValueError) as error:
        log(f"model call failed ({effort}): {error}")
        return ""
    if "error" in data:
        log(f"server error: {data['error']}")
        return ""
    try:
        return data["choices"][0]["message"].get("content") or ""
    except (KeyError, IndexError):
        return ""


def extract_json(text):
    """Return the first JSON object in the model output, or None."""
    text = re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", text).replace("\r", "")
    for match in re.finditer(r"\{[^{}]*\}", text, re.S):
        try:
            return json.loads(match.group())
        except json.JSONDecodeError:
            continue
    return None
