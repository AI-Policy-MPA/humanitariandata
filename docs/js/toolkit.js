// toolkit.js
//
// The toolkit page (toolkit.html): switching views, the card maker (live with the
// visitor's own key or through the project's relay, or a replay of a saved pilot answer)
// and the annotated card. The model call itself, and the reading of files, are in
// cardmaker.js; the Anthropic SDK is loaded only when a live run starts.

import { startLiveMap, sizeLiveMap } from "./livemap.js";
import { codeReport, CardStream, cardHTML, totalHTML, costOf, fmtDate, unreadableLink, docxText, emlText, cleanHtml,
  wordCount, IMAGE_TYPES, MAX_IMAGES, MAX_EDGE, IMAGE_KEEP_BYTES, MAX_BINARY } from "./cardmaker.js";

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
const wait = (ms) => new Promise((r) => setTimeout(r, reduced ? 0 : ms));
const mb = (n) => (n < 1024 * 1024 ? `${Math.max(1, Math.round(n / 1024))} KB` : `${(n / 1024 / 1024).toFixed(1)} MB`);

// ---- Sticky offsets ------------------------------------------------------------------
function setTopbar() {
  const t = document.querySelector(".topbar");
  if (t) document.documentElement.style.setProperty("--tb", t.offsetHeight + "px");
}
setTopbar();
addEventListener("resize", setTopbar);

// ---- Views: one at a time, chosen by the address (#make, #card, ...) ------------------------
// The method, the pilot results and the social media pilot are on the analysis page; old
// links to them on this page are sent there.
const MOVED = { codebook: "reproduce", results: "model", record: "record", reading: "model", checks: "screening",
  response: "recommendation", inputs: "limits", rerun: "country", limits: "limits", social: "", summary: "" };
