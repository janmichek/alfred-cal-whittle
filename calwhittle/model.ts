/** Whittle model server: prompt, health check, auto-start, completion, JSON extraction. */
import { spawn } from "node:child_process";
import { openSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";

import {
  BASE_DIR, CAL_CALENDARS, CAL_DEFAULT, CAL_TIMEZONE, CAL_TZ_NAME, CAL_UTC_OFFSET,
  WHITTLE_LOG, WHITTLE_MODEL, WHITTLE_MODEL_NAME, WHITTLE_SERVER_BIN, WHITTLE_URL, log,
} from "./config.ts";
import { readFileSync } from "node:fs";

const PROMPT_TEMPLATE = readFileSync(join(BASE_DIR, "data", "prompt.template"), "utf8");

function fill(template: string, values: Record<string, string>): string {
  return template.replace(/\$([A-Z_]+)/g, (match, name: string) => values[name] ?? match);
}

export function buildPrompt(query: string): string {
  const now = new Date();
  const pad = (n: number) => String(n).padStart(2, "0");
  const system = fill(PROMPT_TEMPLATE, {
    CURRENT_DATE: `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())} ${pad(now.getHours())}:${pad(now.getMinutes())}`,
    CURRENT_DAY: now.toLocaleDateString("en-US", { weekday: "long" }),
    TZ_NAME: CAL_TZ_NAME,
    TIMEZONE: CAL_TIMEZONE,
    UTC_OFFSET: CAL_UTC_OFFSET,
    CAL_DEFAULT,
    CALENDARS: CAL_CALENDARS.join(", "),
  });
  return `${system}\n\nParse this text into JSON:\n\n"""${query}"""`;
}

export async function serverUp(): Promise<boolean> {
  try {
    const response = await fetch(`${WHITTLE_URL}/v1/config`, { signal: AbortSignal.timeout(2000) });
    return response.ok;
  } catch {
    return false;
  }
}

export async function ensureServer(): Promise<boolean> {
  if (await serverUp()) return true;
  if (!WHITTLE_SERVER_BIN || !WHITTLE_MODEL) {
    log("tg_server not responding and WHITTLE_SERVER_BIN/WHITTLE_MODEL are not set");
    return false;
  }
  log("tg_server not responding, starting it");
  const output = openSync(WHITTLE_LOG, "a");
  const child = spawn(WHITTLE_SERVER_BIN, [WHITTLE_MODEL, "--ctx", "65536"], {
    detached: true, stdio: ["ignore", output, output],
  });
  child.unref();
  for (let second = 1; second <= 30; second++) {
    if (await serverUp()) {
      log(`tg_server up after ${second}s`);
      return true;
    }
    await sleep(1000);
  }
  log("tg_server failed to start");
  return false;
}

interface ChatResponse {
  error?: unknown;
  choices?: Array<{ message?: { content?: string | null } }>;
}

export async function callModel(prompt: string, effort: string, timeoutSeconds: number): Promise<string> {
  const payload = JSON.stringify({
    model: WHITTLE_MODEL_NAME,
    messages: [{ role: "user", content: prompt }],
    reasoning_effort: effort,
    max_tokens: 512,
    stream: false,
  });
  let data: ChatResponse;
  try {
    const response = await fetch(`${WHITTLE_URL}/v1/chat/completions`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: payload,
      signal: AbortSignal.timeout(timeoutSeconds * 1000),
    });
    data = await response.json() as ChatResponse;
  } catch (error) {
    log(`model call failed (${effort}): ${error}`);
    return "";
  }
  if (data.error !== undefined) {
    log(`server error: ${JSON.stringify(data.error)}`);
    return "";
  }
  return data.choices?.[0]?.message?.content ?? "";
}

/** Return the first JSON object in the model output, or null. */
export function extractJson(text: string): Record<string, unknown> | null {
  const clean = text.replace(/\x1b\[[0-9;?]*[a-zA-Z]/g, "").replace(/\r/g, "");
  for (const match of clean.matchAll(/\{[^{}]*\}/gs)) {
    try {
      return JSON.parse(match[0]) as Record<string, unknown>;
    } catch {
      // not valid JSON, try the next candidate
    }
  }
  return null;
}
