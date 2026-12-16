// Live map: attacks on health care found in the newest news and ReliefWeb reports.
// The data are written each day by project/R/18_live_pull.R, 19_live_code.R and
// 20_live_build.R into data/live/incidents.json. Leaflet (BSD 2-Clause) draws the map
// on Esri's World Dark Gray Canvas tiles.
import { cardHTML, fmtDate } from "./cardmaker.js";

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const arr = (x) => (Array.isArray(x) ? x : x ? [x] : []);
const nice = (x) => (x === null || x === undefined || x === "" ? "not stated" : String(x).replace(/_/g, " "));
const SIGN = {
  direct_hit: "the facility itself was struck", repeat_strike: "struck before", double_tap: "a second strike on responders",
  marked_or_notified: "marked or notified", precision_weapon: "precision weapon named",
  military_use_claimed: "a party claims military use", warning_given: "a warning was given",
};
// Fields of the card itself (the rest are about the event and its outlets)
const CARD_FIELDS = ["incident_date", "incident_month", "date_basis", "country", "admin1", "settlement", "facility_name",
  "targets", "facility_type", "location", "facility_harm", "armed_entry", "military_occupation", "supplies_looted",
  "transport_harm", "transport_n", "emergency_services", "children_or_maternity", "utilities_hit", "hw_killed",
  "hw_injured", "hw_kidnapped", "hw_arrested", "patients_killed", "patients_injured", "others_killed", "others_injured",
  "any_death", "weapon", "perpetrator_type", "perpetrator_name", "intent_as_reported", "intent_signs", "service_impact",
  "days_out_of_service", "certainty", "summary"];

let data = null, map = null, layer = null, place = null;

function cardOnly(e) {
  const c = {};
  CARD_FIELDS.forEach((k) => { c[k] = e[k] ?? null; });
  c.targets = arr(c.targets); c.intent_signs = arr(c.intent_signs);
  return c;
}

function daysAgo(d) {
  if (!d) return Infinity;
  return (Date.now() - Date.parse(d + "T00:00:00Z")) / 86400000;
}

function filtered() {
  const span = Number($("lv-period").value);
  const cty = $("lv-country").value;
  const intent = $("lv-intent").checked;
  const several = $("lv-several").checked;
  return data.events.filter((e) =>
    (!span || daysAgo(e.first_reported) <= span) &&
    (!several || e.n_outlets > 1) &&
    (!cty || e.country === cty) &&
    (!intent || arr(e.intent_signs).length > 0 || e.intent_as_reported === "deliberate"));
}

function eventHTML(e) {
  const when = e.incident_date ? fmtDate(e.incident_date) : e.incident_month ? `${fmtDate(e.incident_month)} (month only)` : "date not given";
  const where = [e.settlement, e.admin1, e.country].filter(Boolean).join(", ");
  const signs = arr(e.intent_signs).map((s) => SIGN[s] || nice(s));
  const intent = e.intent_differs ? "reports differ" : nice(e.intent_as_reported);
  // One link per outlet; an outlet with several reports of the attack (a report in two languages) shows how many
  const byOutlet = new Map();
  (e.outlets || []).forEach((o) => { if (!byOutlet.has(o.outlet)) byOutlet.set(o.outlet, []); byOutlet.get(o.outlet).push(o); });
  const outlets = [...byOutlet].map(([name, os]) =>
    `<a href="${esc(os[0].url)}" rel="noopener" target="_blank" title="${esc(os[0].title)}">${esc(name)}</a>${os.length > 1 ? ` (${os.length} reports)` : ""}`).join(", ");
  return `<li class="ev" data-id="${esc(e.id)}">
  <p class="ev-when">${esc(when)} · ${esc(where)}${e.precision === "country" ? " <span class=\"ev-approx\">(placed at the country)</span>" : ""}</p>
  <h4>${esc(e.facility_name || "Health care (facility not named)")}</h4>
  <p class="ev-sum">${esc(e.summary)}</p>
  <p class="ev-intent"><b>Intent, as reported:</b> ${esc(intent)}${signs.length ? ` · <b>Signs stated:</b> ${esc(signs.join("; "))}` : ""}</p>
  <p class="ev-src">${e.n_outlets === 1 ? "<b>Single source</b>" : `<b>${e.n_outlets} outlets</b>`}${e.certainty === "alleged" ? " · reported as an allegation" : ""}: ${outlets}</p>
  <details class="ev-card"><summary>Full card</summary>${cardHTML(cardOnly(e))}</details>
</li>`;
}

