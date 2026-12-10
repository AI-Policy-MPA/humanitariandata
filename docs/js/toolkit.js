// toolkit.js
//
// The dashboard on toolkit.html: switching views, the card maker (live with the
// visitor's own key or through the project's relay, or a replay of a saved pilot answer), the annotated card, the
// codebook explorer and the cost calculator. The model call itself is in
// cardmaker.js; the Anthropic SDK is loaded only when a live run starts.

import { codeReport, CardStream, cardHTML, totalHTML, costOf, fmtDate, unreadableLink } from "./cardmaker.js";

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
const wait = (ms) => new Promise((r) => setTimeout(r, reduced ? 0 : ms));

// ---- Sticky offsets ------------------------------------------------------------------
function setTopbar() {
  const t = document.querySelector(".topbar");
  if (t) document.documentElement.style.setProperty("--tb", t.offsetHeight + "px");
}
setTopbar();
addEventListener("resize", setTopbar);

// ---- Views: one at a time, chosen by the address (#make, #card, #response, ...) -------------
const views = [...document.querySelectorAll(".view")];
const vlinks = [...document.querySelectorAll("a.vlink")];
function viewFor(id) {
  const el = id && document.getElementById(id);
  if (!el || id === "summary") return "make";
  return el.classList.contains("view") ? id : (el.closest(".view") || { id: "make" }).id;
}
function show(hash, scroll) {
  const id = decodeURIComponent((hash || "").replace(/^#/, ""));
  const v = viewFor(id);
  views.forEach((x) => x.classList.toggle("on", x.id === v));
  vlinks.forEach((a) => a.setAttribute("aria-current", a.dataset.view === v ? "true" : "false"));
  if (scroll) {
    const el = document.getElementById(id);
    if (el && !el.classList.contains("view") && id !== "summary") el.scrollIntoView({ block: "start" });
    else window.scrollTo(0, 0);
  }
  if (v === "card") requestAnimationFrame(drawPins);
}
addEventListener("hashchange", () => show(location.hash, true));
show(location.hash, Boolean(location.hash));

// ---- Shared data: the pilot's prompt, schema and saved answers ------------------------------
let promptP, schemaP, replaysP;
const prompt = () => (promptP ||= fetch("data/prompt.txt").then((r) => r.text()).then((t) => t.replace(/\n$/, "")));
const schema = () => (schemaP ||= fetch("data/schema.json").then((r) => r.json()));
const replays = () => (replaysP ||= fetch("data/replays.json").then((r) => r.json()));

// ---- Card maker: input ------------------------------------------------------------------
const tabs = [...document.querySelectorAll('.seg [role="tab"]')];
let mode = "pdf";
let pdf = null; // { name, data (base64), size }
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

const drop = $("drop");
function takeFile(f) {
  if (!f) return;
  const isPdf = f.type === "application/pdf" || /\.pdf$/i.test(f.name);
  if (!isPdf) return showError("That file is not a PDF.");
  if (f.size > 32 * 1024 * 1024) return showError("The PDF is larger than 32 MB, the most one request can carry.");
  const rd = new FileReader();
  rd.onload = () => {
    pdf = { name: f.name, data: String(rd.result).split(",")[1], size: f.size };
    $("pdf-name").textContent = `${f.name} · ${(f.size / 1024 / 1024).toFixed(1)} MB`;
    clearError();
  };
  rd.readAsDataURL(f);
}
$("f-pdf").addEventListener("change", (e) => takeFile(e.target.files[0]));
["dragenter", "dragover"].forEach((ev) => drop.addEventListener(ev, (e) => { e.preventDefault(); drop.classList.add("over"); }));
["dragleave", "drop"].forEach((ev) => drop.addEventListener(ev, () => drop.classList.remove("over")));
drop.addEventListener("drop", (e) => { e.preventDefault(); takeFile(e.dataTransfer.files[0]); });

function readSource() {
  const date = $("f-date").value || "";
  if (mode === "pdf") {
    if (!pdf) throw new Error("Choose a PDF first.");
    return { kind: "pdf", name: pdf.name, data: pdf.data, date };
  }
  if (mode === "url") {
    const url = $("f-url").value.trim();
    if (!/^https?:\/\/\S+\.\S+/.test(url)) throw new Error("Enter the full address of the page, starting with https://");
    const site = unreadableLink(url);
    if (site) throw new Error(`Posts and videos on ${site} cannot be read from a link: the site needs a login and blocks automated reading, and the model does not watch videos. Copy the text of the post into Paste text instead.`);
    return { kind: "url", url, date };
  }
  const text = $("f-text").value.trim();
  if (text.split(/\s+/).length < 10) throw new Error("Paste the text of the report first.");
  return { kind: "text", title: $("f-title").value.trim(), source: $("f-source").value.trim(), text, date };
}

// ---- Card maker: output ------------------------------------------------------------------
const STAGES = ["send", "fetch", "read", "write", "done"];
let clockStart = 0, clockRaf = 0, lastResult = null, lastMeta = null, nCards = 0;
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
  } else if (e.type === "fetch_error") {
    const why = FETCH_ERRORS[e.data] || String(e.data).replace(/_/g, " ");
    showError(`The page could not be read: ${why}. Download it as a PDF or paste its text instead.`);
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
if (RELAY) {
  $("key-opt").hidden = false;
  $("key-hint-own").hidden = true;
  $("key-hint-relay").hidden = false;
}
function busy(on) {
  $("run").disabled = on;
  $("stop").hidden = !on;
  document.querySelectorAll("#replay-list button").forEach((b) => (b.disabled = on));
}
$("stop").addEventListener("click", () => controller && controller.abort());
$("maker-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  clearError();
  let source;
  try { source = readSource(); } catch (err) { return showError(err.message); }
  const key = $("f-key").value.trim();
  if (!key && !RELAY) return showError("Enter your Anthropic API key, or replay a pilot report below.");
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
    lastMeta = { input: source.kind === "pdf" ? { kind: "pdf", file: source.name } : source.kind === "url" ? { kind: "url", url: source.url } : { kind: "text", title: source.title, source: source.source },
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

// ---- How it was made: the codebook's fields, by group, with a search -----------------------------
(function () {
  const body = document.querySelector("#cb-table tbody");
  if (!body) return;
  const rows = [...body.querySelectorAll("tr[data-group]")];
  let last = null;
  const heads = [];
  rows.forEach((r) => {
    if (r.dataset.group !== last) {
      last = r.dataset.group;
      const h = document.createElement("tr");
      h.className = "gh";
      h.dataset.head = last;
      h.innerHTML = `<td colspan="4">${esc(last)}</td>`;
      r.before(h);
      heads.push(h);
    }
  });
  const chips = [...document.querySelectorAll("#cb-groups button")];
  const onlyNew = $("cb-new");
  const q = $("cb-q");
  function apply() {
    const want = chips.filter((c) => c.getAttribute("aria-pressed") === "true").map((c) => c.dataset.group);
    const text = q.value.trim().toLowerCase();
    const fresh = onlyNew.getAttribute("aria-pressed") === "true";
    let n = 0;
    rows.forEach((r) => {
      const ok = (!want.length || want.includes(r.dataset.group)) && (!fresh || r.dataset.shcc === "no") && (!text || r.dataset.text.includes(text));
      r.hidden = !ok;
      if (ok) n++;
    });
    heads.forEach((h) => { h.hidden = !rows.some((r) => !r.hidden && r.dataset.group === h.dataset.head); });
    $("cb-count").textContent = `${n} of ${rows.length} rows`;
  }
  [...chips, onlyNew].forEach((b) => b.addEventListener("click", () => {
    b.setAttribute("aria-pressed", b.getAttribute("aria-pressed") === "true" ? "false" : "true");
    apply();
  }));
  q.addEventListener("input", apply);
  apply();
})();

// ---- Run it: what a batch run costs ---------------------------------------------------------
(function () {
  const C = JSON.parse($("calc-data").textContent);
  const input = $("n-reports"), out = $("cost-out");
  const update = () => { out.textContent = "about $" + (Math.max(0, Number(input.value) || 0) * C.per_report).toFixed(2); };
  input.addEventListener("input", update);
  update();
})();

// ---- Social media pilot: filters on the table of posts, if present ------------------------------
(function () {
  const bar = $("soc-filter");
  if (!bar) return;
  const rows = [...document.querySelectorAll("#soc-table tbody tr")];
  bar.addEventListener("click", (e) => {
    const b = e.target.closest("button[data-f]");
    if (!b) return;
    bar.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", x === b ? "true" : "false"));
    const f = b.dataset.f;
    let n = 0;
    rows.forEach((r) => { r.hidden = f !== "all" && r.dataset[f] !== "yes"; if (!r.hidden) n++; });
    const c = $("soc-count");
    if (c) c.textContent = `${n} of ${rows.length} posts`;
  });
})();
