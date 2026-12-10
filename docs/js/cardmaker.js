// cardmaker.js
//
// Reads one incident report with the pilot's two frozen codebooks and returns its
// incident cards as the model writes them. Used by the live card maker on
// toolkit.html, with the visitor's own Anthropic API key. Same model, effort, system prompt and output
// schema as the pilot runs (project/R/09_code_reports_llm.R); the only differences
// are that the request is streamed rather than batched, and that a link is first
// fetched in a call of its own with the web fetch tool, then read like pasted text.

export const MODEL = "claude-opus-5-5";
export const EFFORT = "medium";
export const MAX_TOKENS = 16000;
// US dollars per million tokens at standard (not batch) prices
export const PRICES = { input: 4.0, cache_write: 5.0, cache_read: 0.2, output: 20.0 };

export function costOf(u) {
  if (!u) return 0;
  return ((u.input_tokens || 0) * PRICES.input + (u.cache_creation_input_tokens || 0) * PRICES.cache_write +
    (u.cache_read_input_tokens || 0) * PRICES.cache_read + (u.output_tokens || 0) * PRICES.output) / 1e6;
}

function addUsage(a, b) {
  const out = { ...a };
  for (const k of ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]) {
    out[k] = (a[k] || 0) + ((b && b[k]) || 0);
  }
  return out;
}

// The user turn. ReliefWeb reports reached the model as a header (title, type,
// source, date) and the page text; other sources follow the same order.
export function userContent(src) {
  const date = src.date ? `Date: ${src.date}` : "Date: not given; use the date printed in the report, if any";
  if (src.kind === "pdf") {
    return [
      { type: "document", source: { type: "base64", media_type: "application/pdf", data: src.data }, title: src.name },
      { type: "text", text: `The report is the attached PDF file.\nTitle: ${src.name}\nType: PDF document\n${date}` },
    ];
  }
  return [{
    type: "text",
    text: `Title: ${src.title || "not given"}\nType: ${src.type || "pasted text"}\nSource: ${src.source || "not given"}\n${date}\n\n${src.text}`,
  }];
}

// Picks complete incident cards and totals out of the JSON as it streams in, so
// each card can be shown as soon as the model has finished writing it.
export class CardStream {
  constructor(emit) { this.emit = emit; this.reset(); }
  reset() {
    Object.assign(this, { buf: "", i: 0, depth: 0, inStr: false, esc: false, strStart: -1, lastKey: null,
      arrayKey: null, objStart: -1, sentCode: false, sentReason: false });
  }
  push(text) {
    this.buf += text;
    for (; this.i < this.buf.length; this.i++) {
      const c = this.buf[this.i];
      if (this.inStr) {
        if (this.esc) this.esc = false;
        else if (c === "\\") this.esc = true;
        else if (c === '"') { this.inStr = false; if (this.depth === 1) this.lastKey = this.buf.slice(this.strStart + 1, this.i); }
        continue;
      }
      if (c === '"') { this.inStr = true; this.strStart = this.i; continue; }
      if (c === "{" || c === "[") {
        this.depth++;
        if (this.depth === 2 && c === "[") this.arrayKey = this.lastKey;
        if (this.depth === 3 && c === "{") this.objStart = this.i;
        continue;
      }
      if (c === "}" || c === "]") {
        if (this.depth === 3 && c === "}" && this.objStart >= 0) {
          try {
            const obj = JSON.parse(this.buf.slice(this.objStart, this.i + 1));
            this.emit({ type: this.arrayKey === "incidents" ? "incident" : "total", data: obj });
          } catch (e) { /* the final parse will report it */ }
          this.objStart = -1;
        }
        this.depth--;
      }
    }
    if (!this.sentCode) {
      const m = this.buf.match(/"attack_hc"\s*:\s*"(yes|no)"/);
      if (m) { this.sentCode = true; this.emit({ type: "attack_hc", data: m[1] }); }
    }
    if (!this.sentReason) {
      const m = this.buf.match(/"reason"\s*:\s*"((?:[^"\\]|\\.)*)"/);
      if (m) { this.sentReason = true; this.emit({ type: "reason", data: JSON.parse('"' + m[1] + '"') }); }
    }
  }
}

// A link takes two calls. The first fetches the page with the web fetch tool and
// asks for nothing else; the second reads the fetched page with the pilot's prompt
// and schema and no tools, exactly as a pasted report. The API refuses the schema
// and the web fetch tool in one request: the combined grammar is too large to compile.
// The basic version of the tool is called directly, so the whole page comes back.
export const FETCH_TOOL = { type: "web_fetch_20250910", name: "web_fetch", max_uses: 1, max_content_tokens: 60000 };

