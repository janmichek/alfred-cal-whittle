/** Input handling: argument joining, NFC normalization, relative dates. */

const WEEKDAYS: Record<string, number> = {
  "pondělí": 0, "pondeli": 0,
  "úterý": 1, "utery": 1,
  "středu": 2, "stredu": 2, "středa": 2, "streda": 2,
  "čtvrtek": 3, "ctvrtek": 3,
  "pátek": 4, "patek": 4,
  "sobotu": 5, "sobota": 5,
  "neděli": 6, "nedeli": 6, "neděle": 6, "nedele": 6,
  "monday": 0, "tuesday": 1, "wednesday": 2, "thursday": 3,
  "friday": 4, "saturday": 5, "sunday": 6,
};

function iso(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

function addDays(date: Date, days: number): Date {
  const copy = new Date(date);
  copy.setDate(copy.getDate() + days);
  return copy;
}

/** Python-style weekday: Monday=0 .. Sunday=6. */
function weekday(date: Date): number {
  return (date.getDay() + 6) % 7;
}

/** Rewrite Czech/English relative dates to ISO dates.
 *
 * The model at reasoning_effort=off is fast but unreliable at weekday math,
 * while explicit dates parse perfectly. Measured: ~2.7s per parse at off vs
 * ~25s at high effort, with the same accuracy once dates are pre-resolved.
 */
export function resolveRelativeDates(text: string): string {
  const today = new Date();
  const mondayNextWeek = addDays(today, 7 - weekday(today));

  return text
    .replace(/\b(pozítří|pozitri)\b/gi, iso(addDays(today, 2)))
    .replace(/\b(zítra|zitra|tomorrow)\b/gi, iso(addDays(today, 1)))
    .replace(/\b(dnes|today)\b/gi, iso(today))
    .replace(/\b(za\s+týden|za\s+tyden|in\s+a\s+week)\b/gi, iso(addDays(today, 7)))
    .replace(/\bza\s+(\d+)\s+dn(?:í|i|y)\b/gi, (_match, count: string) => iso(addDays(today, Number(count))))
    .replace(/\b(příští\s+týden|pristi\s+tyden|next\s+week)\b/gi, iso(mondayNextWeek))
    .replace(/\b(příští|pristi|next)\s+([a-zá-ž]+)/gi, (match, _prefix: string, word: string) => {
      const offset = WEEKDAYS[word.toLowerCase()];
      return offset === undefined ? match : iso(addDays(mondayNextWeek, offset));
    });
}

export function normalizeInput(args: string[]): string {
  let text = args.join(" ").trim();
  if (text === "{query}") text = "";
  return text.normalize("NFC");
}
