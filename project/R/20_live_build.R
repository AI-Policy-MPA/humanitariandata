# 20_live_build.R
#
# Live map, step 3 (Build): turns the incident cards of every live run
# (data/processed/live/cards.csv, from R/19_live_code.R) into the events the
# toolkit's map shows, and writes them for the page.
#
#   1. Cards. Only cards from reports the model coded `attack_hc = yes`, and not
#      those whose perpetrator is a non-conflict actor (as in the pilot).
#   2. Events. The same attack is reported by many outlets. Cards in the same
#      country with the same date (or month), area and settlement are one event;
#      a card with no settlement joins an event with a settlement on the same
#      date in the same area, as in R/11_match_shcc.R. Each event lists every
#      outlet that reported it. Syndicated copies of one story count as separate
#      outlets, so the page says "outlets", not "independent sources".
#   3. Place. Events are placed at the label point of their first-level area
#      (oblast, governorate, state) from Natural Earth, matched by name; if the
#      area is not given or not found, at the country's label point. The map
#      marks which. No facility coordinates are used, as in the codebook.
#
# Natural Earth (public domain, naturalearthdata.com) admin-1 areas and admin-0
# countries are downloaded once into data/raw/naturalearth/ and reduced to two
# small tables in data/processed/geo/.
#
# Writes:
#   ../docs/data/live/incidents.json   events, outlets and run counts for the map
#
# Run from the project/ folder: Rscript R/20_live_build.R

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(purrr)
library(stringr)
library(tidyr)
suppressPackageStartupMessages(library(jsonlite))

live_dir <- "data/processed/live"
geo_dir <- "data/processed/geo"
ne_dir <- "data/raw/naturalearth"
out_file <- "../docs/data/live/incidents.json"
dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
dir.create(geo_dir, recursive = TRUE, showWarnings = FALSE)

# ---- Place names --------------------------------------------------------------

# Words that name the kind of area, not the area
area_words <- c("oblast", "oblasts", "governorate", "province", "provincia", "provincie", "region", "regione",
                "state", "district", "department", "departement", "departamento", "prefecture", "wilaya",
                "wilayah", "muhafazat", "muhafazah", "city", "of", "the", "raion", "krai", "kray", "county",
                "division", "territory", "municipality", "region de", "estado", "etat", "autonomous")
norm_place <- function(x) {
  x <- stringi::stri_trans_general(coalesce(x, ""), "Latin-ASCII") |> str_to_lower()
  x <- str_replace_all(x, "['’`]", "") |> str_replace_all("[^a-z0-9]+", " ")
  x <- str_replace_all(x, paste0("\\b(", paste(area_words, collapse = "|"), ")\\b"), " ")
  str_squish(x)
}

ne_file <- function(f) {
  path <- file.path(ne_dir, paste0(f, ".geojson"))
  if (!file.exists(path)) {
    dir.create(ne_dir, recursive = TRUE, showWarnings = FALSE)
    download.file(paste0("https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/", f, ".geojson"),
                  path, quiet = TRUE, mode = "wb")
  }
  fromJSON(path, simplifyVector = TRUE)$features$properties
}

admin1_file <- file.path(geo_dir, "admin1_points.csv")
country_file <- file.path(geo_dir, "country_points.csv")
if (!file.exists(admin1_file) || !file.exists(country_file)) {
  a1 <- ne_file("ne_10m_admin_1_states_provinces") |> as_tibble()
  variants <- c("name", "name_en", "name_alt", "woe_name", "gn_name", "gns_name", "name_local",
                "name_fr", "name_es", "name_de")
  a1 |>
    mutate(row = row_number(), area = name) |>
    select(row, adm0_a3, admin, area, all_of(variants), latitude, longitude) |>
    pivot_longer(all_of(variants), names_to = "field", values_to = "variant") |>
    filter(!is.na(variant)) |>
    mutate(variant = str_split(variant, "\\|")) |>
    unnest(variant) |>
    mutate(key = norm_place(variant)) |>
    filter(key != "") |>
    group_by(row, adm0_a3, admin, area, latitude, longitude) |>
    summarise(keys = paste(unique(key), collapse = "|"), .groups = "drop") |>
    select(-row) |>
    write_csv(admin1_file)
  ne_file("ne_50m_admin_0_countries") |> as_tibble() |>
    transmute(adm0_a3 = ADM0_A3, iso_a3 = ISO_A3, name = NAME, name_long = NAME_LONG,
              lon = LABEL_X, lat = LABEL_Y) |>
    write_csv(country_file)
}
admin1 <- read_csv(admin1_file, show_col_types = FALSE)
countries <- read_csv(country_file, show_col_types = FALSE)

