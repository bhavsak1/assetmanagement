-- Fix to 5.1: the obligation form sends the whole rule on every save. Saving it unchanged recomputed next_due_date
-- from last_done_date, which put a fixed-date service completed early back one period (O5 needs the due date before it).
-- Now the date follows the rule only when a value it is worked out from has changed. Same trigger, same rights.
create or replace function private.set_obligation_next_due()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.name := btrim(new.name);
    if not exists (select 1 from public.asset a where a.tenant_id = new.tenant_id and a.id = new.asset_id and a.deleted_at is null) then
      raise exception 'asset_id: asset is deleted or not found' using errcode = '23514';
    end if;
  elsif private.obligation_rule(old) = private.obligation_rule(new) and old.last_done_date is not distinct from new.last_done_date then
    return new;
  end if;
  new.next_due_date := private.obligation_next_due(new.anchor, new.interval_count, new.interval_unit,
                                                   new.first_due_date, new.last_done_date);
  return new;
end;
$$;
