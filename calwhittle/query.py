"""Input handling: argument joining, NFC normalization, relative dates."""
import re
import unicodedata
from datetime import date, timedelta

WEEKDAYS = {
    "pondělí": 0, "pondeli": 0,
    "úterý": 1, "utery": 1,
    "středu": 2, "stredu": 2, "středa": 2, "streda": 2,
    "čtvrtek": 3, "ctvrtek": 3,
    "pátek": 4, "patek": 4,
    "sobotu": 5, "sobota": 5,
    "neděli": 6, "nedeli": 6, "neděle": 6, "nedele": 6,
    "monday": 0, "tuesday": 1, "wednesday": 2, "thursday": 3,
    "friday": 4, "saturday": 5, "sunday": 6,
}


def resolve_relative_dates(text):
    """Rewrite Czech/English relative dates to ISO dates.

    The model at reasoning_effort=off is fast but unreliable at weekday math,
    while explicit dates parse perfectly. Measured: ~2.7s per parse at off vs
    ~25s at high effort, with the same accuracy once dates are pre-resolved.
    """
    today = date.today()
    monday_next_week = today + timedelta(days=7 - today.weekday())

    def next_weekday(match):
        offset = WEEKDAYS.get(match.group(2).lower())
        return (monday_next_week + timedelta(days=offset)).isoformat() if offset is not None else match.group(0)

    text = re.sub(r"\b(pozítří|pozitri)\b", (today + timedelta(days=2)).isoformat(), text, flags=re.I)
    text = re.sub(r"\b(zítra|zitra|tomorrow)\b", (today + timedelta(days=1)).isoformat(), text, flags=re.I)
    text = re.sub(r"\b(dnes|today)\b", today.isoformat(), text, flags=re.I)
    text = re.sub(r"\b(za\s+týden|za\s+tyden|in\s+a\s+week)\b", (today + timedelta(days=7)).isoformat(), text, flags=re.I)
    text = re.sub(r"\bza\s+(\d+)\s+dn(?:í|i|y)\b", lambda m: (today + timedelta(days=int(m.group(1)))).isoformat(), text, flags=re.I)
    text = re.sub(r"\b(příští\s+týden|pristi\s+tyden|next\s+week)\b", monday_next_week.isoformat(), text, flags=re.I)
    return re.sub(r"\b(příští|pristi|next)\s+([a-zá-ž]+)", next_weekday, text, flags=re.I)


def normalize_input(args):
    text = " ".join(args).strip()
    if text == "{query}":
        text = ""
    return unicodedata.normalize("NFC", text)