const views = [...document.querySelectorAll(".view")];
const vlinks = [...document.querySelectorAll("a.vlink")];
function viewFor(id) {
  const el = id && document.getElementById(id);
  if (!el) return "live";
  const v = el.classList.contains("view") ? el : el.closest(".view");
  if (!v) return (views.find((x) => x.classList.contains("on")) || { id: "live" }).id; // the disclaimer: keep the view
  return v.hidden ? "live" : v.id;
}
function show(hash, scroll) {
  const id = decodeURIComponent((hash || "").replace(/^#/, ""));
  if (id in MOVED && !document.getElementById(id)) {
    location.replace("index.html" + (MOVED[id] ? "#" + MOVED[id] : ""));
    return;
  }
  const v = viewFor(id);
  views.forEach((x) => x.classList.toggle("on", x.id === v));
  vlinks.forEach((a) => a.setAttribute("aria-current", a.dataset.view === v ? "true" : "false"));
  if (scroll) {
    const el = document.getElementById(id);
    if (el && !el.classList.contains("view")) el.scrollIntoView({ block: "start" });
    else window.scrollTo(0, 0);
  }
  if (v === "card") requestAnimationFrame(drawPins);
  if (v === "live") startLiveMap().then(sizeLiveMap);
}
addEventListener("hashchange", () => show(location.hash, true));
show(location.hash, Boolean(location.hash));

// ---- Shared data: the pilot's prompt, schema and saved answers ------------------------------
let promptP, schemaP, replaysP;
const prompt = () => (promptP ||= fetch("data/prompt.txt").then((r) => r.text()).then((t) => t.replace(/\n$/, "")));
const schema = () => (schemaP ||= fetch("data/schema.json").then((r) => r.json()));
const replays = () => (replaysP ||= fetch("data/replays.json").then((r) => r.json()));

// ---- Card maker: input ------------------------------------------------------------------
// Three tabs: File (one document, or up to five images), Link, and Text (pasted text,
// pasted screenshots, or both).
const tabs = [...document.querySelectorAll('.seg [role="tab"]')];
let mode = "file";
let picked = null;  // from the File tab: {kind: "pdf", name, data, size} | {kind: "text", name, title, type, source, text} | {kind: "images", images}
let shots = [];     // screenshots pasted into the Text tab
function selectTab(t) {
  tabs.forEach((x) => {
    const on = x === t;
    x.setAttribute("aria-selected", on);
    x.tabIndex = on ? 0 : -1;
    $(x.getAttribute("aria-controls")).hidden = !on;
  });
  mode = t.id.replace("t-", "");
}
tabs.forEach((t, i) => {
  t.addEventListener("click", () => selectTab(t));
  t.addEventListener("keydown", (e) => {
    const k = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (!k) return;
    const n = tabs[(i + k + tabs.length) % tabs.length];
    selectTab(n);
    n.focus();
  });
});

const toBase64 = (blob) => new Promise((ok, no) => {
  const rd = new FileReader();
  rd.onload = () => ok(String(rd.result).split(",")[1]);
  rd.onerror = () => no(rd.error);
  rd.readAsDataURL(blob);
});
const isImage = (f) => IMAGE_TYPES.includes(f.type) || /\.(png|jpe?g|webp|gif)$/i.test(f.name || "");
const ext = (f) => ((f.name || "").match(/\.([a-z0-9]+)$/i) || [])[1]?.toLowerCase() || "";

// An image as the API takes it. One that is larger than the model uses, or than the API
// takes, is scaled down in the browser and sent as a JPEG.
async function prepImage(f, label) {
  let bmp;
  try { bmp = await createImageBitmap(f); } catch (e) {
    throw new Error(`${label} could not be opened as an image${/heic|heif/i.test(f.type + f.name) ? " (save iPhone photos as JPEG first)" : ""}.`);
  }
  const long = Math.max(bmp.width, bmp.height);
  const type = IMAGE_TYPES.includes(f.type) ? f.type : "";
  if (type && long <= MAX_EDGE && f.size <= IMAGE_KEEP_BYTES) {
    bmp.close();
    return { name: label, media_type: type, data: await toBase64(f), size: f.size };
  }
  const k = Math.min(1, MAX_EDGE / long);
  const c = document.createElement("canvas");
  c.width = Math.round(bmp.width * k);
  c.height = Math.round(bmp.height * k);
  const g = c.getContext("2d");
  g.fillStyle = "#fff";
  g.fillRect(0, 0, c.width, c.height);
  g.drawImage(bmp, 0, 0, c.width, c.height);
  bmp.close();
  const blob = await new Promise((ok) => c.toBlob(ok, "image/jpeg", 0.9));
  if (!blob) throw new Error(`${label} could not be converted.`);
  return { name: label, media_type: "image/jpeg", data: await toBase64(blob), size: blob.size };
}

// A document read in the browser: a PDF is sent as it is; Word files, web pages, emails
// and text files are turned into text here.
async function readDocument(f) {
  const e = ext(f), name = f.name || "file";
  if (f.type === "application/pdf" || e === "pdf") {
    if (f.size > MAX_BINARY) throw new Error(`The PDF is ${mb(f.size)}; one request can carry a PDF of up to 22 MB. Split it, or paste the pages that matter.`);
    return { kind: "pdf", name, data: await toBase64(f), size: f.size };
  }
  if (e === "doc") throw new Error("Old Word files (.doc) cannot be read here. Save it as PDF or .docx.");
  if (f.size > 20 * 1024 * 1024) throw new Error("The file is larger than 20 MB.");
  if (e === "docx") {
    let text;
    try { text = await docxText(await f.arrayBuffer()); } catch (err) { throw new Error(`${name} could not be read as a Word file. Save it as PDF instead.`); }
    return { kind: "text", name, title: name.replace(/\.docx$/i, ""), type: "Word document", text };
  }
  if (e === "eml" || f.type === "message/rfc822") {
    const m = emlText(await f.text());
    const body = m.text || (m.html ? cleanHtml(m.html).text : "");
    return { kind: "text", name, title: m.subject || name, type: "email", source: m.from,
      text: (m.date ? `Sent: ${m.date}\n\n` : "") + body };
  }
  if (["html", "htm"].includes(e) || f.type === "text/html") {
    const r = cleanHtml(await f.text());
    return { kind: "text", name, title: r.title || name, type: "web page (saved)", text: r.text };
  }
  if (["txt", "md", "text", "csv"].includes(e) || f.type.startsWith("text/")) {
    return { kind: "text", name, title: name.replace(/\.[a-z0-9]+$/i, ""), type: "text file", text: await f.text() };
  }
  throw new Error("This kind of file cannot be read here. Use a PDF, Word (.docx), a saved web page, an email (.eml), a text file or images.");
}

// Images add up, to five; a document replaces whatever was chosen.
async function addImages(list, current) {
  if (current.length + list.length > MAX_IMAGES) throw new Error(`At most ${MAX_IMAGES} images per report.`);
  const out = [...current];
  for (const f of list) out.push(await prepImage(f, f.name || `screenshot ${out.length + 1}`));
  const total = out.reduce((n, im) => n + im.size, 0);
  if (total > MAX_BINARY) throw new Error("The images come to more than 22 MB together.");
  return out;
}
function showPicked() {
  const el = $("file-picked");
  el.hidden = !picked;
  if (!picked) return;
  $("file-name").textContent = picked.kind === "images"
    ? `${picked.images.length} image${picked.images.length > 1 ? "s" : ""}: ${picked.images.map((i) => i.name).join(", ")}`
    : picked.kind === "pdf" ? `${picked.name} · ${mb(picked.size)}`
    : `${picked.name} · ${wordCount(picked.text).toLocaleString("en-US")} words`;
}
function showShots() {
  $("shot-picked").hidden = !shots.length;
  $("shot-name").textContent = shots.length ? `${shots.length} screenshot${shots.length > 1 ? "s" : ""} attached` : "";
}
async function takeFiles(fileList) {
  const list = [...(fileList || [])];
  if (!list.length) return;
  clearError();
  const imgs = list.filter(isImage), docs = list.filter((f) => !isImage(f));
  try {
    if (docs.length > 1 || (docs.length && imgs.length)) throw new Error(`Add one document, or up to ${MAX_IMAGES} images.`);
    if (docs.length) picked = await readDocument(docs[0]);
    else picked = { kind: "images", images: await addImages(imgs, picked && picked.kind === "images" ? picked.images : []) };
    if (picked.kind === "text" && wordCount(picked.text) < 10) { picked = null; throw new Error("No text could be found in that file. Try it as a PDF."); }
  } catch (err) {
    if (docs.length) picked = null; // a document that cannot be read replaces the earlier choice
    showError(err.message);
  }
  showPicked();
}
const drop = $("drop");
$("f-file").addEventListener("change", (e) => { takeFiles(e.target.files); e.target.value = ""; });
["dragenter", "dragover"].forEach((ev) => drop.addEventListener(ev, (e) => { e.preventDefault(); drop.classList.add("over"); }));
["dragleave", "drop"].forEach((ev) => drop.addEventListener(ev, () => drop.classList.remove("over")));
drop.addEventListener("drop", (e) => { e.preventDefault(); takeFiles(e.dataTransfer.files); });
$("file-clear").addEventListener("click", () => { picked = null; showPicked(); });
$("shot-clear").addEventListener("click", () => { shots = []; showShots(); });

// Pasting: a screenshot is attached to the Text tab; a copied web page is cut down to
// its article, without menus, captions and footers, and its heading becomes the title.
document.addEventListener("paste", async (e) => {
  const cd = e.clipboardData;
  if (!cd) return;
  const inForm = e.target === document.body || (e.target.closest && e.target.closest("#maker-form"));
  const imgs = [...cd.files].filter(isImage);
  if (imgs.length && inForm && e.target.id !== "f-url") {
    e.preventDefault();
    if (mode !== "text") selectTab($("t-text"));
    clearError();
    try { shots = await addImages(imgs, shots); } catch (err) { showError(err.message); }
    showShots();
    return;
  }
  if (e.target.id !== "f-text" || !cd.types.includes("text/html")) return;
  const plain = cd.getData("text/plain");
  const r = cleanHtml(cd.getData("text/html"));
  if (!r.text || (wordCount(r.text) < 20 && wordCount(plain) >= 20)) return; // keep the browser's own paste
  e.preventDefault();
  const ta = $("f-text");
  ta.setRangeText(r.text, ta.selectionStart, ta.selectionEnd, "end");
  ta.dispatchEvent(new Event("input"));
  if (!$("f-title").value.trim() && r.title) $("f-title").value = r.title;
});

// When a link cannot be read, the Text tab takes over: the link is kept as the source and
// the visitor is told what to paste.
function handoff(msg, url) {
  selectTab($("t-text"));
  if (url && !$("f-source").value.trim()) $("f-source").value = url;
  $("handoff").textContent = msg;
  $("handoff").hidden = false;
  $("f-text").focus();
}
const HANDOFF = {
  url_not_allowed: "This site does not let AI tools fetch it. Open it, select all, copy, and paste here.",
  little_text: "This page builds its text with scripts, so the fetch got almost nothing. Open it, select all, copy, and paste here, or add it as a PDF or screenshot.",
  social: "Social media posts and videos cannot be read from a link. Paste the text of the post here, or a screenshot.",
};

function readSource() {
  const date = $("f-date").value || "";
  if (mode === "file") {
    if (!picked) throw new Error("Choose a file first.");
    if (picked.kind === "pdf") return { kind: "pdf", name: picked.name, data: picked.data, date };
    if (picked.kind === "images") return { kind: "images", images: picked.images, type: "screenshots or photos", text: "", date };
    return { kind: "text", title: picked.title, type: picked.type, source: picked.source || "", text: picked.text, date };
  }
  if (mode === "url") {
    const url = $("f-url").value.trim();
    if (!/^https?:\/\/\S+\.\S+/.test(url)) throw new Error("Enter the full address of the page, starting with https://");
    if (unreadableLink(url)) { handoff(HANDOFF.social, url); return null; } // no call is made
    return { kind: "url", url, date };
  }
  const text = $("f-text").value.trim();
  const base = { title: $("f-title").value.trim(), source: $("f-source").value.trim(), date };
  if (shots.length) return { kind: "images", images: shots, type: "screenshots", text, ...base };
  if (wordCount(text) < 10) throw new Error("Paste the text of the report, or a screenshot, first.");
  return { kind: "text", text, ...base };
}

// ---- Card maker: output ------------------------------------------------------------------
const STAGES = ["send", "fetch", "read", "write", "done"];
let clockStart = 0, clockRaf = 0, lastResult = null, lastMeta = null, nCards = 0, lastUrl = "";
function tick() {
  const s = (performance.now() - clockStart) / 1000;
  $("clock").textContent = `${String(Math.floor(s / 60)).padStart(2, "0")}:${(s % 60).toFixed(1).padStart(4, "0")}`;
  clockRaf = requestAnimationFrame(tick);
}
function stage(name) {
  const k = STAGES.indexOf(name);
  document.querySelectorAll("#stages li").forEach((li, i) => {
    li.classList.toggle("done", i < k && !li.classList.contains("skip"));
    li.classList.toggle("now", i === k);
  });
  if (name === "done") {
    cancelAnimationFrame(clockRaf);
    document.querySelector('#stages li[data-s="done"]').classList.replace("now", "done");
  }
}
function resetOut(tag, withFetch) {
  cancelAnimationFrame(clockRaf);
  $("live-cards").innerHTML = "";
  $("totals-list").innerHTML = "";
  $("live-totals").hidden = true;
  $("verdict").hidden = true;
  $("out-foot").hidden = true;
  $("empty").hidden = true;
  clearError();
  $("replay-tag").hidden = !tag;
  $("replay-tag").innerHTML = tag || "";
  $("fetch-tag").hidden = true;
  $("fetch-tag").textContent = "";
  document.querySelectorAll("#stages li").forEach((li) => li.classList.remove("done", "now", "skip"));
  if (!withFetch) document.querySelector('#stages li[data-s="fetch"]').classList.add("skip");
  lastResult = null;
  nCards = 0;
  clockStart = performance.now();
  tick();
}
function onEvent(e) {
  if (e.type === "stage") {
    stage({ thinking: "read", fetching: "fetch", filtering: "fetch", fetched: "read", writing: "write" }[e.data] || "read");
  } else if (e.type === "attack_hc") {
    $("verdict").hidden = false;
    const b = $("v-code");
    b.textContent = e.data;
    b.className = e.data;
  } else if (e.type === "reason") {
    $("v-reason").textContent = e.data;
  } else if (e.type === "incident") {
    nCards++;
    $("live-cards").insertAdjacentHTML("beforeend", cardHTML(e.data, { fresh: true }));
  } else if (e.type === "total") {
    $("live-totals").hidden = false;
    $("totals-list").insertAdjacentHTML("beforeend", totalHTML(e.data));
  } else if (e.type === "fetched") {
    const d = e.data, tag = $("fetch-tag");
    const thin = !d.pdf && d.words !== null && d.words < 150;
    tag.innerHTML = `Fetched: ${esc(d.title || d.url)} · ${d.pdf ? "PDF" : `${Number(d.words).toLocaleString("en-US")} words`}` +
      (thin ? ". Only a few words came back: the page may be behind a paywall or a cookie notice. If the cards look thin, paste its text instead." : "");
    tag.classList.toggle("thin", thin);
    tag.hidden = false;
  } else if (e.type === "fetch_error") {
    const why = FETCH_ERRORS[e.data] || String(e.data).replace(/_/g, " ");
    showError(`The page could not be fetched: ${why}.`);
    handoff(HANDOFF[e.data] || "Open the page, select all, copy, and paste here, or add it as a PDF or screenshot.", lastUrl);
  }
}
// The web fetch tool's error codes, in plain words
const FETCH_ERRORS = {
  url_not_allowed: "the site does not allow automated fetching, or the address is blocked",
  url_not_accessible: "the site returned an error",
  unsupported_content_type: "it is not a web page or a PDF",
  content_too_large: "the PDF is too large",
  too_many_requests: "too many fetches at once; try again in a minute",
  url_too_long: "the address is too long",
  invalid_tool_input: "the address is not valid",
  no_fetch: "the model did not fetch it",
  little_text: "the page has almost no text until its scripts run, as with a map, dashboard or app",
  unavailable: "the fetch service had an error",
};
function finish(result, usage, costText) {
  stage("done");
  lastResult = result;
  if (result) {
    // Redraw from the final answer if the streamed cards and the answer differ
    if (nCards !== result.incidents.length) {
      $("live-cards").innerHTML = result.incidents.map((c) => cardHTML(c)).join("");
      $("totals-list").innerHTML = result.totals.map(totalHTML).join("");
      $("live-totals").hidden = result.totals.length === 0;
    }
    if (result.attack_hc === "no" && result.incidents.length === 0) {
      $("live-cards").innerHTML = '<p class="note">No card: the model found no specific attack on health care in this report.</p>';
    }
  }
  const tok = (usage.input_tokens || 0) + (usage.cache_creation_input_tokens || 0) + (usage.cache_read_input_tokens || 0);
  $("usage").textContent = `${tok.toLocaleString("en-US")} tokens in · ${(usage.output_tokens || 0).toLocaleString("en-US")} out · ${costText}`;
  $("out-foot").hidden = !result;
}
function showError(msg) { const el = $("err"); el.textContent = msg; el.hidden = false; }
function clearError() { $("err").hidden = true; $("err").textContent = ""; }

// ---- Downloads --------------------------------------------------------------------------
function save(name, type, text) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([text], { type }));
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}
$("dl-json").addEventListener("click", () => {
  if (lastResult) save("incident-cards.json", "application/json", JSON.stringify({ ...lastMeta, result: lastResult }, null, 2));
});
$("dl-csv").addEventListener("click", async () => {
  if (!lastResult) return;
  const props = Object.keys((await schema()).properties.incidents.items.properties);
  const cell = (v) => {
    const s = Array.isArray(v) ? v.join("; ") : v === null || v === undefined ? "" : String(v);
    return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  const rows = [["attack_hc", "reason", ...props].join(",")].concat(
    lastResult.incidents.map((c) => [lastResult.attack_hc, lastResult.reason, ...props.map((p) => c[p])].map(cell).join(",")));
  save("incident-cards.csv", "text/csv", rows.join("\n"));
});

// ---- Live run -----------------------------------------------------------------------------
let controller = null;
// The project's relay (relay/worker.js), used when the key box is left empty. Set on the
// form as data-relay; when it is empty, a key of the visitor's own is needed.
const RELAY = ($("maker-form").dataset.relay || "").replace(/\/+$/, "");
// Without a relay a key of one's own is needed, so the key box starts open.
if (!RELAY) $("keybox").open = true;
function busy(on) {
  $("run").disabled = on;
  $("stop").hidden = !on;
  document.querySelectorAll("#replay-list button").forEach((b) => (b.disabled = on));
}
$("stop").addEventListener("click", () => controller && controller.abort());
$("maker-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  clearError();
  $("handoff").hidden = true;
  let source;
  try { source = readSource(); } catch (err) { return showError(err.message); }
  if (!source) return;
  const key = $("f-key").value.trim();
  if (!key && !RELAY) return showError("Enter your Anthropic API key, or replay a pilot report below.");
  lastUrl = source.kind === "url" ? source.url : "";
  resetOut("", source.kind === "url");
  stage("send");
  busy(true);
  controller = new AbortController();
  let Anthropic;
  try {
    ({ Anthropic } = await import("./vendor/anthropic-sdk-1.19.0.min.js"));
    // With no key, the request goes to the relay, which adds the project's key; the SDK
    // still needs a value here, and the relay ignores it.
    const client = key
      ? new Anthropic({ apiKey: key, dangerouslyAllowBrowser: true, maxRetries: 1 })
      : new Anthropic({ apiKey: "relay", baseURL: RELAY, dangerouslyAllowBrowser: true, maxRetries: 1 });
    const out = await codeReport({ client, system: await prompt(), schema: await schema(), source, onEvent, signal: controller.signal });
    const input = source.kind === "pdf" ? { kind: "pdf", file: source.name }
      : source.kind === "url" ? { kind: "url", url: source.url }
      : source.kind === "images" ? { kind: "images", files: source.images.map((i) => i.name), with_text: Boolean(source.text), title: source.title || "", source: source.source || "" }
      : { kind: "text", type: source.type || "pasted text", title: source.title, source: source.source };
    lastMeta = { input,
                 report_date: source.date || null, key: key ? "visitor's own" : "project's, through the relay", model: out.model, read_at: new Date().toISOString(), usage: out.usage, cost_usd: Number(out.cost.toFixed(4)) };
    lastMeta.schema_enforced = out.schema_enforced !== false;
    finish(out.result, out.usage, `$${out.cost.toFixed(3)} at standard prices` +
      (out.schema_enforced === false ? " · the API would not compile the output schema, so it was written into the request instead" : ""));
    if (out.fetch_error) { /* the reason is already shown */ }
    else if (out.stop_reason === "refusal") showError("The model declined to read this report, so there are no cards.");
    else if (out.stop_reason === "max_tokens") showError("The answer ran past the length limit and was cut off; the cards shown are the ones completed. Try a shorter report.");
    else if (!out.result) showError("The answer could not be read as cards.");
  } catch (err) {
    cancelAnimationFrame(clockRaf);
    showError(explain(err, Anthropic, !key));
  } finally {
    busy(false);
    controller = null;
  }
});
function explain(err, A, viaRelay) {
  const apiMsg = err && err.error && err.error.error && err.error.error.message;
  if (viaRelay && A && err instanceof A.APIError && !(err instanceof A.APIUserAbortError) && !(err instanceof A.APIConnectionError)) {
    if (err instanceof A.AuthenticationError) return "The project's key was not accepted. Enter a key of your own to read the report.";
    if (err instanceof A.RateLimitError) return "The project's key is at its rate limit. Wait a minute and try again, or enter a key of your own.";
    return `The request was refused: ${apiMsg || err.message}. The project's key may have reached its monthly limit; with a key of your own the card maker still works.`;
  }
  if (err && (err.name === "AbortError" || (A && err instanceof A.APIUserAbortError))) return "Stopped.";
  if (A && err instanceof A.AuthenticationError) return "The API key was not accepted. Check it in the Anthropic Console.";
  if (A && err instanceof A.PermissionDeniedError) return `The key does not have access to this: ${apiMsg || err.message}`;
  if (A && err instanceof A.RateLimitError) return "The key's rate limit was reached. Wait a minute and try again.";
  if (A && err instanceof A.BadRequestError) return `The request was refused: ${apiMsg || err.message}`;
  if (A && err instanceof A.APIConnectionError) return viaRelay
    ? "Could not reach the project's relay from this browser. Check the connection, or enter a key of your own."
    : "Could not reach the Anthropic API from this browser. Check the connection, or an extension that blocks requests.";
  if (A && err instanceof A.APIError) return `The API returned an error${err.status ? ` (${err.status})` : ""}: ${apiMsg || err.message}`;
  return `Something went wrong: ${err && err.message ? err.message : err}`;
}

