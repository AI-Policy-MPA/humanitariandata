// worker.js
//
// The relay for the Pilot OCHA toolkit's card maker: a Cloudflare Worker that lets a
// visitor without an Anthropic API key read a report on the project's key. The page sends
// its request here instead of to Anthropic. The Worker checks that it is one of the two
// requests the card maker makes, adds the key (stored in Cloudflare as the secret
// ANTHROPIC_API_KEY, never in this file or in the page) and passes the request to the
// Anthropic Messages API, streaming the answer back. It keeps nothing.
//
// The two requests it passes on:
//   fetch call:   the basic web fetch tool, one message naming the link, low effort
//   reading call: the pilot's prompt and output schema (checked against their SHA-256
//                 hashes), no tools, one message holding the report as text, a PDF or
//                 images
// Anything else is refused. Spending is capped by the spend limit of the key's workspace
// in the Anthropic Console.

const API = "https://api.anthropic.com/v1/messages";
const API_VERSION = "2026-10-21";
const ALLOWED_ORIGINS = ["https://ai-policy-mpa.github.io"];
const MODEL = "claude-opus-5-5";
const MAX_BODY = 32 * 1024 * 1024; // the API's own limit on one request
const MAX_TOKENS = 16000;          // as in docs/js/cardmaker.js
// docs/data/prompt.txt without its final newline, and docs/data/schema.json as JSON.stringify writes it
const PROMPT_SHA256 = "023298c99ff1352246455ef74d0968cc0188e7037bc3b0e52a63b4017cccefde";
const SCHEMA_SHA256 = "dcd0e961bb062ce75f9222b47987f53ed04100cb21b0365a1fb11d3751e497d4";
const FETCH_TOOL = JSON.stringify({ type: "web_fetch_20250910", name: "web_fetch", max_uses: 1, max_content_tokens: 60000 });
const FETCH_ASK = /^Fetch this web page once with the web fetch tool: https?:\/\/\S{1,2000}\nDo not follow links from it\. When it has been fetched, reply with the single word: done\.$/;
const SCHEMA_ASK = "Answer with one JSON object and nothing else. It must follow this JSON schema exactly:\n";
const IMAGE_TYPES = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const MAX_BLOCKS = 8; // up to five images, the report's text and the schema, as in docs/js/cardmaker.js

export default {
  async fetch(request, env) {
    const origin = request.headers.get("Origin") || "";
    const allowed = ALLOWED_ORIGINS.includes(origin);
    const cors = allowed
      ? { "Access-Control-Allow-Origin": origin, "Vary": "Origin", "Access-Control-Expose-Headers": "request-id, retry-after, x-should-retry" }
      : {};
    const fail = (status, type, message) =>
      new Response(JSON.stringify({ type: "error", error: { type, message } }),
        { status, headers: { ...cors, "content-type": "application/json", "x-should-retry": "false" } });

    if (request.method === "OPTIONS") {
      if (!allowed) return new Response(null, { status: 403 });
      return new Response(null, { status: 204, headers: { ...cors,
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Access-Control-Allow-Headers": request.headers.get("Access-Control-Request-Headers") || "content-type",
        "Access-Control-Max-Age": "86400" } });
    }
    if (!allowed) return fail(403, "permission_error", "The relay only answers the Pilot OCHA toolkit page.");
    if (request.method !== "POST" || new URL(request.url).pathname !== "/v1/messages") {
      return fail(404, "not_found_error", "The relay only passes on message requests.");
    }
    if (!env.ANTHROPIC_API_KEY) return fail(500, "api_error", "The relay has no API key set.");

    const raw = await request.text();
    if (raw.length > MAX_BODY) return fail(413, "request_too_large", "The request is larger than 32 MB.");
    let body;
    try { body = JSON.parse(raw); } catch (e) { return fail(400, "invalid_request_error", "The request is not valid JSON."); }
    const why = await check(body);
    if (why) return fail(400, "invalid_request_error", `The relay only passes on the card maker's own requests (${why}).`);

    const upstream = await fetch(API, {
      method: "POST",
      body: raw,
      headers: { "content-type": "application/json", "anthropic-version": API_VERSION, "x-api-key": env.ANTHROPIC_API_KEY },
    });
    const response = new Response(upstream.body, upstream);
    response.headers.delete("set-cookie");
    for (const [k, v] of Object.entries(cors)) response.headers.set(k, v);
    return response;
  },
};

