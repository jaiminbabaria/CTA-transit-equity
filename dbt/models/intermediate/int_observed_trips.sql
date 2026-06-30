-- Did a scheduled trip actually run? A trip is "observed" if we saw any ping
-- carrying its trip_id on that service date (regardless of stop match quality).
with scheduled_trips as (
    select distinct route_id, trip_id, service_date
    from {{ ref('int_scheduled_stop_times') }}
),
observed as (
    select distinct
        trip_id,
        (case when extract(hour from (reported_at at time zone 'America/Chicago')) < 3
              then ((reported_at at time zone 'America/Chicago') - interval '3 hour')::date
              else (reported_at at time zone 'America/Chicago')::date end) as service_date
    from {{ ref('stg_cta__vehicle_positions') }}
    where trip_id is not null
)
select
    st.route_id,
    st.trip_id,
    st.service_date,
    (o.trip_id is not null) as was_observed
from scheduled_trips st
left join observed o
       on o.trip_id = st.trip_id and o.service_date = st.service_date
