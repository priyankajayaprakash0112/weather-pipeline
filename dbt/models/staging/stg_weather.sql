with source as (
    select raw_json, source_file, load_ts
    from {{ source('raw', 'weather_raw') }}
),

flattened as (
    select
        f.index                                    as location_index,
        f.value:current:time::timestamp_ntz        as observed_at,
        f.value:current:temperature_2m::float      as temperature_c,
        f.value:current:relative_humidity_2m::int  as humidity_pct,
        f.value:current:wind_speed_10m::float      as wind_speed_kmh,
        f.value:current:weather_code::int          as weather_code,
        s.source_file,
        s.load_ts
    from source s,
         lateral flatten(input => s.raw_json) f
)

select * from flattened
