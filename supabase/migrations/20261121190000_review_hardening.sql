-- Review clean-up.
-- 1. App users never need TRUNCATE / TRIGGER / REFERENCES. TRUNCATE in particular would skip RLS and the
--    "never deleted" triggers, so it is taken away from anon and authenticated (now and for future tables).
-- 2. Indexes for columns the app filters by (library lists, shift changes).

revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, trigger, references on tables from anon, authenticated;

create index if not exists announcements_library_idx on public.announcements (library_id, created_at desc);
create index if not exists salary_staff_library_idx on public.salary_staff (library_id);
create index if not exists support_messages_library_idx on public.support_messages (library_id, created_at desc);
create index if not exists member_shifts_shift_idx on public.member_shifts (shift_id);
