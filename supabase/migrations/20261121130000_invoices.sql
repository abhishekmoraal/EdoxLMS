-- EDOX Library: one invoice per payment, created in the same transaction as the payment (trigger on payments).
-- The invoice keeps a snapshot of the library, member, shifts, seats, locker and payment exactly as they were at
-- payment time, so it never changes when the member is edited later. No invoice number is generated or shown.

create table public.invoices (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id),
  payment_id uuid not null unique references public.payments (id),
  member_id uuid references public.members (id),
  invoice_date timestamptz not null,
  total numeric(10, 2) not null,
  data_snapshot jsonb not null,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index invoices_member_idx on public.invoices (member_id, invoice_date desc);
create index invoices_library_idx on public.invoices (library_id, invoice_date desc);

-- "XXXX-XXXX-1234", or null when no Aadhaar was entered.
create or replace function public.mask_aadhaar(a text) returns text
language sql immutable set search_path = '' as $$
  select case when coalesce(a, '') = '' then null else 'XXXX-XXXX-' || right(a, 4) end $$;

-- Snapshot of a payment. Line items: the member's shifts written in this same transaction (the payment RPCs save
-- the member's shifts just before the payment), one per shift with its seat, plan and dates; the amount is split by
-- each shift's monthly fee. Older payments without such rows get one line from the payment itself.
create or replace function public.build_invoice_snapshot(p public.payments) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  lib record;
  mem record;
  items jsonb;
  weight_sum numeric;
  n int;
begin
  select l.name, l.address, l.location, pr.phone as owner_phone into lib
  from public.libraries l join public.profiles pr on pr.id = l.owner_id where l.id = p.library_id;
  select m.*, lk.label as locker_label into mem
  from public.members m left join public.lockers lk on lk.id = m.locker_id where m.id = p.member_id;

  with rows as (
    select s.name as shift_name, s.start_time, se.label as seat_label, coalesce(ms.plan_label, p.plan_label) as plan,
           case when p.kind = 'renewal'
                then greatest(ms.start_date, (ms.end_date + 1 - make_interval(months => p.months))::date)
                else ms.start_date end as start_date,
           ms.end_date, s.default_fee * p.months as weight
    from public.member_shifts ms
    join public.shifts s on s.id = ms.shift_id
    left join public.seats se on se.id = ms.seat_id
    where ms.member_id = p.member_id and ms.updated_at = p.paid_at)
  select jsonb_agg(to_jsonb(r) order by r.start_time), sum(r.weight), count(*) into items, weight_sum, n from rows r;

  if coalesce(n, 0) = 0 then
    items := jsonb_build_array(jsonb_build_object('shift_name', p.slot_name, 'seat_label', p.seat_label,
      'plan', p.plan_label, 'start_date', p.period_start, 'end_date', p.period_end, 'weight', p.amount));
    weight_sum := p.amount;
    n := 1;
  end if;

  -- Amount per line: split the paid total by weight (equal split when every fee is 0); rounding goes to the last line.
  select jsonb_agg(
           (x.item - 'weight' - 'start_time') || jsonb_build_object('amount',
             case when x.ord < n
                  then round(case when coalesce(weight_sum, 0) = 0 then p.amount / n
                                  else p.amount * (x.item ->> 'weight')::numeric / weight_sum end, 2)
                  else null end)
           order by x.ord)
    into items
  from jsonb_array_elements(items) with ordinality as x (item, ord);
  -- Last line gets the remainder so the lines add up to the total exactly.
  items := jsonb_set(items, array[(n - 1)::text, 'amount'],
    to_jsonb(p.amount - coalesce((select sum((e ->> 'amount')::numeric) from jsonb_array_elements(items) e
                                  where e ->> 'amount' is not null), 0)));

  return jsonb_build_object(
    'library', jsonb_strip_nulls(jsonb_build_object('name', lib.name, 'address', lib.address,
      'owner_mobile', lib.owner_phone)),
    'member', jsonb_strip_nulls(jsonb_build_object('full_name', mem.full_name, 'mobile', mem.mobile,
      'alt_mobile', mem.alt_mobile, 'email', mem.email, 'address', mem.address, 'gender', mem.gender,
      'aadhaar_masked', public.mask_aadhaar(mem.aadhaar), 'locker', mem.locker_label)),
    'payment', jsonb_strip_nulls(jsonb_build_object('paid_at', p.paid_at, 'kind', p.kind, 'method', p.method,
      'months', p.months, 'plan', p.plan_label, 'collected_by', p.collected_by_name, 'total', p.amount)),
    'items', items);