# Country name (as the model writes it) to Natural Earth's country code
country_code <- function(x) {
  extra <- c("occupied palestinian territory" = "PSE", "palestine" = "PSE", "gaza" = "PSE", "gaza strip" = "PSE",
             "west bank" = "PSE", "drc" = "COD", "dr congo" = "COD", "kosovo" = "XKX", "south sudan" = "SSD")
  iso <- unname(extra[str_to_lower(str_squish(x))])
  iso <- coalesce(iso, suppressWarnings(countrycode::countrycode(x, "country.name", "iso3c", warn = FALSE)))
  # Natural Earth codes that differ from ISO 3166
  ne <- countries$adm0_a3[match(iso, countries$iso_a3)]
  coalesce(ne, c(PSE = "PSX", SSD = "SDS", XKX = "KOS")[iso], iso)
}

place_of <- function(iso, area, settlement) {
  hit <- function(cands, key) {
    if (key == "") return(NULL)
    k <- cands[map_lgl(str_split(cands$keys, "\\|"), \(v) key %in% v), ]
    if (nrow(k) == 0) return(NULL)
    k[1, ]
  }
  cands <- admin1[admin1$adm0_a3 %in% iso, ]
  a <- hit(cands, norm_place(area))
  if (is.null(a)) a <- hit(cands, norm_place(settlement))   # a city with the area's name
  if (!is.null(a)) return(list(lat = a$latitude, lon = a$longitude, precision = "area", place = a$area))
  cty <- countries[countries$adm0_a3 %in% iso, ]
  if (nrow(cty) > 0) return(list(lat = cty$lat[1], lon = cty$lon[1], precision = "country", place = NA_character_))
  list(lat = NA_real_, lon = NA_real_, precision = "none", place = NA_character_)
}

# ---- Cards and events ---------------------------------------------------------

read_c <- function(f) read_csv(file.path(live_dir, f), show_col_types = FALSE, col_types = cols(.default = "c"))
reads <- read_c("reads.csv")
runs <- read_c("runs.csv")
cards <- if (file.exists(file.path(live_dir, "cards.csv"))) read_c("cards.csv") else tibble()

yes <- reads |> filter(status == "coded", attack_hc == "yes") |>
  distinct(run_id, url, .keep_all = TRUE)
cards <- cards |>
  inner_join(yes |> select(run_id, url, kind, outlet, outlet_country, outlet_type, ownership, language,
                           title, published, report_country),
             by = c("run_id", "url")) |>
  filter(perpetrator_type != "non_conflict_actor") |>
  mutate(when = coalesce(na_if(incident_date, ""), na_if(incident_month, "")),
         iso = country_code(coalesce(na_if(country, ""), report_country)),
         a_key = norm_place(admin1), s_key = norm_place(settlement))

# Same country, date, area and settlement: one event. A card with no settlement
# joins an event with a settlement on the same date in the same area.
cards <- cards |>
  mutate(event = ifelse(is.na(when) | is.na(iso), paste("own", run_id, url, incident_k),
                        paste(iso, when, a_key, s_key))) |>
  group_by(iso, when, a_key) |>
  mutate(event = ifelse(s_key == "" & !is.na(when) & any(s_key != ""),
                        first(event[s_key != ""]), event)) |>
  ungroup()

# The card that says most stands for the event
filled <- function(df) rowSums(!is.na(df) & df != "" & df != "not_stated" & df != "none_or_unclear" & df != "no")
cards$filled <- filled(cards)
split_list <- function(x) { v <- unlist(str_split(coalesce(x, ""), "; ")); unique(v[!v %in% c("", "NA")]) }
int_or_null <- function(x) if (is.na(x) || x == "") NULL else as.integer(x)

