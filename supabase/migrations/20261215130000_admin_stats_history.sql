-- Day-by-day history of the admin Dashboard's figures, for the graph on each tile.
-- Runs after 20261215120000_swap_usdc_erc20.sql. Needs 20261027130000_activity_logs.sql (for bans).
--
-- Nothing new is stored: each day is rebuilt from the rows' own timestamps. So the history only knows
-- about rows that still exist. A deleted account or chat drops out of every past day too, and
-- deleted messages count until the moment they were deleted (they are kept, with deleted_at).
-- Bans come from the activity log. Someone banned before the log existed counts as banned since
-- their account was made.
--
-- Days are calendar days in p_time_zone, so they match the admin's own clock. The last row is today,
-- so far; it equals what admin_stats() shows now.

create or replace function public.admin_stats_history(p_days integer default 30, p_time_zone text default 'UTC')
returns table (
  day date,
  total_users bigint,
  total_admins bigint,
  banned_users bigint,
  direct_chats bigint,
  group_chats bigint,
  room_count bigint,
  message_count bigint,
  -- Messages sent that day and not deleted since.
  messages_sent bigint,
  open_reports bigint
)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  v_days integer := least(greatest(coalesce(p_days, 30), 2), 365);
  v_today date;
  v_first date;
begin
  perform public.require_admin();
  if not exists (select 1 from pg_timezone_names z where z.name = p_time_zone) then
    raise exception 'Unknown time zone: %', p_time_zone;
  end if;
  v_today := (now() at time zone p_time_zone)::date;
  v_first := v_today - (v_days - 1);

  return query
  with days as (
    select v_first + g as day, ((v_first + g + 1)::timestamp at time zone p_time_zone) as day_end
    from generate_series(0, v_days - 1) g
  ),
  -- Every row adds one to (or takes one from) a running total at the moment it happens.
  changes as (
    select 'users'::text as metric, u.created_at as happened_at, 1 as delta from auth.users u
    union all
    select 'admins', a.created_at, 1 from public.admins a
    union all
    select
      case c.kind when 'direct' then 'direct_chats' when 'group' then 'group_chats' else 'rooms' end,
      c.created_at, 1
    from public.conversations c
    where c.kind in ('direct', 'group', 'room')
    union all
    select 'messages', m.created_at, 1 from public.messages m
    union all
    select 'messages', m.deleted_at, -1 from public.messages m where m.deleted_at is not null
    union all
    select 'reports', r.created_at, 1 from public.reports r
    union all
    select 'reports', r.resolved_at, -1 from public.reports r where r.resolved_at is not null
  ),
  -- Changes from before the window count towards its first day.
  per_day as (
    select ch.metric, greatest((ch.happened_at at time zone p_time_zone)::date, v_first) as day, sum(ch.delta) as delta
    from changes ch
    group by 1, 2
  ),
  metrics as (
    select unnest(array['users', 'admins', 'direct_chats', 'group_chats', 'rooms', 'messages', 'reports']) as metric
  ),
  totals as (
    select d.day, mt.metric,
      sum(coalesce(p.delta, 0)) over (partition by mt.metric order by d.day) as total
    from days d
    cross join metrics mt
    left join per_day p on p.day = d.day and p.metric = mt.metric
  ),
  sent as (
    select (m.created_at at time zone p_time_zone)::date as day, count(*) as n
    from public.messages m
    where m.deleted_at is null
      and m.created_at >= (v_first::timestamp at time zone p_time_zone)
    group by 1
  ),
  -- Everyone who was ever banned: in the log, or banned now.
  ban_candidates as (
    select u.id, u.created_at, u.banned_until > now() as banned_now,
      exists (
        select 1 from public.activity_logs l
        where l.target_user_id = u.id and l.action in ('admin.banned', 'admin.unbanned')
      ) as logged
    from auth.users u
    where u.banned_until > now()
      or exists (
        select 1 from public.activity_logs l
        where l.target_user_id = u.id and l.action in ('admin.banned', 'admin.unbanned')
      )
  ),
  banned as (
    select d.day, count(b.id) as n
    from days d
    left join ban_candidates b
      on b.created_at < d.day_end
      and case
        when b.logged then (
          select l.action from public.activity_logs l
          where l.target_user_id = b.id
            and l.action in ('admin.banned', 'admin.unbanned')
            and l.created_at < d.day_end
          order by l.id desc
          limit 1
        ) is not distinct from 'admin.banned'
        else b.banned_now
      end
    group by d.day
  )
  select
    d.day,
    max(t.total) filter (where t.metric = 'users')::bigint,
    max(t.total) filter (where t.metric = 'admins')::bigint,
    max(bn.n)::bigint,
    max(t.total) filter (where t.metric = 'direct_chats')::bigint,
    max(t.total) filter (where t.metric = 'group_chats')::bigint,
    max(t.total) filter (where t.metric = 'rooms')::bigint,
    max(t.total) filter (where t.metric = 'messages')::bigint,
    coalesce(max(s.n), 0)::bigint,
    max(t.total) filter (where t.metric = 'reports')::bigint
  from days d
  join totals t on t.day = d.day
  join banned bn on bn.day = d.day
  left join sent s on s.day = d.day
  group by d.day
  order by d.day;
end;
$$;

revoke all on function public.admin_stats_history(integer, text) from public, anon;
grant execute on function public.admin_stats_history(integer, text) to authenticated;
