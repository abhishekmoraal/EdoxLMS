-- Save several shifts at once (a group such as Day + Morning + Evening), checking the timings only after
-- all of them are changed. Saving one shift at a time would make e.g. "shorten Day and Evening" impossible.
drop table if exists public._shift_migration_notes;

-- Every seat / own-shift clash in a library with the current timings (null = none).
create or replace function public.shift_clash_error(lib uuid) returns text
language sql stable security definer set search_path = '' as $$
  with t as (
    select ms.id, ms.member_id, ms.seat_id, ms.start_date, ms.end_date, m.full_name, sh.start_time as st, sh.end_time as et
    from public.member_shifts ms
    join public.shifts sh on sh.id = ms.shift_id
    join public.members m on m.id = ms.member_id and m.deleted_at is null
    where ms.library_id = lib)
  select string_agg(distinct case when a.member_id = b.member_id
           then format('%s has overlapping shifts', a.full_name)
           else format('Seat %s: %s and %s', se.label, a.full_name, b.full_name) end, '; ')
  from t a join t b on a.id < b.id
    and (a.seat_id = b.seat_id or a.member_id = b.member_id)
    and a.start_date <= b.end_date and b.start_date <= a.end_date
    and public.slots_overlap(a.st, a.et, b.st, b.et)
  left join public.seats se on se.id = a.seat_id $$;

-- Row checks are skipped while save_shifts runs; it checks the whole library at the end instead.
create or replace function public.check_shift_update() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  err text;
  clash text;
begin
  if new.type <> old.type or new.library_id <> old.library_id then
    raise exception 'The shift type cannot be changed.';
  end if;
  if new.type = 'complete' then
    new.start_time := '00:00';
    new.end_time := '00:00';
  end if;
  if coalesce(current_setting('edox.saving_shifts', true), '') = 'on' then return new; end if;

  err := public.shift_timing_error(new.library_id, new.id, new.start_time, new.end_time, new.enabled);
  if err is not null then raise exception '%', err; end if;

  if (new.start_time, new.end_time) is distinct from (old.start_time, old.end_time) then
    with t as (
      select ms.id, ms.member_id, ms.seat_id, ms.shift_id, ms.start_date, ms.end_date, m.full_name,
             case when ms.shift_id = new.id then new.start_time else sh.start_time end as st,
             case when ms.shift_id = new.id then new.end_time else sh.end_time end as et
      from public.member_shifts ms
      join public.shifts sh on sh.id = ms.shift_id
      join public.members m on m.id = ms.member_id and m.deleted_at is null
      where ms.library_id = new.library_id)
    select string_agg(distinct case when a.member_id = b.member_id
             then format('%s has overlapping shifts', a.full_name)
             else format('Seat %s: %s and %s', se.label, a.full_name, b.full_name) end, '; ')
      into clash
    from t a join t b on a.id < b.id
      and (a.shift_id = new.id or b.shift_id = new.id)
      and (a.seat_id = b.seat_id or a.member_id = b.member_id)
      and a.start_date <= b.end_date and b.start_date <= a.end_date
      and public.slots_overlap(a.st, a.et, b.st, b.et)
    left join public.seats se on se.id = a.seat_id;
    if clash is not null then
      raise exception 'These new timings would create clashes: %. Move these members first.', clash;
    end if;
  end if;
  return new;
end $$;

-- p_shifts: [{"id": "...", "name": "...", "start_time": "07:00", "end_time": "14:00", "default_fee": 500}, ...]
create or replace function public.save_shifts(p_library uuid, p_shifts jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  item jsonb;
  err text;
  clash text;
begin
  if not public.can_write_library(p_library) then raise exception 'Only the library owner can change shifts.'; end if;
  perform set_config('edox.saving_shifts', 'on', true);
  for item in select * from jsonb_array_elements(coalesce(p_shifts, '[]'::jsonb)) loop
    update public.shifts set
      name = coalesce(nullif(trim(item ->> 'name'), ''), name),
      start_time = coalesce((item ->> 'start_time')::time, start_time),
      end_time = coalesce((item ->> 'end_time')::time, end_time),
      default_fee = coalesce((item ->> 'default_fee')::numeric, default_fee)
    where id = (item ->> 'id')::uuid and library_id = p_library;
    if not found then raise exception 'Shift not found.'; end if;
  end loop;
  perform set_config('edox.saving_shifts', '', true);

  err := public.shift_timing_error(p_library);
  if err is not null then raise exception '%', err; end if;
  clash := public.shift_clash_error(p_library);
  if clash is not null then
    raise exception 'These new timings would create clashes: %. Move these members first.', clash;
  end if;
end $$;

revoke execute on function public.shift_clash_error(uuid) from anon, public;
revoke execute on function public.save_shifts(uuid, jsonb) from anon, public;
grant execute on function public.shift_clash_error(uuid), public.save_shifts(uuid, jsonb) to authenticated;
