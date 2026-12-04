-- my_libraries also returns the library's GPS point and attendance radius (Settings > Library profile and the
-- Attendance screen show and edit them). The return type changes, so the function is dropped and recreated.
drop function if exists public.my_libraries();

create function public.my_libraries()
returns table(id uuid, name text, address text, location text, is_trial boolean, access_until timestamptz,
  seat_limit integer, plan_name text, reminder_days_before integer, role text, permissions jsonb,
  created_at timestamptz, suspended_reason text, latitude double precision, longitude double precision,
  attendance_radius_m integer)
language sql stable security definer set search_path = '' as $$
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'owner', jsonb_build_object(
           'add_members', true, 'edit_members', true, 'collect_fees', true, 'edit_fees', true,
           'assign_seats', true, 'send_announcements', true, 'manage_expenses', true, 'view_insights', true,
           'mark_attendance', true),
         l.created_at, case when l.suspended_at is not null then coalesce(l.suspended_reason, 'Suspended') end,
         l.latitude, l.longitude, l.attendance_radius_m
  from public.libraries l left join public.subscription_plans sp on sp.id = l.plan_id
  where l.owner_id = auth.uid()
  union all
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'staff', jsonb_build_object(
           'add_members', s.can_add_members, 'edit_members', s.can_edit_members,
           'collect_fees', s.can_collect_fees, 'edit_fees', s.can_edit_fees,
           'assign_seats', s.can_assign_seats, 'send_announcements', s.can_send_announcements,
           'manage_expenses', s.can_manage_expenses, 'view_insights', s.can_view_insights,
           'mark_attendance', s.can_mark_attendance),
         l.created_at, case when l.suspended_at is not null then coalesce(l.suspended_reason, 'Suspended') end,
         l.latitude, l.longitude, l.attendance_radius_m
  from public.library_staff s
  join public.libraries l on l.id = s.library_id
  left join public.subscription_plans sp on sp.id = l.plan_id
  where s.phone = public.current_phone() and l.owner_id <> auth.uid()
  order by created_at
$$;

revoke all on function public.my_libraries() from public, anon;
grant execute on function public.my_libraries() to authenticated;