events <- cards |>
  group_by(event) |>
  arrange(desc(filled), .by_group = TRUE) |>
  group_map(function(g, k) {
    r <- g[1, ]
    pl <- place_of(r$iso, r$admin1, r$settlement)
    outlets <- g |> distinct(url, .keep_all = TRUE) |>
      transmute(outlet, url, title, published, kind, ownership = na_if(ownership, ""),
                outlet_type, outlet_country = na_if(outlet_country, ""))
    intents <- unique(g$intent_as_reported)
    list(
      id = substr(rlang::hash(k$event), 1, 12),
      incident_date = na_if(r$incident_date, ""), incident_month = na_if(r$incident_month, ""), date_basis = r$date_basis,
      first_reported = if (all(is.na(g$published))) NA_character_ else min(g$published, na.rm = TRUE),
      country = r$country, iso3 = r$iso, admin1 = r$admin1, settlement = r$settlement,
      facility_name = r$facility_name,
      lat = pl$lat, lon = pl$lon, precision = pl$precision, area = pl$place,
      targets = I(split_list(paste(na.omit(g$targets), collapse = "; "))),
      facility_type = r$facility_type, location = r$location, facility_harm = r$facility_harm,
      armed_entry = r$armed_entry, military_occupation = r$military_occupation,
      supplies_looted = r$supplies_looted, transport_harm = r$transport_harm,
      transport_n = int_or_null(r$transport_n), emergency_services = r$emergency_services,
      children_or_maternity = r$children_or_maternity, utilities_hit = r$utilities_hit,
      hw_killed = int_or_null(r$hw_killed), hw_injured = int_or_null(r$hw_injured),
      hw_kidnapped = int_or_null(r$hw_kidnapped), hw_arrested = int_or_null(r$hw_arrested),
      patients_killed = int_or_null(r$patients_killed), patients_injured = int_or_null(r$patients_injured),
      others_killed = int_or_null(r$others_killed), others_injured = int_or_null(r$others_injured),
      any_death = r$any_death, weapon = r$weapon, perpetrator_type = r$perpetrator_type,
      perpetrator_name = r$perpetrator_name,
      intent_as_reported = r$intent_as_reported,
      intent_differs = length(setdiff(intents, "not_stated")) > 1,
      intent_signs = I(split_list(paste(na.omit(g$intent_signs), collapse = "; "))),
      service_impact = r$service_impact, days_out_of_service = int_or_null(r$days_out_of_service),
      certainty = if (any(g$certainty == "reported")) "reported" else "alleged",
      summary = r$summary,
      n_outlets = n_distinct(g$outlet),
      outlets = outlets
    )
  })

# ---- Write --------------------------------------------------------------------

sources <- read_csv("data/live_sources.csv", show_col_types = FALSE)
num <- function(x) sum(as.numeric(x), na.rm = TRUE)
meta <- list(
  updated = max(runs$finished),
  first_run = min(runs$finished),
  runs = nrow(runs),
  reports_read = sum(reads$status == "coded"),
  could_not_be_read = sum(str_detect(reads$status, "^could not be read|^social link")),
  said_yes = nrow(yes),
  cards = nrow(cards),
  events = length(events),
  placed_by_area = sum(map_chr(events, "precision") == "area"),
  outlets_reporting = n_distinct(cards$outlet),
  feeds = nrow(sources),
  feed_regions = I(sort(unique(sources$region))),
  headlines_screened = num(runs$screened),
  cost_usd = round(num(runs$cost_usd), 2),
  model = "claude-opus-5-5",
  prompt = "data/prompt.txt",
  schema = "data/schema.json"
)
write(toJSON(list(meta = meta, events = events), auto_unbox = TRUE, null = "null", na = "null", digits = 6),
      out_file)
message(sprintf("%d events from %d cards (%d placed in their area, the rest at the country). Wrote %s.",
                length(events), nrow(cards), meta$placed_by_area, out_file))
