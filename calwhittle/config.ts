/** Configuration, constants and logging.
 *
 * Values come from the environment, then `.env`, then defaults, so Alfred,
 * tests or a one-off shell can override any single value.
 */
import { appendFileSync, existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

export const BASE_DIR = dirname(dirname(fileURLToPath(import.meta.url)));

function loadEnvFile(path: string): void {
  for (const raw of readFileSync(path, "utf8").split("\n")) {
    let line = raw.trim();
    if (!line || line.startsWith("#")) continue;
    line = line.replace(/^export /, "");
    const eq = line.indexOf("=");
    if (eq === -1) continue;
    const key = line.slice(0, eq).trim();
    let value = line.slice(eq + 1).trim();
    if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(key) || key in process.env) continue;
    if (value.length >= 2 && value[0] === value[value.length - 1] && "\"'".includes(value[0])) {
      value = value.slice(1, -1);
    }
    process.env[key] = value;
  }
}

const envFile = join(BASE_DIR, ".env");
if (existsSync(envFile)) loadEnvFile(envFile);

export function env(name: string, fallback = ""): string {
  return process.env[name] || fallback;
}

const offsetMinutes = -new Date().getTimezoneOffset();
const sign = offsetMinutes >= 0 ? "+" : "-";
const absMinutes = Math.abs(offsetMinutes);
const localOffset = `${sign}${String(Math.floor(absMinutes / 60)).padStart(2, "0")}:${String(absMinutes % 60).padStart(2, "0")}`;
const localTzName = new Intl.DateTimeFormat("en-US", { timeZoneName: "short" })
  .formatToParts(new Date()).find((part) => part.type === "timeZoneName")?.value ?? "";

// Local Whittle model server (OpenAI-compatible)
export const WHITTLE_URL = env("WHITTLE_URL", "http://127.0.0.1:8080").replace(/\/+$/, "");
export const WHITTLE_SERVER_BIN = env("WHITTLE_SERVER_BIN");
export const WHITTLE_MODEL = env("WHITTLE_MODEL");
export const WHITTLE_MODEL_NAME = env("WHITTLE_MODEL_NAME", "whittle-9b");
export const WHITTLE_LOG = env("WHITTLE_LOG", "/tmp/whittle-server.log");

// Apple Calendar
export const CAL_DEFAULT = env("CAL_DEFAULT");
export const CAL_CALENDARS = env("CAL_CALENDARS", CAL_DEFAULT)
  .split(",").map((calendar) => calendar.trim()).filter(Boolean);
export const CAL_TIMEZONE = env("CAL_TIMEZONE", "Europe/Prague");
export const CAL_TZ_NAME = env("CAL_TZ_NAME", localTzName);
export const CAL_UTC_OFFSET = env("CAL_UTC_OFFSET", localOffset);
export const CAL_LOG = env("CAL_LOG", "/tmp/cal-whittle.log");

// External commands
export const TERMINAL_NOTIFIER_BIN = env("TERMINAL_NOTIFIER_BIN", "terminal-notifier");
export const OSASCRIPT_BIN = env("OSASCRIPT_BIN", "osascript");
export const MEDIA_DIR = join(BASE_DIR, "media");
export const NOTIF_ICON = join(MEDIA_DIR, existsSync(join(MEDIA_DIR, "icon.icns")) ? "icon.icns" : "icon.png");

export function log(message: string): void {
  const now = new Date();
  const pad = (n: number) => String(n).padStart(2, "0");
  const stamp = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())} ${pad(now.getHours())}:${pad(now.getMinutes())}:${pad(now.getSeconds())}`;
  appendFileSync(CAL_LOG, `[${stamp}] ${message}\n`);
}
