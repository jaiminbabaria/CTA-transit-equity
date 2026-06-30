-- Expand the GTFS schedule onto every observed service date and resolve each
-- scheduled stop event to an absolute, tz-aware timestamp.
-- A service_id runs on a date if (a) the weekday flag in calendar is on and the
-- date is within [start_date, end_date], and not removed by calendar_dates, OR
-- (b) it is explicitly added by calendar_dates (exception_type = 1).
with dates as (
    select service_date from {{ ref('int_observed_service_dates') }}
),
cal as (
    select * from {{ ref('stg_gtfs__calendar') }}
),
weekday_active as (
    select c.service_id, d.service_date
    from cal c
    join dates d
      on d.service_date between c.start_date and c.end_date
     and case extract(dow from d.service_date)
            when 0 then c.sunday when 1 then c.monday when 2 then c.tuesday
            when 3 then c.wednesday when 4 then c.thursday when 5 then c.friday
            when 6 then c.saturday end = 1
),
removed as (
    select service_id, date as service_date
    from {{ source('raw', 'gtfs_calendar_dates') }} where exception_type = 2
),
added as (
    select cd.service_id, cd.date as service_date
    from {{ source('raw', 'gtfs_calendar_dates') }} cd
    join dates d on d.service_date = cd.date
    where cd.exception_type = 1
),
active_services as (
    select service_id, service_date from weekday_active
    except
    select service_id, service_date from removed
    union
    select service_id, service_date from added
),
trips as (
    select trip_id, route_id, service_id, direction_id from {{ ref('stg_gtfs__trips') }}
),
st as (
    select trip_id, stop_id, stop_sequence, arrival_sec from {{ ref('stg_gtfs__stop_times') }}
)
select
    t.route_id,
    t.trip_id,
    t.direction_id,
    s.service_date,
    st.stop_id,
    st.stop_sequence,
    st.arrival_sec,
    -- absolute scheduled arrival (handles arrival_sec >= 86400 naturally)
    ((s.service_date::timestamp + (st.arrival_sec * interval '1 second'))
        at time zone 'America/Chicago') as scheduled_arrival
from active_services s
join trips t on t.service_id = s.service_id
join st     on st.trip_id  = t.trip_id
