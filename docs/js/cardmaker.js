// cardmaker.js
//
// Reads one incident report with the pilot's two frozen codebooks and returns its
// incident cards as the model writes them. Used by the live card maker on
// toolkit.html, with the visitor's own Anthropic API key or through the project's relay
// (relay/worker.js). Same model, effort, system prompt and output schema as the pilot
// runs (project/R/09_code_reports_llm.R); the differences are that the request is
// streamed rather than batched, that a report can also be a PDF, a file turned into
// text in the browser, or images, and that a link is first fetched in a call of its
// own with the web fetch tool, then read like pasted text.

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

// ---- What a report can be -------------------------------------------------------------
// One request may carry at most 32 MB, and base64 adds a third to a file's size, so the
// files of one report (a PDF, or images) may come to at most 22 MB together.
export const MAX_BINARY = 22 * 1024 * 1024;
// Images: the types the API reads; at most five per report. An image whose long edge is
// over 2,576 pixels (the most the model uses) or that is over 3.75 MB (5 MB once
// encoded) is scaled down in the browser before it is sent.
export const IMAGE_TYPES = ["image/png", "image/jpeg", "image/webp", "image/gif"];
export const MAX_IMAGES = 5;
export const MAX_EDGE = 2576;
export const IMAGE_KEEP_BYTES = 3.75 * 1024 * 1024;

// The user turn. ReliefWeb reports reached the model as a header (title, type,
// source, date) and the page text; other sources follow the same order. A PDF or
// images come first, followed by the header.
export function userContent(src) {
  const date = src.date ? `Date: ${src.date}` : "Date: not given; use the date printed in the report, if any";
  if (src.kind === "pdf") {
    return [
      { type: "document", source: { type: "base64", media_type: "application/pdf", data: src.data }, title: src.name },
      { type: "text", text: `The report is the attached PDF file.\nTitle: ${src.name}\nType: PDF document\n${date}` },
    ];
  }
  const head = `Title: ${src.title || "not given"}\nType: ${src.type || "pasted text"}\nSource: ${src.source || "not given"}\n${date}`;
  if (src.kind === "images") {
    const n = src.images.length;
    const where = n === 1 ? "the attached image" : `the ${n} attached images, in order`;
    return [
      ...src.images.map((im) => ({ type: "image", source: { type: "base64", media_type: im.media_type, data: im.data } })),
      { type: "text", text: `The report is in ${where}${src.text ? ", and in the text below" : ""}.\n${head}` + (src.text ? `\n\n${src.text}` : "") },
    ];
  }
  return [{ type: "text", text: `${head}\n\n${src.text}` }];
}

// ---- Files turned into text in the browser ---------------------------------------------------

