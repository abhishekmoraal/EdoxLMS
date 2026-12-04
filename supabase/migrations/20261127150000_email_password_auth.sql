-- Email + password sign-up next to Google.
-- 1. The mobile number typed at sign-up (user metadata "mobile") is saved on the profile, so the account does not
--    have to add it again after verifying the email. An invalid number is ignored (the app asks for it then).
-- 2. email_login_status: after a failed email login, the app asks why, to show a clear message
--    (no account / not verified / Google only / wrong password). This tells a caller whether an email is
--    registered, which the product asks for ("account not found"); it returns nothing else about the account.
create or replace function public.handle_auth_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  typed text := regexp_replace(coalesce(new.raw_user_meta_data ->> 'mobile', ''), '\D', '', 'g');
begin
  if length(typed) = 12 and typed like '91%' then typed := substr(typed, 3); end if;
  insert into public.profiles (id, phone, email, full_name, mobile)
  values (new.id, new.phone, lower(new.email),
          nullif(trim(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', '')), ''),
          case when typed ~ '^[6-9][0-9]{9}$' then typed end)
  on conflict (id) do update set phone = excluded.phone, email = excluded.email,
    full_name = coalesce(public.profiles.full_name, excluded.full_name),
    mobile = coalesce(public.profiles.mobile, excluded.mobile);
  return new;
end $$;

create or replace function public.email_login_status(p_email text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare
  u auth.users;
begin
  select * into u from auth.users
  where lower(email) = lower(trim(coalesce(p_email, ''))) and deleted_at is null
  order by created_at limit 1;
  if u.id is null then return 'not_found'; end if;
  if u.email_confirmed_at is null then return 'not_verified'; end if;
  if coalesce(u.encrypted_password, '') = '' then return 'no_password'; end if;
  return 'password';
end $$;
revoke all on function public.email_login_status(text) from public;
grant execute on function public.email_login_status(text) to anon, authenticated;
