# Weather Data Pipeline

An end-to-end, automated data pipeline that ingests live weather for four
Swedish cities and serves it to a Tableau dashboard.

**Flow:** Open-Meteo API → Azure Data Factory → Azure Blob Storage → Snowflake → dbt → Tableau

## Tools per layer

| Layer | Tool | Object | Schedule |
|---|---|---|---|
| Data source | Open-Meteo API (free, no key, JSON) | HTTP GET, 4 cities | — |
| Ingestion | Azure Data Factory (Binary copy) | `pl_ingest_weather` | **Schedule 1:** 06/12/18 Stockholm |
| Raw storage | Azure Blob Storage | `raw/weather/*.json` (immutable, as-is) | — |
| Data warehouse | Snowflake (`COPY INTO` + Task) | `RAW.WEATHER_RAW` (VARIANT) | **Schedule 2:** :15 past, Stockholm |
| Transformation | dbt (staging + marts + tests) | `ANALYTICS.*` | **Schedule 3:** :30 past (UTC cron) |
| Visualization | Tableau Desktop (Live) | temperature dashboard | — |

## Medallion architecture

- **Bronze (raw):** `WEATHER_DB.RAW.WEATHER_RAW` — JSON stored natively as `VARIANT`, plus `source_file` and `load_ts` for lineage.
- **Silver (staging):** `stg_weather` — flattens the JSON array into one typed row per city per reading.
- **Gold (marts):** `fct_weather_observations` (deduplicated facts) and `agg_weather_daily` (daily per-city aggregates for the dashboard).

## Data source

Open-Meteo current weather for Stockholm, Gothenburg, Malmö, Umeå. Multiple
coordinates return a JSON **array**, one object per city, in the order
requested — so cities are mapped by **array position** (`location_index`),
not by fragile floating-point lat/long. The lookup lives in `seeds/dim_city.csv`.

## How it runs (the automated chain)

```
06:00  ADF trigger      extract API  -> land weather_<ts>.json in Blob
06:15  Snowflake TASK   COPY INTO    -> RAW.WEATHER_RAW  (new files only)
06:30  dbt job          dbt build    -> ANALYTICS marts + tests
 ~     Tableau (live)   refresh      -> new readings appear on the chart
```

`COPY INTO` keeps load history, so each Blob file is loaded exactly once
(idempotent). The mart dedupes per `(city, observed_at)`, so re-runs never
duplicate data.

## Documentation & tests (dbt)

- **Docs:** model + column descriptions in `models/staging/_sources.yml` and
  `models/marts/_marts.yml`; `dbt docs generate` renders the lineage graph.
- **Source freshness:** `warn_after` 12h / `error_after` 24h on `weather_raw`.
- **Tests (7):** `not_null` (city, observed_at, temperature_c, avg_temp_c),
  `relationships` (fct.city → dim_city.city), and two singular tests
  (`assert_temperature_in_range`, `assert_unique_city_observation`).

## Governance highlights

- **Secretless auth:** Snowflake → Azure via a **storage integration**
  (OAuth identity). No keys/SAS tokens in code or in this repo.
- **Least privilege:** the Snowflake principal has **read-only**
  (`Storage Blob Data Reader`) on a single scoped container; dbt runs under a
  dedicated `TRANSFORMER` role that can only read `RAW` and write `ANALYTICS`.
- **Lineage:** every warehouse row carries `source_file` + `load_ts`.
- **Quality gate:** `dbt build` fails (and stops bad data reaching Tableau) if
  any test fails.

## Key design trade-offs (why A, not B)

| Decision | Chosen | Over | Why |
|---|---|---|---|
| Ingestion copy | Binary (byte-exact) | REST/JSON parse | Raw stays as-is; source schema drift can't break the load |
| Load pattern | `COPY INTO` + Task | Snowpipe auto-ingest | Simple, transparent, demo-friendly; Snowpipe is the scale path |
| Warehouse landing | `VARIANT` | Pre-typed columns | Resilient to schema drift; one dbt model owns the shape |
| Snowflake auth | Storage integration | SAS token / key | Secretless, rotatable, least privilege |
| City mapping | Array index + seed | Join on lat/long | API snaps coords to a grid; index is exact |
| Viz | Tableau Live | Public/Extract | Real-time + data stays in the governed warehouse |

## Scalability (the upgrade path)

ForEach over many cities in ADF · **Snowpipe** event-driven loading · larger /
multi-cluster warehouse · dbt **incremental** models · event-driven
orchestration (trigger dbt on load completion) instead of a fixed clock.

## Repo structure

```
weather-pipeline/
├── README.md
├── dbt/            # dbt project: models, seeds, tests, sources, docs
├── snowflake/      # weather_pipeline.setup.sql: warehouse, storage integration, stage, table, COPY, task, roles
├── adf/            # ADF pipeline description (+ exported JSON)
└── screenshots/    # evidence the resources exist and have run
```

## Notes

No credentials are stored in this repository. Azure tenant id / storage account
are placeholders in `snowflake/weather_pipeline.setup.sql`; authentication is configured outside
version control (Snowflake storage integration + Azure IAM role assignment).
