-- Fails if a (city, observed_at) pair appears more than once (proves dedup works)
select city, observed_at, count(*) as n
from {{ ref('fct_weather_observations') }}
group by city, observed_at
having count(*) > 1