// ---- Replays ------------------------------------------------------------------------------
async function replay(r) {
  if (controller) return;
  busy(true);
  const tag = `Replay · <a href="${esc(r.url)}">${esc(r.title)}</a> · ${esc(r.source)}, ${esc(fmtDate(r.date))} · the answer given in the pilot run · no call is made`;
  resetOut(tag, false);
  stage("send");
  $("out").scrollIntoView({ block: "nearest", behavior: reduced ? "auto" : "smooth" });
  await wait(350);
  stage("read");
  await wait(900);
  stage("write");
  const cs = new CardStream(onEvent);
  const step = Math.max(24, Math.ceil(r.output.length / 140)); // about 140 frames, whatever the length
  for (let i = 0; i < r.output.length; i += step) {
    cs.push(r.output.slice(i, i + step));
    await wait(28);
  }
  const result = JSON.parse(r.output);
  lastMeta = { input: { kind: "replay", reliefweb_id: r.id, title: r.title, url: r.url }, report_date: r.date, model: r.model, pilot_run: r.run, usage: r.usage };
  finish(result, r.usage, `$${(costOf(r.usage) / 2).toFixed(3)} in the pilot, at batch prices`);
  busy(false);
}
replays().then((list) => {
  $("replay-list").innerHTML = list.map((r, i) =>
    `<button type="button" data-i="${i}"><span class="rs">${esc(r.country)} · ${esc(r.shows)}</span><span class="rt">${esc(r.title)}</span>` +
    `<span class="rm">${esc(r.source)} · ${esc(fmtDate(r.date))} · ${Number(r.words).toLocaleString("en-US")} words</span></button>`).join("");
  $("replay-list").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-i]");
    if (b) replay(list[Number(b.dataset.i)]);
  });
  drawAnatomy(list);
}).catch(() => { $("replay-list").innerHTML = '<p class="note">The saved pilot answers could not be loaded.</p>'; });

