-- Fails if any temperature is physically implausible
select city, observed_at, temperature_c
from {{ ref('fct_weather_observations') }}
where temperature_c < -60 or temperature_c > 60
