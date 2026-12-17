#!/usr/bin/env node
/** Cal Whittle entry point: text -> Whittle -> normalized event -> Calendar. */
import { clickHelper, createEvent, notify, removeNotification } from "./calwhittle/actions.ts";
import { CAL_DEFAULT, log } from "./calwhittle/config.ts";
import { normalizeEvent } from "./calwhittle/events.ts";
import { buildPrompt, callModel, ensureServer, extractJson } from "./calwhittle/model.ts";
import { normalizeInput, resolveRelativeDates } from "./calwhittle/query.ts";

async function main(args: string[]): Promise<number> {
  const original = normalizeInput(args);
  // Speed optimization: resolve relative dates ("zítra", "příští úterý",
  // "za týden", "next monday") to ISO dates before the model sees them.
  // At reasoning_effort=off the model is fast (~2.7s vs ~25s at high) but
  // unreliable at weekday math; with explicit dates its parses are accurate.
  const query = resolveRelativeDates(original);
  log("=== NEW REQUEST ===");
  log(`QUERY: ${query}` + (query !== original ? ` (from: ${original})` : ""));

  if (!query) {
    notify("Calendar", { subtitle: "❌ No input", message: "Type: cal <text>  e.g. cal Dentist tomorrow 3pm", sound: "Basso" });
    log("Empty query, notified");
    return 0;
  }

  notify("Calendar ⏳", { message: `Parsing: ${query.slice(0, 80)}`, group: "cal-parsing" });

  let output = "";
  if (await ensureServer()) {
    const prompt = buildPrompt(query);
    // No reasoning by default (~2.7s vs ~25s); safe because relative dates
    // were already resolved above. Low effort only as fallback.
    output = await callModel(prompt, "off", 45);
    log(`whittle off output: ${output}`);
    if (!output) {
      log("whittle off failed/empty, retrying with low effort");
      output = await callModel(prompt, "low", 90);
      log(`fallback low output: ${output}`);
    }
  }

  const data = extractJson(output);
  if (data === null) {
    log("No JSON extracted");
    log(output);
    notify("Calendar ❌", { subtitle: "Parse failed", message: `Could not parse: ${query}`, sound: "Basso" });
    return 1;
  }

  const event = normalizeEvent(data, original);
  log(`Normalized: ${JSON.stringify(event)}`);
  log(`Creating event: cal=${event.calendar} summary=${event.summary} start=${event.start} end=${event.end} loc=${event.location} allDay=${event.all_day}`);

  let [created, result] = createEvent(event);
  if (!created && event.calendar !== CAL_DEFAULT) {
    log(`Create failed (${result}), retrying with default calendar`);
    event.calendar = CAL_DEFAULT;
    [created, result] = createEvent(event);
  }
  log(`create ${created ? "ok" : "failed"}: ${result}`);

  if (!created) {
    notify("Calendar ❌", { subtitle: "Create failed", message: result, sound: "Basso" });
    console.log(`Failed: ${result}`);
    return 1;
  }

  const uid = result.split("Created event:").at(-1)?.trim() ?? "";
  removeNotification("cal-parsing");

  const title = `✅ Event added: ${event.summary}`;
  const subtitle = event.all_day
    ? (event.start !== event.end ? `${event.start} → ${event.end} (all-day)` : `${event.start} (all-day)`)
    : `${event.start} → ${event.end}`;
  const message = event.location ? `📍 ${event.location}` : "";
  notify(title, { subtitle, message, sound: "Glass", execute: clickHelper(uid), group: `cal-${uid}` });

  log(`Notification sent for ${uid}`);
  console.log(`Created: ${event.summary} (${event.start}) in ${event.calendar} UID:${uid}`);
  return 0;
}

process.exitCode = await main(process.argv.slice(2));