end $$;

create or replace function public.create_invoice_for_payment() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.invoices (library_id, payment_id, member_id, invoice_date, total, data_snapshot, created_by)
  values (new.library_id, new.id, new.member_id, new.paid_at, new.amount, public.build_invoice_snapshot(new),
    new.collected_by)
  on conflict (payment_id) do nothing; -- one payment = one invoice
  return new;
end $$;

create trigger payments_create_invoice after insert on public.payments
  for each row execute function public.create_invoice_for_payment();

-- If a payment is ever edited, its invoice is updated (payment fields only; the member details stay as they were).
create or replace function public.update_invoice_for_payment() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  inv public.invoices;
  ratio numeric;
begin
  select * into inv from public.invoices where payment_id = new.id for update;
  if inv.id is null then return new; end if;
  ratio := case when coalesce(old.amount, 0) = 0 then null else new.amount / old.amount end;
  update public.invoices set
    invoice_date = new.paid_at,
    total = new.amount,
    data_snapshot = jsonb_set(
      jsonb_set(inv.data_snapshot, '{payment}', coalesce(inv.data_snapshot -> 'payment', '{}'::jsonb)
        || jsonb_strip_nulls(jsonb_build_object('paid_at', new.paid_at, 'method', new.method, 'months', new.months,
             'plan', new.plan_label, 'collected_by', new.collected_by_name, 'total', new.amount))),
      '{items}',
      coalesce((select jsonb_agg(e || jsonb_build_object('amount',
                  case when ratio is null then (e ->> 'amount')::numeric else round((e ->> 'amount')::numeric * ratio, 2) end))
                from jsonb_array_elements(inv.data_snapshot -> 'items') e), '[]'::jsonb)),
    updated_at = now()
  where id = inv.id;
  return new;
end $$;

create trigger payments_update_invoice after update of amount, method, months, plan_label, paid_at, collected_by_name
  on public.payments for each row execute function public.update_invoice_for_payment();

-- Invoices are kept forever, like payments.
create or replace function public.refuse_delete() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception '% are never deleted. Update them instead (an unpaid member or library simply expires).',
    case tg_table_name
      when 'libraries' then 'Libraries'
      when 'members' then 'Members'
      when 'member_shifts' then 'Member shifts'
      when 'invoices' then 'Invoices'
      else 'Payments' end;
end $$;
create trigger invoices_never_delete before delete on public.invoices
  for each row execute function public.refuse_delete();

-- Invoices for payments made before this feature.
insert into public.invoices (library_id, payment_id, member_id, invoice_date, total, data_snapshot, created_by)
select p.library_id, p.id, p.member_id, p.paid_at, p.amount, public.build_invoice_snapshot(p), p.collected_by
from public.payments p
on conflict (payment_id) do nothing;

-- "Invoice sent on WhatsApp" / "Invoice PDF shared" in the member history. Needs the "collect fees" permission.
create or replace function public.log_invoice_action(p_invoice uuid, p_action text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  inv public.invoices;
begin
  if p_action not in ('whatsapp', 'pdf') then raise exception 'Unknown action.'; end if;
  select * into inv from public.invoices where id = p_invoice;
  if inv.id is null then raise exception 'Invoice not found.'; end if;
  if not public.has_library_permission(inv.library_id, 'collect_fees') then
    raise exception 'You do not have permission to send invoices.';
  end if;
  if inv.member_id is null then return; end if;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (inv.library_id, inv.member_id, case p_action when 'whatsapp' then 'invoice_sent' else 'invoice_shared' end,
    jsonb_build_object('paid_at', inv.invoice_date, 'amount', inv.total), auth.uid(), public.actor_name());
end $$;

-- -------------------------------------------------------------------- Access
alter table public.invoices enable row level security;
-- Owner and staff of the library (and Administration, read-only, like all library data).
create policy invoices_select on public.invoices for select to authenticated using (public.can_read_library(library_id));
revoke all on public.invoices from anon;
revoke insert, update, delete on public.invoices from authenticated;

revoke execute on function public.build_invoice_snapshot(public.payments) from anon, public, authenticated;
revoke execute on function public.create_invoice_for_payment() from anon, public, authenticated;
revoke execute on function public.update_invoice_for_payment() from anon, public, authenticated;
revoke execute on function public.mask_aadhaar(text) from anon, public;
revoke execute on function public.log_invoice_action(uuid, text) from anon, public;
grant execute on function public.log_invoice_action(uuid, text) to authenticated;