// ---- Reading a card: one real card with numbered pins ------------------------------------------
const anatKey = [...document.querySelectorAll("#anat-key li")];
function drawAnatomy(list) {
  const r = list.find((x) => x.id === "3910053") || list[0];
  const card = JSON.parse(r.output).incidents[0];
  if (!card) return;
  $("anat-card").innerHTML = cardHTML(card);
  $("anat-src").innerHTML = `The card above is the model's answer, in the pilot run, to one report: <a href="${esc(r.url)}">${esc(r.title)}</a> (${esc(r.source)}, ${esc(fmtDate(r.date))}). Every live card has the same parts.`;
  drawPins();
  const el = $("anat-card").querySelector(".card");
  el.addEventListener("mouseover", (e) => { const g = e.target.closest("[data-g]"); focusGroup(g ? g.dataset.g : null); });
  el.addEventListener("mouseleave", () => focusGroup(null));
}
function drawPins() {
  const stage_ = document.querySelector(".anat-stage"), card = $("anat-card").querySelector(".card");
  if (!card || !stage_.offsetParent) return;
  stage_.querySelectorAll(".pin").forEach((p) => p.remove());
  const top0 = stage_.getBoundingClientRect().top;
  anatKey.forEach((li) => {
    const target = card.querySelector(`[data-g="${li.dataset.g}"]`);
    if (!target) return;
    const pin = document.createElement("span");
    pin.className = "pin";
    pin.dataset.g = li.dataset.g;
    pin.textContent = li.querySelector("b").textContent;
    pin.setAttribute("aria-hidden", "true");
    pin.style.top = `${target.getBoundingClientRect().top - top0 + Math.min(8, target.offsetHeight / 2 - 11)}px`;
    stage_.appendChild(pin);
  });
}
function focusGroup(g) {
  const card = $("anat-card").querySelector(".card");
  if (!card) return;
  if (g) card.dataset.focus = g; else delete card.dataset.focus;
  anatKey.forEach((li) => li.classList.toggle("on", li.dataset.g === g));
  document.querySelectorAll(".anat-stage .pin").forEach((p) => p.classList.toggle("on", p.dataset.g === g));
}
anatKey.forEach((li) => {
  ["mouseenter", "focus"].forEach((ev) => li.addEventListener(ev, () => focusGroup(li.dataset.g)));
  ["mouseleave", "blur"].forEach((ev) => li.addEventListener(ev, () => focusGroup(null)));
});
let pinTimer = 0;
addEventListener("resize", () => { clearTimeout(pinTimer); pinTimer = setTimeout(drawPins, 120); });
