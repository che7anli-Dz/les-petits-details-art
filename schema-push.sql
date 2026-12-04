-- Les Petits Détails de l'Art — push sender support (3000 DZD tier).
-- Run once in the Supabase dashboard SQL Editor (project chosrqzpuczmirrxmnkf),
-- after schema.sql + schema-orders.sql. All statements are IF NOT EXISTS /
-- CREATE OR REPLACE, so re-running is safe.
--
-- What this adds:
--   lpd_push_log            — one row per order: dedupe claim + send counts.
--   lpd_claim_push(uuid)    — atomic "first caller wins" claim for an order.
--   lpd_notify_new_order()  — trigger fn: POSTs the new order id to the
--                             Edge Function send-order-push (pg_net, async).
--   trigger on lpd_orders   — AFTER INSERT fires the function call.
-- The trigger NEVER fails the order insert: any push error is swallowed.
-- The site also calls the function directly after lpd_create_order as a
-- fallback; the claim makes double delivery impossible.

create extension if not exists pg_net with schema extensions;

create table if not exists public.lpd_push_log (
  order_id uuid primary key references public.lpd_orders(id) on delete cascade,
  claimed_at timestamptz not null default now(),
  sent integer not null default 0,
  failed integer not null default 0,
  done_at timestamptz
);

-- First caller for an order wins (webhook trigger vs page fallback).
create or replace function public.lpd_claim_push(p_order_id uuid)
returns boolean language plpgsql security definer as $$
begin
  insert into public.lpd_push_log(order_id) values (p_order_id);
  return true;
exception when unique_violation then
  return false;
end;
$$;

create or replace function public.lpd_notify_new_order()
returns trigger language plpgsql as $$
declare
  v_url text := 'https://chosrqzpuczmirrxmnkf.supabase.co/functions/v1/send-order-push';
  -- Publishable key (public by design — also embedded in the site JS).
  v_key text := 'sb_publishable__e-8by0NKHyY-mnRowNtqg_zRr8Fq_q';
begin
  perform net.http_post(
    url := v_url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_key
    ),
    body := jsonb_build_object('order_id', NEW.id, 'source', 'db-trigger'),
    timeout_milliseconds := 30000
  );
  return NEW;
exception when others then
  -- Push must never break order saving.
  return NEW;
end;
$$;

drop trigger if exists lpd_orders_push_trigger on public.lpd_orders;
create trigger lpd_orders_push_trigger
  after insert on public.lpd_orders
  for each row execute function public.lpd_notify_new_order();
