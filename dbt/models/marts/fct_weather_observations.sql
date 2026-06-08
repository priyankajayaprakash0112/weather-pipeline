with stg as (
    select * from {{ ref('stg_weather') }}
),

city as (
    select * from {{ ref('dim_city') }}
),

joined as (
    select
        c.city,
        c.country,
        stg.observed_at,
        stg.temperature_c,
        stg.humidity_pct,
        stg.wind_speed_kmh,
        stg.weather_code,
        stg.load_ts,
        row_number() over (
            partition by c.city, stg.observed_at
            order by stg.load_ts desc
        ) as rn
    from stg
    inner join city as c on stg.location_index = c.location_index
)

select
    city, country, observed_at,
    temperature_c, humidity_pct, wind_speed_kmh, weather_code
from joined
where rn = 1
