// Les Petits Détails de l'Art — send-order-push (Supabase Edge Function).
//
// Sends a Web Push notification to the owner's registered devices whenever
// a new order arrives. Triggered by:
//   1. the DB trigger lpd_orders_push_trigger (primary — pg_net http_post), or
//   2. the site itself calling functions.invoke after lpd_create_order (fallback).
// Both paths are safe to fire for the same order: lpd_claim_push() lets only
// the first caller send, the second gets {"status":"already_sent"}.
//
// Secrets (set in the dashboard / `supabase secrets set` — NEVER in the repo):
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY,
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT (mailto:...).
// Deploy: supabase functions deploy send-order-push
// Invoke: POST https://<ref>.supabase.co/functions/v1/send-order-push
//         { "order_id": "<uuid>", "source": "db-trigger" | "page" }
//         or a Supabase Database Webhook payload { type, table, record: { id } }.

import webPush from "npm:web-push@3.6.7";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
// Service key: prefer the custom secret LPD_SERVICE_KEY (dashboard refuses
// custom names starting with SUPABASE_), fall back to the platform default.
const SERVICE_KEY =
  Deno.env.get("LPD_SERVICE_KEY") ??
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
  "";
const VAPID_PUBLIC = Deno.env.get("VAPID_PUBLIC_KEY") ?? "";
const VAPID_PRIVATE = Deno.env.get("VAPID_PRIVATE_KEY") ?? "";
const VAPID_SUBJECT =
  Deno.env.get("VAPID_SUBJECT") ?? "mailto:blhdydasmayl@gmail.com";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", ...CORS },
  });
}

function rest(path: string, init?: RequestInit): Promise<Response> {
  return fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
      ...(init?.headers ?? {}),
    },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS });
  }
  if (req.method === "GET") {
    return json({ ok: true, function: "send-order-push" });
  }
  if (req.method !== "POST") {
    return json({ error: "method not allowed" }, 405);
  }

  let body: Record<string, unknown> = {};
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad json" }, 400);
  }
  const record = body.record as Record<string, unknown> | undefined;
  const orderId =
    (body.order_id as string | undefined) ??
    (record?.id as string | undefined);
  if (!orderId) return json({ error: "missing order_id" }, 400);
  if (!SUPABASE_URL || !SERVICE_KEY || !VAPID_PUBLIC || !VAPID_PRIVATE) {
    return json({ error: "server misconfigured: missing env" }, 500);
  }

  // 1. Claim (dedupe): only the first caller for this order sends.
  const claimRes = await rest("rpc/lpd_claim_push", {
    method: "POST",
    body: JSON.stringify({ p_order_id: orderId }),
  });
  if (!claimRes.ok) {
    return json(
      { error: "claim failed", detail: (await claimRes.text()).slice(0, 300) },
      502,
    );
  }
  const claimed: unknown = await claimRes.json();
  if (claimed !== true) {
    return json({ status: "already_sent", order_id: orderId });
  }

  // 2. Order row (for the notification text).
  const ordRes = await rest(
    `lpd_orders?id=eq.${encodeURIComponent(orderId)}&select=id,name,phone,wilaya,commune,instagram,items,total,delivery_fee,status,created_at`,
  );
  if (!ordRes.ok) {
    return json(
      {
        error: "order fetch failed",
        status: ordRes.status,
        detail: (await ordRes.text()).slice(0, 300),
      },
      502,
    );
  }
  const orders = (await ordRes.json()) as Record<string, unknown>[];
  const order = orders?.[0];
  if (!order) return json({ error: "order not found", order_id: orderId }, 404);

  // 3. Owner's push subscriptions.
  const subsRes = await rest("lpd_push_subs?select=endpoint,keys");
  if (!subsRes.ok) return json({ error: "subs fetch failed" }, 502);
  const subs = (await subsRes.json()) as {
    endpoint: string;
    keys: Record<string, string>;
  }[];

  // 4. Send to every subscription (8s cap each).
  webPush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC, VAPID_PRIVATE);
  const items = Array.isArray(order.items) ? order.items : [];
  const total =
    typeof order.total === "number" ? `${order.total} دج` : "";
  const text =
    `طلبية جديدة من ${order.name ?? "زبونة"}` +
    (order.wilaya ? ` (${order.wilaya})` : "") +
    (items.length ? ` — ${items.length} منتج` : "") +
    (total ? ` — المجموع ${total}` : "") +
    " — افتحي صندوق الطلبات.";
  const payload = JSON.stringify({
    title: "طلبية جديدة — Les Petits Détails",
    body: text,
    tag: "lpd-order",
    url: "./",
  });

  const results = await Promise.allSettled(
    subs.map(async (sub) => {
      try {
        await Promise.race([
          webPush.sendNotification(
            { endpoint: sub.endpoint, keys: sub.keys },
            payload,
            { TTL: 86400, urgency: "high" },
          ),
          new Promise((_res, rej) =>
            setTimeout(() => rej(new Error("push timeout")), 8000)
          ),
        ]);
        return "sent";
      } catch (e) {
        const code = (e as { statusCode?: number })?.statusCode;
        if (code === 404 || code === 410) {
          // Dead subscription (app uninstalled): drop it.
          await rest(
            `lpd_push_subs?endpoint=eq.${encodeURIComponent(sub.endpoint)}`,
            { method: "DELETE" },
          );
          return "expired";
        }
        return `failed:${(e as Error)?.message ?? "unknown"}`;
      }
    }),
  );
  const sent = results.filter(
    (r) => r.status === "fulfilled" && r.value === "sent",
  ).length;
  const expired = results.filter(
    (r) => r.status === "fulfilled" && r.value === "expired",
  ).length;
  const failed = results.length - sent - expired;

  await rest(`lpd_push_log?order_id=eq.${encodeURIComponent(orderId)}`, {
    method: "PATCH",
    body: JSON.stringify({
      sent,
      failed,
      done_at: new Date().toISOString(),
    }),
  });

  return json({
    status: "sent",
    order_id: orderId,
    subs: subs.length,
    sent,
    expired,
    failed,
  });
});
