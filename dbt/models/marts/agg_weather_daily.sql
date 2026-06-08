select
    city,
    country,
    date_trunc('day', observed_at) as obs_date,
    round(avg(temperature_c), 1)   as avg_temp_c,
    max(temperature_c)             as max_temp_c,
    min(temperature_c)             as min_temp_c,
    round(avg(humidity_pct))       as avg_humidity_pct
from {{ ref('fct_weather_observations') }}
group by city, country, date_trunc('day', observed_at)
