-- Les Petits Détails de l'Art — PREMIUM upgrade (3000 DZD tier).
-- Orders inbox + delivery tariffs + push subscriptions.
-- Run once in the Supabase dashboard SQL Editor (project chosrqzpuczmirrxmnkf).
-- Safe to run after schema.sql (all statements are IF NOT EXISTS / CREATE OR REPLACE).
create extension if not exists pgcrypto;

-- ---------- orders ----------
create table if not exists public.lpd_orders (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null default '',
  phone text not null default '',
  wilaya text not null default '',
  commune text not null default '',
  instagram text not null default '',
  notes text not null default '',
  items jsonb not null default '[]'::jsonb,
  total integer,
  delivery_fee integer,
  status text not null default 'new' check (status in ('new','done','cancelled','archived'))
);

-- ---------- push subscriptions (owner's devices) ----------
create table if not exists public.lpd_push_subs (
  id uuid primary key default gen_random_uuid(),
  endpoint text not null unique,
  keys jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- ---------- delivery tariffs live in settings ----------
alter table public.lpd_settings add column if not exists delivery jsonb not null default '[]'::jsonb;

alter table public.lpd_orders enable row level security;
alter table public.lpd_push_subs enable row level security;

-- public may INSERT orders (the order form); reads/updates go through
-- security-definer RPCs checked with lpd_check_code — never direct.
drop policy if exists "lpd orders insert public" on public.lpd_orders;
create policy "lpd orders insert public" on public.lpd_orders
  for insert to anon, authenticated with check (true);
drop policy if exists "lpd push subs insert public" on public.lpd_push_subs;
create policy "lpd push subs insert public" on public.lpd_push_subs
  for insert to anon, authenticated with check (true);

-- ---------- create an order (public form) ----------
-- total + delivery_fee are recomputed server-side from the items and the
-- delivery table, so a tampered total from the browser is ignored.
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


-- ---------- list orders (owner only) ----------
create or replace function public.lpd_list_orders(p_project text, p_code text)
returns setof public.lpd_orders language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  return query select * from public.lpd_orders order by created_at desc limit 200;
end;
$$;

-- ---------- change order status (owner only) ----------
create or replace function public.lpd_update_order_status(p_project text, p_code text, p_id uuid, p_status text)
returns void language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  if p_status not in ('new','done','cancelled','archived') then
    raise exception 'bad status';
  end if;
  update public.lpd_orders set status = p_status where id = p_id;
end;
$$;

-- ---------- delete an order (owner only — spam / test cleanup) ----------
create or replace function public.lpd_delete_order(p_project text, p_code text, p_id uuid)
returns void language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  delete from public.lpd_orders where id = p_id;
end;
$$;

-- ---------- save a push subscription (owner's device) ----------
create or replace function public.lpd_save_push_sub(p_sub jsonb)
returns void language plpgsql security definer as $$
begin
  insert into public.lpd_push_subs (endpoint, keys)
  values (p_sub->>'endpoint', coalesce(p_sub->'keys', '{}'::jsonb))
  on conflict (endpoint) do update set keys = excluded.keys, created_at = now();
end;
$$;

-- ---------- delivery tariffs (owner only) ----------
create or replace function public.lpd_upsert_delivery(p_project text, p_code text, p_delivery jsonb)
returns void language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  update public.lpd_settings set delivery = coalesce(p_delivery, '[]'::jsonb) where id = 1;
  if not found then
    insert into public.lpd_settings (id, shop_name, instagram, rules_fr, rules_ar, delivery)
    values (1, 'Les Petits Détails de l''Art', 'lespetitsdetailsart', '', '', coalesce(p_delivery, '[]'::jsonb));
  end if;
end;
$$;

grant execute on function public.lpd_create_order(jsonb) to anon, authenticated;
grant execute on function public.lpd_list_orders(text, text) to anon, authenticated;
grant execute on function public.lpd_update_order_status(text, text, uuid, text) to anon, authenticated;
grant execute on function public.lpd_delete_order(text, text, uuid) to anon, authenticated;
grant execute on function public.lpd_save_push_sub(jsonb) to anon, authenticated;
grant execute on function public.lpd_upsert_delivery(text, text, jsonb) to anon, authenticated;

do $$ begin if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'lpd_orders') then alter publication supabase_realtime add table public.lpd_orders; end if; end $$;

-- Fix 2026-12-04: service_role needs table privileges (RLS is on).
grant select, insert, update, delete on public.lpd_orders to service_role;
grant select, insert, update, delete on public.lpd_push_subs to service_role;
grant select, insert, update, delete on public.lpd_push_log to service_role;
