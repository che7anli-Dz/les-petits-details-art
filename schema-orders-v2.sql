-- Les Petits Détails — lpd_create_order v2 (2026-12-04).
-- Delivery tariffs LEOPARD EXPRESS: home/stopdesk prices + delay.
-- Run once in the Supabase dashboard SQL Editor (project chosrqzpuczmirrxmnkf),
-- after schema.sql + schema-orders.sql. CREATE OR REPLACE: safe to re-run.
--
-- What changed vs v1:
--   - matches the delivery row BY WILAYA CODE first (p_order.wilaya_code);
--     name matching (wilaya_fr / wilaya_ar / legacy wilaya) is only a
--     fallback, because the tariff French names do NOT match wilayas.json
--     exactly for 8 wilayas (accents/spelling).
--   - p_order.method: 'home' (default) or 'stopdesk'; the fee is the
--     matching price. 'stopdesk' on a wilaya with no stopdesk raises
--     'no stopdesk for this wilaya' (the page disables that choice).
--   - stores method + delivery_delay on the order row (new columns).
--   - legacy rows {wilaya, price} still work (price = home price).
alter table public.lpd_orders add column if not exists method text not null default 'home';
alter table public.lpd_orders add column if not exists delivery_delay text;

create or replace function public.lpd_create_order(p_order jsonb)
returns uuid language plpgsql security definer as $$
declare
  v_items jsonb;
  v_total integer;
  v_fee integer;
  v_delay text;
  v_method text;
  v_row jsonb;
  v_id uuid;
begin
  v_items := coalesce(p_order->'items', '[]'::jsonb);
  if jsonb_typeof(v_items) <> 'array' or jsonb_array_length(v_items) = 0 then
    raise exception 'empty order';
  end if;
  if length(trim(coalesce(p_order->>'name',''))) = 0 then
    raise exception 'name required';
  end if;
  if length(trim(coalesce(p_order->>'phone',''))) = 0 then
    raise exception 'phone required';
  end if;
  v_method := coalesce(nullif(trim(coalesce(p_order->>'method','')), ''), 'home');
  if v_method not in ('home', 'stopdesk') then
    raise exception 'bad method';
  end if;
  select coalesce(sum((el->>'price')::integer * (el->>'qty')::integer), 0)
    into v_total
    from jsonb_array_elements(v_items) el
    where (el->>'price') is not null;
  if v_total = 0 then v_total := null; end if;
  select el into v_row
    from jsonb_array_elements(coalesce((select delivery from public.lpd_settings where id = 1), '[]'::jsonb)) el
    where ((p_order->>'wilaya_code') ~ '^[0-9]+$'
           and (el->>'code') ~ '^[0-9]+$'
           and (el->>'code')::int = (p_order->>'wilaya_code')::int)
       or lower(trim(coalesce(el->>'wilaya_fr',''))) = lower(trim(coalesce(p_order->>'wilaya','')))
       or lower(trim(coalesce(el->>'wilaya_ar',''))) = lower(trim(coalesce(p_order->>'wilaya','')))
       or lower(trim(coalesce(el->>'wilaya',''))) = lower(trim(coalesce(p_order->>'wilaya','')))
    limit 1;
  if v_row is not null then
    v_delay := v_row->>'delay';
    if v_method = 'stopdesk' then
      if (v_row->>'stopdesk') is null then
        raise exception 'no stopdesk for this wilaya';
      end if;
      v_fee := (v_row->>'stopdesk')::integer;
    else
      v_fee := coalesce((v_row->>'home')::integer, (v_row->>'price')::integer);
    end if;
  end if;
  insert into public.lpd_orders (name, phone, wilaya, commune, instagram, notes, items, total, delivery_fee, method, delivery_delay)
  values (
    trim(p_order->>'name'), trim(coalesce(p_order->>'phone','')),
    trim(coalesce(p_order->>'wilaya','')), trim(coalesce(p_order->>'commune','')),
    trim(coalesce(p_order->>'instagram','')), coalesce(p_order->>'notes',''),
    v_items, v_total, v_fee, v_method, v_delay
  ) returning id into v_id;
  return v_id;
end;
$$;

-- Grants (kept, idempotent): the Edge Function reads these tables.
grant select, insert, update, delete on public.lpd_orders to service_role;
grant select, insert, update, delete on public.lpd_push_subs to service_role;
grant select, insert, update, delete on public.lpd_push_log to service_role;