// Returns null for a request the card maker makes, or a short reason for refusing it.
export async function check(b) {
  if (!b || typeof b !== "object" || Array.isArray(b)) return "not an object";
  if (b.model !== MODEL) return "model";
  const msgs = b.messages, first = Array.isArray(msgs) ? msgs[0] : null;
  if (!first || first.role !== "user") return "messages";
  const keys = Object.keys(b).filter((k) => !(k === "stream" && b.stream === false)).sort().join(",");

  if (b.tools !== undefined) { // the fetch call
    if (keys !== "max_tokens,messages,model,output_config,tools") return "fields";
    if (!Array.isArray(b.tools) || b.tools.length !== 1 || JSON.stringify(b.tools[0]) !== FETCH_TOOL) return "tools";
    if (!(b.max_tokens <= 2000) || JSON.stringify(b.output_config) !== '{"effort":"low"}') return "settings";
    if (typeof first.content !== "string" || !FETCH_ASK.test(first.content)) return "message";
    if (msgs.length > 3 || msgs.slice(1).some((m) => !m || m.role !== "assistant")) return "messages";
    return null;
  }

  // the reading call
  if (keys !== "max_tokens,messages,model,output_config,stream,system") return "fields";
  if (b.stream !== true || !(b.max_tokens <= MAX_TOKENS) || msgs.length !== 1) return "settings";
  const sys = b.system;
  if (!Array.isArray(sys) || sys.length !== 1 || !sys[0] || sys[0].type !== "text" || typeof sys[0].text !== "string") return "prompt";
  if ((await sha256(sys[0].text)) !== PROMPT_SHA256) return "prompt";
  const oc = b.output_config;
  if (!oc || typeof oc !== "object" || oc.effort !== "medium") return "settings";
  const content = first.content;
  if (!Array.isArray(content) || content.length < 1 || content.length > MAX_BLOCKS || !content.every(reportBlock)) return "message";
  if (oc.format !== undefined) { // the schema enforced by the API
    if (Object.keys(oc).sort().join(",") !== "effort,format" || !oc.format || oc.format.type !== "json_schema") return "schema";
    if ((await sha256(JSON.stringify(oc.format.schema))) !== SCHEMA_SHA256) return "schema";
  } else { // the schema written into the request, when the API will not compile it
    if (Object.keys(oc).join(",") !== "effort") return "settings";
    const last = content[content.length - 1];
    if (last.type !== "text" || !last.text.startsWith(SCHEMA_ASK)) return "schema";
    if ((await sha256(last.text.slice(SCHEMA_ASK.length))) !== SCHEMA_SHA256) return "schema";
  }
  return null;
}

// A report reaches the model as text, as a PDF or as images, with a line of text about them.
function reportBlock(c) {
  if (!c || typeof c !== "object") return false;
  const keys = Object.keys(c).sort().join(",");
  if (c.type === "text") return keys === "text,type" && typeof c.text === "string";
  const s = c.source;
  const base64 = (types) => s && typeof s === "object" && s.type === "base64" && types.includes(s.media_type) &&
    typeof s.data === "string" && Object.keys(s).length === 3;
  if (c.type === "document") return (keys === "source,type" || keys === "source,title,type") && base64(["application/pdf"]);
  if (c.type === "image") return keys === "source,type" && base64(IMAGE_TYPES);
  return false;
}

async function sha256(text) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((x) => x.toString(16).padStart(2, "0")).join("");
}