// Returns {source, usage} with the page as a text or PDF source, or {error, usage}
// with the tool's error code ("no_fetch" if the model did not call the tool).
export async function fetchPage({ client, url, date, signal }) {
  const messages = [{
    role: "user",
    content: `Fetch this web page once with the web fetch tool: ${url}\n` +
      "Do not follow links from it. When it has been fetched, reply with the single word: done.",
  }];
  let usage = {};
  let found = null;
  for (let turn = 0; turn < 3 && !found; turn++) {
    const msg = await client.messages.create(
      { model: MODEL, max_tokens: 2000, output_config: { effort: "low" }, tools: [FETCH_TOOL], messages }, { signal });
    usage = addUsage(usage, msg.usage);
    found = msg.content.find((b) => b.type === "web_fetch_tool_result") || null;
    if (found || msg.stop_reason !== "pause_turn") break;
    messages.push({ role: "assistant", content: msg.content });
  }
  if (!found) return { error: "no_fetch", usage };
  const r = found.content || {};
  if (r.type === "web_fetch_tool_result_error") return { error: r.error_code || "unavailable", usage };
  const doc = r.content || {}, src = doc.source || {};
  if (src.type === "base64" && src.media_type === "application/pdf") {
    const file = decodeURIComponent(new URL(url).pathname.split("/").pop() || "") || url;
    return { source: { kind: "pdf", name: doc.title || file, data: src.data, date }, usage };
  }
  if (src.type === "text" && src.data) {
    // A map, dashboard or app built by scripts comes back as little more than its title
    if (src.data.split(/\s+/).filter(Boolean).length < 40) return { error: "little_text", usage };
    return { source: { kind: "text", title: doc.title || "", type: "web page", source: r.url || url, text: src.data, date }, usage };
  }
  return { error: "unsupported_content_type", usage };
}

// Links the web fetch tool cannot read: social media sites need a login and block
// automated reading, and the model does not watch videos. Checked before any call.
const NO_FETCH_HOSTS = /(^|\.)(facebook\.com|fb\.com|fb\.watch|instagram\.com|tiktok\.com|x\.com|twitter\.com|youtube\.com|youtu\.be|linkedin\.com|threads\.net)$/i;
export function unreadableLink(url) {
  let host;
  try { host = new URL(url).hostname; } catch (e) { return null; }
  return NO_FETCH_HOSTS.test(host) ? host.replace(/^www\./, "") : null;
}

// The API can refuse to compile a large output schema. The same request is then sent
// with the schema written out after the report instead of enforced, and the JSON is
// read from the answer.
function grammarRefused(err) {
  const msg = `${(err && err.message) || ""} ${JSON.stringify((err && err.error) || {})}`;
  return Boolean(err && err.status === 400 && /grammar is too large|too complex for compilation|schema is too complex/i.test(msg));
}
function parseAnswer(text) {
  const a = text.indexOf("{"), b = text.lastIndexOf("}");
  if (a < 0 || b <= a) return null;
  try {
    const r = JSON.parse(text.slice(a, b + 1));
    if (!r || typeof r !== "object") return null;
    r.incidents = Array.isArray(r.incidents) ? r.incidents : [];
    r.totals = Array.isArray(r.totals) ? r.totals : [];
    return r;
  } catch (e) { return null; }
}

// Codes one report. `client` is an Anthropic client; `onEvent` receives
// {type: "stage" | "attack_hc" | "reason" | "incident" | "total" | "fetch_error", data}.
export async function codeReport({ client, system, schema, source, onEvent, signal }) {
  let usage = {};
  if (source.kind === "url") {
    onEvent({ type: "stage", data: "fetching" });
    const f = await fetchPage({ client, url: source.url, date: source.date, signal });
    usage = addUsage(usage, f.usage);
    if (!f.source) {
      onEvent({ type: "fetch_error", data: f.error });
      return { result: null, text: "", fetch_error: f.error, stop_reason: null, model: MODEL, usage, cost: costOf(usage) };
    }
    onEvent({ type: "stage", data: "fetched" });
    source = f.source;
  }
  const read = async (enforce) => {
    const stream_ = new CardStream(onEvent);
    const content = userContent(source);
    if (!enforce) {
      content.push({ type: "text", text: "Answer with one JSON object and nothing else. It must follow this JSON schema exactly:\n" + JSON.stringify(schema) });
    }
    const stream = client.messages.stream({
      model: MODEL,
      max_tokens: MAX_TOKENS,
      system: [{ type: "text", text: system, cache_control: { type: "ephemeral" } }],
      output_config: enforce ? { effort: EFFORT, format: { type: "json_schema", schema } } : { effort: EFFORT },
      messages: [{ role: "user", content }],
    }, { signal });
    for await (const ev of stream) {
      if (ev.type === "content_block_start") {
        const b = ev.content_block;
        if (b.type === "thinking") onEvent({ type: "stage", data: "thinking" });
        else if (b.type === "text") { stream_.reset(); onEvent({ type: "stage", data: "writing" }); }
      } else if (ev.type === "content_block_delta" && ev.delta.type === "text_delta") {
        stream_.push(ev.delta.text);
      }
    }
    return stream.finalMessage();
  };
  let last, enforced = true;
  try {
    last = await read(true);
  } catch (err) {
    if (!grammarRefused(err)) throw err;
    enforced = false;
    last = await read(false);
  }
  usage = addUsage(usage, last.usage);
  const texts = last.content.filter((b) => b.type === "text").map((b) => b.text);
  const text = texts.length ? texts[texts.length - 1] : "";
  const result = parseAnswer(text);
  return { result, text, schema_enforced: enforced, stop_reason: last.stop_reason, model: last.model, usage, cost: costOf(usage) };
}