function draw() {
  const evs = filtered();
  const shown = place ? evs.filter((e) => `${e.lat},${e.lon}` === place) : evs;
  // One circle per place, sized by the number of attacks there
  const byPlace = new Map();
  evs.filter((e) => e.lat !== null && e.lon !== null).forEach((e) => {
    const k = `${e.lat},${e.lon}`;
    if (!byPlace.has(k)) byPlace.set(k, { lat: e.lat, lon: e.lon, n: 0, label: e.area ? `${e.area}, ${e.country}` : e.country, approx: e.precision === "country" });
    byPlace.get(k).n += 1;
  });
  layer.clearLayers();
  byPlace.forEach((p, k) => {
    const m = L.circleMarker([p.lat, p.lon], {
      radius: 5 + 3.5 * Math.sqrt(p.n), color: "#ffffff", weight: k === place ? 2.5 : 1,
      fillColor: "#e3242b", fillOpacity: p.approx ? 0.45 : 0.85, dashArray: p.approx ? "3 3" : null,
    });
    m.bindTooltip(`${esc(p.label)}: ${p.n} ${p.n === 1 ? "attack" : "attacks"}${p.approx ? " (area not named)" : ""}`);
    m.on("click", () => { place = place === k ? null : k; draw(); });
    m.addTo(layer);
  });
  const list = shown.slice().sort((a, b) => String(b.incident_date || b.incident_month || "").localeCompare(String(a.incident_date || a.incident_month || "")));
  $("lv-list").innerHTML = list.length ? list.map(eventHTML).join("") : `<li class="ev-none">No attacks found for this choice.</li>`;
  $("lv-count").textContent = `${shown.length} ${shown.length === 1 ? "attack" : "attacks"}${place ? " in this place" : ""}`;
  $("lv-reset").hidden = !place;
}

function stats(m) {
  const upd = new Date(m.updated);
  const when = isNaN(upd) ? m.updated : `${upd.getUTCDate()} ${upd.toLocaleString("en-GB", { month: "short", timeZone: "UTC" })} ${upd.getUTCFullYear()}, ${String(upd.getUTCHours()).padStart(2, "0")}:${String(upd.getUTCMinutes()).padStart(2, "0")} UTC`;
  $("lv-updated").textContent = when;
  const fig = [
    [m.events, "attacks"], [data.events.filter((e) => e.n_outlets > 1).length, "reported by two or more outlets"],
    [m.outlets_reporting, "outlets reporting them"],
    [m.reports_read, "reports read"], [m.could_not_be_read, "links that could not be read"],
  ];
  $("lv-figs").innerHTML = fig.map(([n, t]) => `<li><b>${Number(n).toLocaleString("en-US")}</b>${esc(t)}</li>`).join("");
  $("lv-cost").textContent = `$${Number(m.cost_usd).toFixed(2)}`;
}

export async function startLiveMap() {
  if (map || !$("lv-map")) return;
  try {
    data = await fetch("data/live/incidents.json", { cache: "no-cache" }).then((r) => { if (!r.ok) throw new Error(r.status); return r.json(); });
  } catch (e) {
    $("lv-map").innerHTML = `<p class="note">The live data could not be loaded (${esc(e.message)}).</p>`;
    return;
  }
  stats(data.meta);
  const countries = [...new Set(data.events.map((e) => e.country).filter(Boolean))].sort();
  $("lv-country").insertAdjacentHTML("beforeend", countries.map((c) => `<option>${esc(c)}</option>`).join(""));
  map = L.map("lv-map", { worldCopyJump: true, minZoom: 2, maxZoom: 9, zoomSnap: 0.5 }).setView([22, 25], 2);
  map.attributionControl.setPrefix('<a href="https://leafletjs.com">Leaflet</a>');
  const esri = "https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/";
  L.tileLayer(esri + "World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}", { maxZoom: 16, attribution: "Tiles &copy; Esri, HERE, Garmin, &copy; OpenStreetMap contributors" }).addTo(map);
  map.createPane("labels").style.zIndex = 350;   // place names above the tiles, below the circles
  map.getPane("labels").style.pointerEvents = "none";
  L.tileLayer(esri + "World_Dark_Gray_Reference/MapServer/tile/{z}/{y}/{x}", { maxZoom: 16, pane: "labels" }).addTo(map);
  layer = L.layerGroup().addTo(map);
  ["lv-period", "lv-country", "lv-intent", "lv-several"].forEach((id) => $(id).addEventListener("change", () => { place = null; draw(); fitTo(filtered()); }));
  $("lv-reset").addEventListener("click", () => { place = null; draw(); });
  draw();
}

// Frame the attacks shown, so none falls outside a narrow map
function fitTo(evs) {
  const pts = evs.filter((e) => e.lat !== null && e.lon !== null).map((e) => [e.lat, e.lon]);
  if (pts.length) map.fitBounds(L.latLngBounds(pts), { padding: [28, 28], maxZoom: 5 });
}

// The map is drawn when its view is first shown (Leaflet needs a visible box)
let fitted = false;
export function sizeLiveMap() {
  if (!map) return;
  map.invalidateSize();
  if (!fitted) { fitTo(filtered()); fitted = true; }
}
