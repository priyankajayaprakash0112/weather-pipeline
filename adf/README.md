# Azure Data Factory — Ingestion (Schedule 1)

The ingestion layer is built in ADF (`adf-weatherpipe-pj01`). It extracts the
Open-Meteo API and lands the response **byte-for-byte** in Azure Blob Storage.

## Components
- **Linked services**
  - `ls_http_openmeteo` — HTTP, base URL `https://api.open-meteo.com`, anonymous auth.
  - `ls_blob_raw` — Azure Blob Storage (account key; managed identity is the production upgrade).
- **Datasets** (both **Binary**, so JSON is copied unmodified)
  - `ds_http_weather_src` — HTTP, relative URL:
    `/v1/forecast?latitude=59.33,57.71,55.60,63.83&longitude=18.07,11.97,13.00,20.26&current=temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code&timezone=Europe/Stockholm`
  - `ds_blob_weather_sink` — Blob, container `raw`, folder `weather`, dynamic filename:
    `@concat('weather_', formatDateTime(utcNow(), 'yyyyMMdd-HHmmss'), '.json')`
    (converted to Sweden time in the deployed version)
- **Pipeline** `pl_ingest_weather` — one Copy activity `Copy_Weather_API_to_Blob`
  (HTTP Binary source -> Blob Binary sink).
- **Trigger (Schedule 1)** `trg_weather_3x_daily` — Schedule, 06:00 / 12:00 / 18:00
  Europe/Stockholm, Started.

## Why Binary copy
Keeps the raw zone truly "as-is" — schema changes at the source cannot break
ingestion. All parsing is pushed downstream to dbt, where it is tested and
version-controlled.

