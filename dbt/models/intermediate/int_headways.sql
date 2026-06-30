-- Observed headways at the (route, direction, stop, service_date) grain.
-- Headway = gap between consecutive actual arrivals, via LAG window function.
-- Scheduled headway = gap between consecutive scheduled arrivals at that stop.
with actuals as (
    select
        ae.route_id,
        s.direction_id,
        ae.stop_id,
        ae.service_date,
        ae.actual_arrival,
        ae.scheduled_arrival
    from {{ ref('int_arrival_events') }} ae
    join {{ ref('int_scheduled_stop_times') }} s
      on s.trip_id = ae.trip_id
     and s.stop_sequence = ae.stop_sequence
     and s.service_date = ae.service_date
),
seq as (
    select
        route_id, direction_id, stop_id, service_date,
        actual_arrival,
        scheduled_arrival,
        lag(actual_arrival) over w     as prev_actual,
        lag(scheduled_arrival) over w  as prev_scheduled
    from actuals
    window w as (
        partition by route_id, direction_id, stop_id, service_date
        order by actual_arrival
    )
)
select
    route_id, direction_id, stop_id, service_date,
    actual_arrival,
    extract(epoch from (actual_arrival - prev_actual))       as observed_headway_sec,
    extract(epoch from (scheduled_arrival - prev_scheduled)) as scheduled_headway_sec
from seq
where prev_actual is not null
  and scheduled_arrival > prev_scheduled