// ---- Cards -------------------------------------------------------------------------

const SIGN = {
  direct_hit: "the facility itself was struck", repeat_strike: "struck before", double_tap: "a second strike on responders",
  marked_or_notified: "marked or notified", precision_weapon: "precision weapon named",
  military_use_claimed: "a party claims military use", warning_given: "a warning was given",
};
const esc = (s) => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const nice = (x) => (x === null || x === undefined || x === "" ? "not stated" : String(x).replace(/_/g, " "));
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
export function fmtDate(d) {
  if (!d) return "";
  const [y, m, day] = d.split("-");
  return day ? `${Number(day)} ${MONTHS[Number(m) - 1]} ${y}` : `${MONTHS[Number(m) - 1]} ${y}`;
}

function harm(c) {
  const part = (label, k, i) => {
    const bits = [];
    if (c[k] !== null && c[k] !== undefined) bits.push(`${c[k]} killed`);
    if (c[i] !== null && c[i] !== undefined) bits.push(`${c[i]} injured`);
    return bits.length ? `${label}: ${bits.join(", ")}` : null;
  };
  const out = [part("health workers", "hw_killed", "hw_injured"), part("patients", "patients_killed", "patients_injured"),
    part("others", "others_killed", "others_injured")].filter(Boolean);
  if (c.hw_kidnapped) out.push(`${c.hw_kidnapped} health workers kidnapped`);
  if (c.hw_arrested) out.push(`${c.hw_arrested} health workers arrested`);
  return out.length ? out.join("; ") : "no numbers given";
}

// The questions on every card, in order; `group` ties each row to the codebook.
export function cardRows(c) {
  const amb = (c.targets || []).includes("health_transport")
    ? `yes${c.transport_n ? ` (${c.transport_n})` : ""}, ${nice(c.transport_harm)}` : "none reported";
  const signs = (c.intent_signs || []).length ? c.intent_signs.map((s) => SIGN[s] || nice(s)).join("; ") : "none stated";
  return [
    ["what", "Health care attacked", `yes: ${(c.targets || []).map(nice).join(", ")}`],
    ["what", "Facility", `${nice(c.facility_type)}; ${nice(c.facility_harm)}; ${nice(c.location)}`],
    ["who", "Anyone killed", nice(c.any_death)],
    ["who", "Who was harmed", harm(c)],
    ["what", "Ambulances", amb + (c.emergency_services === "yes" ? "; emergency crews attacked" : "")],
    ["how", "Weapon", nice(c.weapon)],
    ["how", "Carried out by", `${c.perpetrator_name || "not named"} (${nice(c.perpetrator_type)})`],
    ["intent", "Intent, as reported", nice(c.intent_as_reported)],
    ["intent", "Signs of intent stated", signs],
    ["care", "Effect on care", nice(c.service_impact) + (c.days_out_of_service ? `, ${c.days_out_of_service} days` : "")],
    ["care", "Reported or alleged", nice(c.certainty)],
  ];
}

export function cardHTML(c, opts = {}) {
  const when = c.incident_date ? fmtDate(c.incident_date) : c.incident_month ? `${fmtDate(c.incident_month)} (month only)` : "date not given";
  const place = [c.settlement, c.admin1].filter(Boolean).join(", ") || "place not named";
  const rows = cardRows(c).map(([g, k, v]) => `<dt data-g="${g}">${esc(k)}</dt><dd data-g="${g}">${esc(v)}</dd>`).join("");
  const all = Object.entries(c).map(([k, v]) =>
    `<tr><th scope="row"><code>${esc(k)}</code></th><td>${esc(Array.isArray(v) ? v.join(", ") || "[]" : v === null ? "null" : v)}</td></tr>`).join("");
  return `<article class="card${opts.fresh ? " fresh" : ""}">
  <p class="card-when" data-g="when">${esc(when)} · ${esc(place)} · ${esc(c.country || "")}</p>
  <h3 data-g="what">${esc(c.facility_name || "Health care (facility not named)")}</h3>
  <p class="card-sum" data-g="sum">${esc(c.summary)}</p>
  <dl>${rows}</dl>
  ${opts.foot ? `<p class="note">${opts.foot}</p>` : ""}
  <details class="allf"><summary>All ${Object.keys(c).length} fields, as the model returned them</summary><table>${all}</table></details>
</article>`;
}

export function totalHTML(t) {
  return `<li><strong>${esc(Number(t.count).toLocaleString("en-US"))}</strong> ${esc(nice(t.measure))} · ${esc(nice(t.organisation))}, ${esc(t.country)}` +
    `${t.period_start ? ` · since ${esc(fmtDate(t.period_start))}` : ""}${t.as_of ? ` · as of ${esc(fmtDate(t.as_of))}` : ""}</li>`;
}