const ENTITIES = { lt: "<", gt: ">", amp: "&", quot: '"', apos: "'" };
const unescapeXml = (s) => s.replace(/&(#x[0-9a-f]+|#\d+|lt|gt|amp|quot|apos);/gi, (m, e) =>
  e[0] === "#" ? String.fromCodePoint(e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : Number(e.slice(1))) : ENTITIES[e.toLowerCase()]);

// The text of a Word file's word/document.xml, one line per paragraph
export function wordXmlText(xml) {
  return xml.split(/<\/w:p>/).map((para) => {
    let line = "";
    for (const m of para.matchAll(/<w:t(?:\s[^>]*)?>([^<]*)<\/w:t>|<w:tab\/>|<w:(?:br|cr)(?:\s[^>]*)?\/>/g)) {
      line += m[1] !== undefined ? unescapeXml(m[1]) : m[0].startsWith("<w:tab") ? "\t" : "\n";
    }
    return line.trim();
  }).filter(Boolean).join("\n");
}

// A .docx file is a zip archive; its text is in word/document.xml. The archive's central
// directory gives the entry's place and size, and the browser's own DecompressionStream
// inflates it, so no library is needed.
export async function docxText(buffer) {
  const u8 = new Uint8Array(buffer);
  const dv = new DataView(u8.buffer, u8.byteOffset, u8.byteLength);
  const bad = () => new Error("not a Word (.docx) file");
  let end = -1;
  for (let i = u8.length - 22; i >= Math.max(0, u8.length - 65557); i--) {
    if (dv.getUint32(i, true) === 0x06054b50) { end = i; break; }
  }
  if (end < 0) throw bad();
  const dec = new TextDecoder();
  let p = dv.getUint32(end + 16, true), entry = null;
  for (let n = dv.getUint16(end + 10, true); n > 0 && p + 46 <= u8.length; n--) {
    if (dv.getUint32(p, true) !== 0x02014b50) break;
    const nameLen = dv.getUint16(p + 28, true);
    if (dec.decode(u8.subarray(p + 46, p + 46 + nameLen)) === "word/document.xml") {
      entry = { method: dv.getUint16(p + 10, true), size: dv.getUint32(p + 20, true), at: dv.getUint32(p + 42, true) };
      break;
    }
    p += 46 + nameLen + dv.getUint16(p + 30, true) + dv.getUint16(p + 32, true);
  }
  if (!entry || dv.getUint32(entry.at, true) !== 0x04034b50) throw bad();
  const start = entry.at + 30 + dv.getUint16(entry.at + 26, true) + dv.getUint16(entry.at + 28, true);
  const data = u8.subarray(start, start + entry.size);
  let xml;
  if (entry.method === 0) xml = data;
  else if (entry.method === 8) {
    xml = new Uint8Array(await new Response(new Blob([data]).stream().pipeThrough(new DecompressionStream("deflate-raw"))).arrayBuffer());
  } else throw bad();
  return wordXmlText(dec.decode(xml));
}

// A saved email (.eml): its subject, sender, date and text. The plain-text part is used
// if there is one; otherwise the HTML part is returned for the page to turn into text.
const b64bytes = (s) => Uint8Array.from(atob(s.replace(/[^A-Za-z0-9+/=]/g, "")), (c) => c.charCodeAt(0));
function qpBytes(s) {
  s = s.replace(/=\r?\n/g, "");
  const out = [], enc = new TextEncoder();
  for (let i = 0; i < s.length; i++) {
    const hex = s.slice(i + 1, i + 3);
    if (s[i] === "=" && /^[0-9A-Fa-f]{2}$/.test(hex)) { out.push(parseInt(hex, 16)); i += 2; }
    else out.push(...enc.encode(s[i]));
  }
  return new Uint8Array(out);
}
function decodeAs(bytes, charset) {
  try { return new TextDecoder(charset || "utf-8").decode(bytes); } catch (e) { return new TextDecoder().decode(bytes); }
}
const headerWords = (v) => (v || "").replace(/\?=\s+=\?/g, "?==?").replace(/=\?([^?]+)\?([BbQq])\?([^?]*)\?=/g,
  (m, cs, enc, t) => decodeAs(enc.toUpperCase() === "B" ? b64bytes(t) : qpBytes(t.replace(/_/g, " ")), cs));
const param = (v, name) => { const m = new RegExp(`${name}\\s*=\\s*(?:"([^"]*)"|([^;\\s]+))`, "i").exec(v || ""); return m ? (m[1] ?? m[2]) : null; };
function splitHead(raw) {
  const m = raw.match(/\r?\n\r?\n/);
  const head = m ? raw.slice(0, m.index) : raw, body = m ? raw.slice(m.index + m[0].length) : "";
  const headers = {};
  for (const line of head.replace(/\r?\n[ \t]+/g, " ").split(/\r?\n/)) {
    const i = line.indexOf(":");
    const k = line.slice(0, i).trim().toLowerCase();
    if (i > 0 && !(k in headers)) headers[k] = line.slice(i + 1).trim();
  }
  return { headers, body };
}
function mimeTree(raw, depth = 0) {
  const { headers, body } = splitHead(raw);
  const ct = headers["content-type"] || "text/plain";
  const type = ct.split(";")[0].trim().toLowerCase();
  const boundary = param(ct, "boundary");
  if (type.startsWith("multipart/") && boundary && depth < 6) {
    const b = boundary.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const parts = body.split(new RegExp(`^--${b}(?:--)?[ \\t]*\\r?$`, "m")).slice(1).filter((x) => x.trim());
    return { type, parts: parts.map((x) => mimeTree(x.replace(/^\r?\n/, ""), depth + 1)) };
  }
  const cte = (headers["content-transfer-encoding"] || "").toLowerCase();
  const text = cte === "base64" ? decodeAs(b64bytes(body), param(ct, "charset"))
    : cte === "quoted-printable" ? decodeAs(qpBytes(body), param(ct, "charset")) : body;
  return { type, attachment: /^attachment/i.test(headers["content-disposition"] || ""), text };
}
function findPart(node, type) {
  if (node.parts) {
    for (const p of node.parts) { const f = findPart(p, type); if (f) return f; }
    return null;
  }
  return node.type === type && !node.attachment ? node : null;
}
export function emlText(raw) {
  const { headers } = splitHead(raw);
  const tree = mimeTree(raw);
  const plain = findPart(tree, "text/plain"), html = findPart(tree, "text/html");
  return { subject: headerWords(headers.subject), from: headerWords(headers.from), date: headers.date || "",
    text: plain ? plain.text.replace(/\r\n/g, "\n").trim() : "", html: !plain && html ? html.text : "" };
}

// A web page, as pasted or saved, turned into the text of its article: the longest
// <article> or <main> element if there is one, without menus, scripts, captions, forms
// and footers. The title is the page's first heading. `doc` is a parsed HTML document.
const DROP = "script,style,noscript,template,nav,aside,footer,form,button,select,iframe,svg,canvas,figure,figcaption," +
  "picture,video,audio,dialog,[role=navigation],[role=banner],[role=contentinfo],[role=complementary],[aria-hidden=true],[hidden]";
const BLOCK = /^(P|DIV|SECTION|ARTICLE|MAIN|HEADER|H[1-6]|UL|OL|TR|TABLE|BLOCKQUOTE|PRE|DL|DT|DD|HR|ADDRESS)$/;
export function htmlToText(doc) {
  const body = doc.body || doc.documentElement;
  if (!body) return { title: "", text: "" };
  let root = body;
  for (const el of body.querySelectorAll("article, main, [role=main]")) {
    const n = (el.textContent || "").trim().length;
    if (n >= 300 && n > (root === body ? 0 : (root.textContent || "").trim().length)) root = el;
  }
  const h1 = root.querySelector("h1") || body.querySelector("h1");
  const title = ((h1 && h1.textContent) || doc.title || "").replace(/\s+/g, " ").trim().slice(0, 300);
  const copy = root.cloneNode(true);
  copy.querySelectorAll(DROP).forEach((el) => el.remove());
  const out = [];
  (function walk(node) {
    for (const n of node.childNodes) {
      if (n.nodeType === 3) out.push(n.nodeValue.replace(/\s+/g, " "));
      else if (n.nodeType === 1) {
        const tag = n.tagName.toUpperCase();
        if (tag === "BR") { out.push("\n"); continue; }
        const block = BLOCK.test(tag);
        if (block) out.push("\n");
        if (tag === "LI") out.push("\n- ");
        if (tag === "TD" || tag === "TH") out.push(" ");
        walk(n);
        if (block) out.push("\n");
      }
    }
  })(copy);
  const text = out.join("").replace(/[ \t]+\n/g, "\n").replace(/\n[ \t]+/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
  return { title, text };
}
export function cleanHtml(html, Parser = globalThis.DOMParser) {
  return htmlToText(new Parser().parseFromString(html, "text/html"));
}

export const wordCount = (t) => String(t || "").split(/\s+/).filter(Boolean).length;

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
    const words = wordCount(src.data);
    if (words < 40) return { error: "little_text", usage };
    return { source: { kind: "text", title: doc.title || "", type: "web page", source: r.url || url, text: src.data, date }, words, usage };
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
// {type: "stage" | "fetched" | "attack_hc" | "reason" | "incident" | "total" | "fetch_error", data}.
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
    onEvent({ type: "fetched", data: { url: source.url, title: f.source.title || f.source.name || "", words: f.words ?? null, pdf: f.source.kind === "pdf" } });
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
