"""Event normalization: calendar aliases, date formats and duration fixes."""
import re
from datetime import date, datetime, timedelta

from .config import CAL_CALENDARS, CAL_DEFAULT

DATE_FORMATS = ("%Y-%m-%d %H:%M", "%Y-%m-%d", "%d.%m.%Y %H:%M", "%d.%m.%Y", "%d.%m. %H:%M", "%Y/%m/%d %H:%M")


def parse_dt(value):
    for fmt in DATE_FORMATS:
        try:
            parsed = datetime.strptime(value, fmt)
        except ValueError:
            continue
        if parsed.year == 1900:  # format without a year
            parsed = parsed.replace(year=date.today().year)
        return parsed
    return None


def normalize_date(value, all_day):
    value = value.strip().replace("T", " ").rstrip("Z").strip()
    value = re.sub(r"^(\d{4}-\d{2}-\d{2} \d{1,2}:\d{2}):\d{2}$", r"\1", value)
    parsed = parse_dt(value)
    if parsed is None:
        return value
    if all_day:
        return parsed.strftime("%Y-%m-%d")
    if " " not in value:
        return parsed.strftime("%Y-%m-%d 10:00")
    return parsed.strftime("%Y-%m-%d %H:%M")


def normalize_calendar(name):
    if name in CAL_CALENDARS:
        return name
    if name:
        low = name.lower()
        for calendar in CAL_CALENDARS:
            if calendar.lower() == low:
                return calendar
        for calendar in CAL_CALENDARS:
            if low in calendar.lower() or calendar.lower() in low:
                return calendar
    return CAL_DEFAULT


def normalize_event(data, original):
    summary = (data.get("summary") or "").strip() or "Untitled Event"
    summary = summary[:80].replace('"', "").replace("'", "")
    all_day = bool(data.get("allDay", False))
    start = normalize_date(data.get("start") or "", all_day)
    end = normalize_date(data.get("end") or "", all_day)
    location = data.get("location") or ""
    description = data.get("description") or original
    description = (description[:500] + ("..." if len(description) > 500 else "")).replace("\n", " | ")
    calendar = normalize_calendar((data.get("calendar") or "").strip())

    if all_day:
        start, end = start.split(" ")[0], end.split(" ")[0]
        start_dt, end_dt = parse_dt(start), parse_dt(end)
        if start_dt and end_dt and end_dt < start_dt:
            end = start
    else:
        if " " not in start:
            start += " 10:00"
        start_dt = parse_dt(start)
        if " " not in end:
            end = (start_dt + timedelta(hours=1)).strftime("%Y-%m-%d %H:%M") if start_dt else start
        start_dt, end_dt = parse_dt(start), parse_dt(end)
        if start_dt and end_dt:
            if end_dt <= start_dt:
                end = (start_dt + timedelta(hours=1)).strftime("%Y-%m-%d %H:%M")
            elif end_dt - start_dt == timedelta(days=1):
                # The model sometimes turns a single time into a 24h event.
                times = re.findall(r"\d{1,2}:\d{2}", original)
                has_range = bool(re.search(r"\d{1,2}:\d{2}\s*[-–—]\s*\d{1,2}:\d{2}|\d{1,2}:\d{2}\s*do\s*\d{1,2}:\d{2}", original, re.I))
                if len(times) == 1 and not has_range:
                    end = (start_dt + timedelta(hours=1)).strftime("%Y-%m-%d %H:%M")

    return {
        "summary": summary, "start": start, "end": end, "location": location,
        "description": description, "calendar": calendar, "all_day": all_day,
    }
