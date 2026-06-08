-- =====================================================================
-- Weather Pipeline — Snowflake setup
-- Layers: RAW (bronze landing)  ->  ANALYTICS (gold, built by dbt)
-- Auth to Azure: storage integration (OAuth identity, NO secrets in SQL)
-- NOTE: identifiers like the tenant id are intentionally left as
--       placeholders so no credentials/identifiers are committed to git.
-- =====================================================================

USE ROLE ACCOUNTADMIN;

-- ---------- Compute + database + raw schema ----------
CREATE WAREHOUSE IF NOT EXISTS WH_PIPELINE
  WITH WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60 AUTO_RESUME = TRUE;

CREATE DATABASE IF NOT EXISTS WEATHER_DB;
CREATE SCHEMA   IF NOT EXISTS WEATHER_DB.RAW;

-- ---------- Secretless auth to Azure Blob (governance centerpiece) ----------
-- Least privilege: scoped to one container; on the Azure side the Snowflake
-- service principal is granted ONLY "Storage Blob Data Reader" (read-only).
CREATE STORAGE INTEGRATION azure_blob_int
  TYPE = EXTERNAL_STAGE
  STORAGE_PROVIDER = 'AZURE'
  ENABLED = TRUE
  AZURE_TENANT_ID = '<YOUR_AZURE_TENANT_ID>'
  STORAGE_ALLOWED_LOCATIONS = ('azure://<YOUR_STORAGE_ACCOUNT>.blob.core.windows.net/raw/');

-- Run DESC to obtain AZURE_CONSENT_URL + AZURE_MULTI_TENANT_APP_NAME,
-- accept consent, then assign "Storage Blob Data Reader" to the principal in Azure IAM.
DESC STORAGE INTEGRATION azure_blob_int;

-- ---------- File format, external stage, raw landing table ----------
CREATE OR REPLACE FILE FORMAT WEATHER_DB.RAW.JSON_FMT
  TYPE = JSON STRIP_OUTER_ARRAY = FALSE;

CREATE OR REPLACE STAGE WEATHER_DB.RAW.AZURE_STAGE
  STORAGE_INTEGRATION = azure_blob_int
  URL = 'azure://<YOUR_STORAGE_ACCOUNT>.blob.core.windows.net/raw/weather/'
  FILE_FORMAT = WEATHER_DB.RAW.JSON_FMT;

-- Bronze table: JSON stored natively as VARIANT + lineage columns
CREATE OR REPLACE TABLE WEATHER_DB.RAW.WEATHER_RAW (
  raw_json    VARIANT,
  source_file STRING,
  load_ts     TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ---------- Manual COPY INTO (idempotent: loads each file once) ----------
COPY INTO WEATHER_DB.RAW.WEATHER_RAW (raw_json, source_file)
FROM (SELECT $1, METADATA$FILENAME FROM @WEATHER_DB.RAW.AZURE_STAGE)
FILE_FORMAT = (FORMAT_NAME = WEATHER_DB.RAW.JSON_FMT)
ON_ERROR = 'CONTINUE';

-- ---------- Schedule 2: automated load task (15 min after ADF) ----------
GRANT EXECUTE TASK ON ACCOUNT TO ROLE ACCOUNTADMIN;

CREATE OR REPLACE TASK WEATHER_DB.RAW.LOAD_WEATHER_TASK
  WAREHOUSE = WH_PIPELINE
  SCHEDULE  = 'USING CRON 15 6,12,18 * * * Europe/Stockholm'
AS
  COPY INTO WEATHER_DB.RAW.WEATHER_RAW (raw_json, source_file)
  FROM (SELECT $1, METADATA$FILENAME FROM @WEATHER_DB.RAW.AZURE_STAGE)
  FILE_FORMAT = (FORMAT_NAME = WEATHER_DB.RAW.JSON_FMT)
  ON_ERROR = 'CONTINUE';

ALTER TASK WEATHER_DB.RAW.LOAD_WEATHER_TASK RESUME;   -- tasks start suspended!

-- ---------- dbt target schema + dedicated least-privilege role ----------
CREATE SCHEMA IF NOT EXISTS WEATHER_DB.ANALYTICS;

CREATE ROLE IF NOT EXISTS TRANSFORMER;
GRANT USAGE  ON WAREHOUSE WH_PIPELINE                  TO ROLE TRANSFORMER;
GRANT USAGE  ON DATABASE  WEATHER_DB                   TO ROLE TRANSFORMER;
GRANT USAGE  ON SCHEMA    WEATHER_DB.RAW               TO ROLE TRANSFORMER;
GRANT SELECT ON ALL    TABLES IN SCHEMA WEATHER_DB.RAW TO ROLE TRANSFORMER;
GRANT SELECT ON FUTURE TABLES IN SCHEMA WEATHER_DB.RAW TO ROLE TRANSFORMER;
GRANT ALL    ON SCHEMA    WEATHER_DB.ANALYTICS         TO ROLE TRANSFORMER;
GRANT ROLE TRANSFORMER TO ROLE ACCOUNTADMIN;

-- ---------- Handy verification queries ----------
-- SELECT raw_json, source_file, load_ts FROM WEATHER_DB.RAW.WEATHER_RAW;
-- SHOW TASKS IN SCHEMA WEATHER_DB.RAW;
-- SELECT name, state, scheduled_time, completed_time, error_message
--   FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY()) ORDER BY scheduled_time DESC;
