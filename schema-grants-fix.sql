-- Les Petits Détails — fix: service_role needs table privileges on the
-- premium tables (RLS is enabled; the Edge Function reads them with the
-- service_role key, which bypasses RLS but still needs GRANTs).
-- Run once in the Supabase dashboard SQL Editor (project chosrqzpuczmirrxmnkf).
grant select, insert, update, delete on public.lpd_orders to service_role;
grant select, insert, update, delete on public.lpd_push_subs to service_role;
grant select, insert, update, delete on public.lpd_push_log to service_role;
