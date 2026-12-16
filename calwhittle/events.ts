/** Event normalization: calendar aliases, date formats and duration fixes. */
import { CAL_CALENDARS, CAL_DEFAULT } from "./config.ts";

export interface ModelEvent {
  summary?: string;
  start?: string;
  end?: string;
  location?: string;
  description?: string;
  calendar?: string;
  allDay?: boolean;
}

export interface CalendarEvent {
  summary: string;
  start: string;
  end: string;
  location: string;
  description: string;
  calendar: string;
  all_day: boolean;
}

const pad = (n: number) => String(n).padStart(2, "0");
const formatDate = (date: Date) => `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
const formatDateTime = (date: Date) => `${formatDate(date)} ${pad(date.getHours())}:${pad(date.getMinutes())}`;

/** Parse the date shapes the model can emit; null when unrecognized. */
export function parseDt(value: string): Date | null {
  let match = /^(\d{4})-(\d{2})-(\d{2})(?: (\d{1,2}):(\d{2}))?$/.exec(value);
  if (match) return new Date(+match[1], +match[2] - 1, +match[3], +(match[4] ?? 0), +(match[5] ?? 0));
  match = /^(\d{1,2})\.(\d{1,2})\.(\d{4})(?: (\d{1,2}):(\d{2}))?$/.exec(value);
  if (match) return new Date(+match[3], +match[2] - 1, +match[1], +(match[4] ?? 0), +(match[5] ?? 0));
  match = /^(\d{1,2})\.(\d{1,2})\.(?: (\d{1,2}):(\d{2}))?$/.exec(value);
  if (match) return new Date(new Date().getFullYear(), +match[2] - 1, +match[1], +(match[3] ?? 0), +(match[4] ?? 0));
  match = /^(\d{4})\/(\d{1,2})\/(\d{1,2})(?: (\d{1,2}):(\d{2}))?$/.exec(value);
  if (match) return new Date(+match[1], +match[2] - 1, +match[3], +(match[4] ?? 0), +(match[5] ?? 0));
  return null;
}

export function normalizeDate(value: string, allDay: boolean): string {
  const cleaned = value.trim().replaceAll("T", " ").replace(/Z+$/, "").trim()
    .replace(/^(\d{4}-\d{2}-\d{2} \d{1,2}:\d{2}):\d{2}$/, "$1");
  const parsed = parseDt(cleaned);
  if (!parsed) return cleaned;
  if (allDay) return formatDate(parsed);
  if (!cleaned.includes(" ")) return `${formatDate(parsed)} 10:00`;
  return formatDateTime(parsed);
}

export function normalizeCalendar(name: string): string {
  if (CAL_CALENDARS.includes(name)) return name;
  if (name) {
    const low = name.toLowerCase();
    const exact = CAL_CALENDARS.find((calendar) => calendar.toLowerCase() === low);
    if (exact) return exact;
    const partial = CAL_CALENDARS.find((calendar) => calendar.toLowerCase().includes(low) || low.includes(calendar.toLowerCase()));
    if (partial) return partial;
  }
  return CAL_DEFAULT;
}

export function normalizeEvent(data: ModelEvent, original: string): CalendarEvent {
  const summary = ((data.summary ?? "").trim() || "Untitled Event").slice(0, 80).replaceAll('"', "").replaceAll("'", "");
  const allDay = Boolean(data.allDay);
  let start = normalizeDate(data.start ?? "", allDay);
  let end = normalizeDate(data.end ?? "", allDay);
  const location = data.location ?? "";
  const rawDescription = data.description || original;
  const description = (rawDescription.slice(0, 500) + (rawDescription.length > 500 ? "..." : "")).replaceAll("\n", " | ");
  const calendar = normalizeCalendar((data.calendar ?? "").trim());

  if (allDay) {
    start = start.split(" ")[0];
    end = end.split(" ")[0];
    const startDt = parseDt(start);
    const endDt = parseDt(end);
    if (startDt && endDt && endDt < startDt) end = start;
  } else {
    if (!start.includes(" ")) start += " 10:00";
    const startDt = parseDt(start);
    if (!end.includes(" ") && startDt) end = formatDateTime(new Date(startDt.getTime() + 3600_000));
    const startDate = parseDt(start);
    const endDate = parseDt(end);
    if (startDate && endDate) {
      if (endDate <= startDate) {
        end = formatDateTime(new Date(startDate.getTime() + 3600_000));
      } else {
        // The model sometimes turns a single time into a same-time-next-day event.
        const nextDay = new Date(startDate);
        nextDay.setDate(nextDay.getDate() + 1);
        const sameClock = endDate.getHours() === startDate.getHours() && endDate.getMinutes() === startDate.getMinutes();
        const times = original.match(/\d{1,2}:\d{2}/g) ?? [];
        const hasRange = /\d{1,2}:\d{2}\s*[-–—]\s*\d{1,2}:\d{2}|\d{1,2}:\d{2}\s*do\s*\d{1,2}:\d{2}/i.test(original);
        if (sameClock && nextDay.toDateString() === endDate.toDateString() && times.length === 1 && !hasRange) {
          end = formatDateTime(new Date(startDate.getTime() + 3600_000));
        }
      }
    }
  }

  return { summary, start, end, location, description, calendar, all_day: allDay };
}
