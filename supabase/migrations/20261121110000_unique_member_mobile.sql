-- A student is identified by name + mobile number: two members of the same library cannot share a mobile number.
-- Members in the Bin don't count (restoring one is refused if the number was given to someone else meanwhile).
-- The same student may still join another library with the same number.

create or replace function public.check_member_mobile() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  other text;
begin
  if new.deleted_at is not null then return new; end if;
  select full_name into other from public.members
  where library_id = new.library_id and mobile = new.mobile and id <> new.id and deleted_at is null
  limit 1;
  if found then
    raise exception 'Mobile number % is already used by %. Two students cannot have the same mobile number.',
      new.mobile, other;
  end if;
  return new;
end $$;

create trigger members_check_mobile before insert or update of mobile, deleted_at on public.members
  for each row execute function public.check_member_mobile();

-- Also guaranteed by an index (covers two people saving at the same moment).
create unique index members_mobile_unique on public.members (library_id, mobile) where deleted_at is null;

revoke execute on function public.check_member_mobile() from anon, public, authenticated;
