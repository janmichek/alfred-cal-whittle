/** Side effects: create the Calendar event, notify, click helper. */
import { spawnSync } from "node:child_process";
import { chmodSync, writeFileSync } from "node:fs";
import { readFileSync } from "node:fs";
import { join } from "node:path";

import { BASE_DIR, NOTIF_ICON, OSASCRIPT_BIN, TERMINAL_NOTIFIER_BIN } from "./config.ts";
import type { CalendarEvent } from "./events.ts";

const EVENT_APPLESCRIPT = readFileSync(join(BASE_DIR, "data", "create_event.applescript"), "utf8");

export function createEvent(event: CalendarEvent): [boolean, string] {
  const args = [
    "-", event.calendar, event.summary, event.start, event.end,
    event.location, event.description, event.all_day ? "true" : "false",
  ];
  const result = spawnSync(OSASCRIPT_BIN, args, { input: EVENT_APPLESCRIPT, encoding: "utf8" });
  if (result.error) return [false, String(result.error)];
  const output = `${result.stdout ?? ""}${result.stderr ?? ""}`.trim();
  return [result.status === 0 && output.includes("Created event"), output];
}

interface NotifyOptions {
  subtitle?: string;
  message?: string;
  sound?: string;
  execute?: string;
  group?: string;
}

export function notify(title: string, { subtitle = "", message = "", sound = "", execute = "", group = "" }: NotifyOptions = {}): void {
  const args = ["-title", title, "-message", message, "-appIcon", NOTIF_ICON];
  if (subtitle) args.push("-subtitle", subtitle);
  if (sound) args.push("-sound", sound);
  if (execute) args.push("-execute", execute);
  if (group) args.push("-group", group);
  const result = spawnSync(TERMINAL_NOTIFIER_BIN, args);
  if (!result.error && result.status === 0) return;
  const script = `display notification "${message}" with title "${title}" subtitle "${subtitle}"`;
  spawnSync(OSASCRIPT_BIN, ["-e", script]);
}

export function removeNotification(group: string): void {
  spawnSync(TERMINAL_NOTIFIER_BIN, ["-remove", group]);
}

export function clickHelper(uid: string): string {
  const path = `/tmp/cal_click_${uid}.sh`;
  const url = `ical://ekevent/${encodeURIComponent(uid)}?method=show&options=more`;
  writeFileSync(path, `#!/bin/bash\nopen "${url}" 2>/dev/null || open -a Calendar\n`);
  chmodSync(path, 0o755);
  return path;
}
