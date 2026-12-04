-- Invoice line items leave out empty fields (e.g. no plan label) instead of storing null.
create or replace function public.strip_invoice_items(snapshot jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_set(snapshot, '{items}',
    coalesce((select jsonb_agg(jsonb_strip_nulls(e)) from jsonb_array_elements(snapshot -> 'items') e), '[]'::jsonb)) $$;

create or replace function public.create_invoice_for_payment() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.invoices (library_id, payment_id, member_id, invoice_date, total, data_snapshot, created_by)
  values (new.library_id, new.id, new.member_id, new.paid_at, new.amount,
    public.strip_invoice_items(public.build_invoice_snapshot(new)), new.collected_by)
  on conflict (payment_id) do nothing; -- one payment = one invoice
  return new;
end $$;

update public.invoices set data_snapshot = public.strip_invoice_items(data_snapshot), updated_at = now()
where data_snapshot -> 'items' is not null and (data_snapshot -> 'items')::text ~ 'null';

revoke execute on function public.strip_invoice_items(jsonb) from anon, public;
revoke execute on function public.create_invoice_for_payment() from anon, public, authenticated;
