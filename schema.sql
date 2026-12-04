-- Les Petits Détails de l'Art — INDEPENDENT owner-mode backend.
-- lpd_* tables/RPCs + lpd-photos bucket. Edits here NEVER touch other sites.
-- Run once in the Supabase dashboard SQL Editor (project chosrqzpuczmirrxmnkf).
create extension if not exists pgcrypto;

create table if not exists public.lpd_dishes (
  id text primary key,
  cat text not null,
  fr text not null,
  ar text not null default '',
  ingredients text not null default '',
  desc_fr text not null default '',
  price integer,
  img text not null default '',
  imgs jsonb not null default '[]'::jsonb,
  sort integer not null default 0,
  active boolean not null default true,
  min_qty integer not null default 1
);
create table if not exists public.lpd_cats (
  id text primary key,
  fr text not null,
  ar text not null default '',
  sort integer not null default 0
);
create table if not exists public.lpd_settings (
  id integer primary key,
  shop_name text not null default 'Les Petits Détails de l'Art',
  instagram text not null default 'lespetitsdetailsart',
  rules_fr text not null default '',
  rules_ar text not null default ''
);
create table if not exists public.lpd_owner_codes (
  project text primary key,
  code_hash text not null
);

alter table public.lpd_dishes enable row level security;
alter table public.lpd_cats enable row level security;
alter table public.lpd_settings enable row level security;
alter table public.lpd_owner_codes enable row level security;

drop policy if exists "lpd dishes public read" on public.lpd_dishes;
create policy "lpd dishes public read" on public.lpd_dishes
  for select to anon, authenticated using (true);
drop policy if exists "lpd cats public read" on public.lpd_cats;
create policy "lpd cats public read" on public.lpd_cats
  for select to anon, authenticated using (true);
drop policy if exists "lpd settings public read" on public.lpd_settings;
create policy "lpd settings public read" on public.lpd_settings
  for select to anon, authenticated using (true);

grant select on public.lpd_dishes to anon, authenticated;
grant select on public.lpd_cats to anon, authenticated;
grant select on public.lpd_settings to anon, authenticated;

create or replace function public.lpd_check_code(p_project text, p_code text)
returns boolean language sql security definer as $$
  select exists (
    select 1 from public.lpd_owner_codes
    where project = lower(trim(p_project))
      and code_hash = encode(digest(p_code, 'sha256'), 'hex')
  );
$$;

create or replace function public.lpd_upsert_dish(p_project text, p_code text, p_dish jsonb)
returns void language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty)
  values (
    p_dish->>'id', p_dish->>'cat', p_dish->>'fr', coalesce(p_dish->>'ar',''),
    coalesce(p_dish->>'ingredients',''), coalesce(p_dish->>'desc_fr',''), (p_dish->>'price')::integer,
    coalesce(p_dish->>'img',''),
    case when jsonb_typeof(p_dish->'imgs') = 'array' then p_dish->'imgs' else '[]'::jsonb end,
    coalesce((p_dish->>'sort')::integer, 0),
    coalesce((p_dish->>'active')::boolean, true),
    coalesce((p_dish->>'min_qty')::integer, 1)
  )
  on conflict (id) do update set
    cat = excluded.cat, fr = excluded.fr, ar = excluded.ar,
    ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price,
    img = excluded.img,
    imgs = case when jsonb_typeof(p_dish->'imgs') = 'array' then excluded.imgs else public.lpd_dishes.imgs end,
    sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
end;
$$;

create or replace function public.lpd_upsert_dish_v2(p_project text, p_code text, p_dish jsonb)
returns void language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty)
  values (
    p_dish->>'id', p_dish->>'cat', p_dish->>'fr', coalesce(p_dish->>'ar',''),
    coalesce(p_dish->>'ingredients',''), coalesce(p_dish->>'desc_fr',''), (p_dish->>'price')::integer,
    coalesce(p_dish->>'img',''),
    case when jsonb_typeof(p_dish->'imgs') = 'array' then p_dish->'imgs' else '[]'::jsonb end,
    coalesce((p_dish->>'sort')::integer, 0),
    coalesce((p_dish->>'active')::boolean, true),
    coalesce((p_dish->>'min_qty')::integer, 1)
  )
  on conflict (id) do update set
    cat = excluded.cat, fr = excluded.fr, ar = excluded.ar,
    ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price,
    img = excluded.img,
    imgs = excluded.imgs,
    sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
end;
$$;

create or replace function public.lpd_delete_dish(p_project text, p_code text, p_id text)
returns void language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  delete from public.lpd_dishes where id = p_id;
end;
$$;

create or replace function public.lpd_upsert_settings(p_project text, p_code text, p_settings jsonb)
returns void language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  insert into public.lpd_settings (id, shop_name, instagram, rules_fr, rules_ar)
  values (1, p_settings->>'shop_name', p_settings->>'instagram',
          coalesce(p_settings->>'rules_fr',''), coalesce(p_settings->>'rules_ar',''))
  on conflict (id) do update set
    shop_name = excluded.shop_name, instagram = excluded.instagram,
    rules_fr = excluded.rules_fr, rules_ar = excluded.rules_ar;
end;
$$;

create or replace function public.lpd_upsert_cat(p_project text, p_code text, p_cat jsonb)
returns void language plpgsql security definer as $$
begin
  if not public.lpd_check_code(p_project, p_code) then
    raise exception 'bad code';
  end if;
  insert into public.lpd_cats (id, fr, ar, sort)
  values (p_cat->>'id', p_cat->>'fr', coalesce(p_cat->>'ar',''),
          coalesce((p_cat->>'sort')::integer, 0))
  on conflict (id) do update set
    fr = excluded.fr, ar = excluded.ar, sort = excluded.sort;
end;
$$;

grant execute on function public.lpd_check_code(text, text) to anon, authenticated;
grant execute on function public.lpd_upsert_dish(text, text, jsonb) to anon, authenticated;
grant execute on function public.lpd_upsert_dish_v2(text, text, jsonb) to anon, authenticated;
grant execute on function public.lpd_delete_dish(text, text, text) to anon, authenticated;
grant execute on function public.lpd_upsert_settings(text, text, jsonb) to anon, authenticated;
grant execute on function public.lpd_upsert_cat(text, text, jsonb) to anon, authenticated;

do $$ begin if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'lpd_dishes') then alter publication supabase_realtime add table public.lpd_dishes; end if; end $$;
do $$ begin if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'lpd_cats') then alter publication supabase_realtime add table public.lpd_cats; end if; end $$;
do $$ begin if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'lpd_settings') then alter publication supabase_realtime add table public.lpd_settings; end if; end $$;

-- owner code: SHA-256 hash only (never the plain code)
insert into public.lpd_owner_codes (project, code_hash)
values ('lpd', '90417667df3825599cbb2b96dce74c919b3a546c9d8e9d5b6a050610799eb7c5')
on conflict (project) do update set code_hash = excluded.code_hash;

-- photo bucket lpd-photos (public read; upload allowed for anon AND
-- authenticated — the page's Supabase client can send as an authenticated
-- user when a session exists in the same browser).
insert into storage.buckets (id, name, public)
values ('lpd-photos', 'lpd-photos', true)
on conflict (id) do nothing;
drop policy if exists "lpd photos public read" on storage.objects;
create policy "lpd photos public read" on storage.objects
  for select using (bucket_id = 'lpd-photos');
drop policy if exists "lpd photos upload anon" on storage.objects;
create policy "lpd photos upload anon" on storage.objects
  for insert to anon with check (bucket_id = 'lpd-photos');
drop policy if exists "lpd photos upload auth" on storage.objects;
create policy "lpd photos upload auth" on storage.objects
  for insert to authenticated with check (bucket_id = 'lpd-photos');

-- seed below (from menu-data.json — same source as the page) --
insert into public.lpd_cats (id, fr, ar, sort) values ('cahiers', 'Cahiers & carnets', 'دفاتر وكارنيات', 1) on conflict (id) do update set fr = excluded.fr, ar = excluded.ar, sort = excluded.sort;
insert into public.lpd_cats (id, fr, ar, sort) values ('cartes', 'Cartes', 'كروت وبطاقات', 2) on conflict (id) do update set fr = excluded.fr, ar = excluded.ar, sort = excluded.sort;
insert into public.lpd_cats (id, fr, ar, sort) values ('stickers', 'Stickers & étiquettes', 'ستيكرز وملصقات', 3) on conflict (id) do update set fr = excluded.fr, ar = excluded.ar, sort = excluded.sort;
insert into public.lpd_cats (id, fr, ar, sort) values ('mariage', 'Mariage & événements', 'توزيعات ومناسبات', 4) on conflict (id) do update set fr = excluded.fr, ar = excluded.ar, sort = excluded.sort;
insert into public.lpd_cats (id, fr, ar, sort) values ('enfants', 'Pour les enfants', 'للأطفال', 5) on conflict (id) do update set fr = excluded.fr, ar = excluded.ar, sort = excluded.sort;
insert into public.lpd_cats (id, fr, ar, sort) values ('business', 'Pour les projets & salons', 'للمشاريع والصالونات', 6) on conflict (id) do update set fr = excluded.fr, ar = excluded.ar, sort = excluded.sort;
insert into public.lpd_cats (id, fr, ar, sort) values ('services', 'Services numériques', 'خدمات رقمية', 7) on conflict (id) do update set fr = excluded.fr, ar = excluded.ar, sort = excluded.sort;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('book-nails', 'cahiers', 'Book Nails', 'Book Nails', 'دفتر طلبات وحجوزات لصالونات الأظافر — Dream • Design • Shine', 'Carnet de rendez-vous et de commandes pour salons d''ongles — Dream • Design • Shine', null, '', '[]'::jsonb, 1, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('daily-copybook', 'cahiers', 'Cahiers de l''enseignante — Daily & Grading Copybook', 'دفاتر المعلمة — Daily & Grading Copybook', 'تصميم خاص باسم المعلمة ومدرستها', 'Design personnalisé au nom de l''enseignante et de son école', null, '', '[]'::jsonb, 2, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('carnet-commande', 'cahiers', 'Carnet de commande', 'Carnet de commande', 'دفتر طلبات بتصميم حسب الطلب', 'Carnet de commandes au design personnalisé', null, '', '[]'::jsonb, 3, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('carnet-rdv', 'cahiers', 'Carnet de rendez-vous', 'Carnet de rendez-vous', 'دفتر مواعيد لصالونك أو مشروعك', 'Carnet de rendez-vous pour ton salon ou ton projet', null, '', '[]'::jsonb, 4, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('catalogue-sheymss', 'cahiers', 'Catalogue SHEYMSS', 'Catalogue SHEYMSS', 'كاتالوغ منتجات بتصميم حسب الطلب', 'Catalogue produits au design personnalisé', null, '', '[]'::jsonb, 5, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('cahier-journal', 'cahiers', 'Cahier journal', 'Cahier journal', 'دفتر يوميات المعلمة بتصميم خاص', 'Cahier journal de l''enseignante, design personnalisé', null, '', '[]'::jsonb, 6, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('notebook-perso', 'cahiers', 'Cahiers personnalisés (nom & photo)', 'دفاتر مخصصة بالاسم والصورة', 'غلاف باسمك وصورتك — لأي مناسبة أو هدية', 'Couverture à ton nom et ta photo — pour toute occasion ou en cadeau', null, '', '[]'::jsonb, 7, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('formation', 'cahiers', 'Cahiers de formation', 'دفاتر التكوين', 'دفاتر تكوين (تجميل، أظافر…) بتصميم خاص', 'Cahiers de formation (esthétique, ongles…) au design personnalisé', null, '', '[]'::jsonb, 8, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('certificats', 'cartes', 'Certificats', 'شهادات — Certificats', 'شهادات تقدير وتشجيع بتصميم أنيق', 'Certificats de mérite et d''encouragement au design élégant', null, '', '[]'::jsonb, 9, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('tarifs', 'cartes', 'Affiches tarifs', 'لوحات الأسعار — Tarifs', 'لوحة أسعار صالونك أو مشروعك بتصميم خاص', 'Affiche des tarifs de ton salon ou projet, design personnalisé', null, '', '[]'::jsonb, 10, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('enveloppes', 'cartes', 'Enveloppes personnalisées', 'أظرفة مخصصة', 'أظرفة باسم مشروعك وشعارك', 'Enveloppes au nom et logo de ton projet', null, '', '[]'::jsonb, 11, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('stickers-ronds', 'stickers', 'Stickers ronds personnalisés', 'ستيكرز دائرية مخصصة', 'ستيكرز دائرية بشعارك أو تصميمك', 'Stickers ronds avec ton logo ou ton design', null, '', '[]'::jsonb, 12, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('etiquettes-epices', 'stickers', 'Étiquettes épices', 'ملصقات التوابل', 'ملصقات برطمانات التوابل — كمون، قرفة، بابريكا…', 'Étiquettes pour bocaux d''épices — cumin, cannelle, paprika…', null, '', '[]'::jsonb, 13, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('stickers-qr', 'stickers', 'Stickers & tags QR', 'ستيكرز وتاغات QR', 'ستيكرز وتاغات بكود QR تاعك', 'Stickers et tags avec ton QR code', null, '', '[]'::jsonb, 14, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('touzibat-mariage', 'mariage', 'Faveurs de mariage', 'توزيعات العرس', 'علب دراجي، أكياس وتاغات باسم العروسين وتاريخ العرس', 'Boîtes de dragées, pochettes et tags aux noms des mariés et à la date', null, '', '[]'::jsonb, 15, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('hammam', 'mariage', 'Livret hammam personnalisé', 'دفتر الحمام — حمام نسرين', 'دفتر حمام العروس باسمها وتصميم خاص', 'Livret hammam de la mariée à son nom, design personnalisé', null, '', '[]'::jsonb, 16, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('album-bebe', 'enfants', 'Album anniversaire bébé', 'ألبوم عيد ميلاد الطفل', 'ألبوم أول عيد ميلاد بصور وذكرى الطفل', 'Album du premier anniversaire avec photos et souvenirs de bébé', null, '', '[]'::jsonb, 17, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('cartes-metiers', 'enfants', 'Cartes éducatives enfants', 'بطاقات تعليمية للأطفال', 'بطاقات المهن والملابس لتعليم الصغار', 'Cartes des métiers et des vêtements pour apprendre en s''amusant', null, '', '[]'::jsonb, 18, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('cartes-visite', 'business', 'Cartes de visite', 'كروت فيزيت', 'كارت فيزيت لمشروعك أو صالونك', 'Carte de visite pour ton projet ou ton salon', null, '', '[]'::jsonb, 19, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('cartes-fidelite', 'business', 'Cartes de fidélité', 'كروت فيديليتي', 'كارت وفاء لزبوناتك مع كود QR', 'Carte de fidélité pour tes clientes, avec QR code', null, '', '[]'::jsonb, 20, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('cartes-promo', 'business', 'Cartes promo & bons', 'بطاقات العروض والبونات', 'بطاقات تخفيضات وهدايا لزبوناتك — Jackpot، Golden Gift…', 'Cartes de réductions et cadeaux pour tes clientes — Jackpot, Golden Gift…', null, '', '[]'::jsonb, 21, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_dishes (id, cat, fr, ar, ingredients, desc_fr, price, img, imgs, sort, active, min_qty) values ('canva-pro', 'services', 'Abonnement Canva Pro EDU', 'اشتراك Canva Pro EDU', 'تفعيل سريع وضمان الخدمة — قوالب بريميوم وأدوات ذكاء اصطناعي', 'Activation rapide et service garanti — templates premium et outils IA', 500, '', '[]'::jsonb, 22, true, 1) on conflict (id) do update set cat = excluded.cat, fr = excluded.fr, ar = excluded.ar, ingredients = excluded.ingredients, desc_fr = excluded.desc_fr, price = excluded.price, sort = excluded.sort, active = excluded.active, min_qty = excluded.min_qty;
insert into public.lpd_settings (id, shop_name, instagram, rules_fr, rules_ar) values (1, 'Les Petits Détails de l'Art', 'lespetitsdetailsart', E'Commande par Instagram\nDesigns sur commande\nLivraison dans toutes les wilayas\nPaiement par virement', E'\u0627\u0644\u0637\u0644\u0628 \u0639\u0628\u0631 \u0625\u0646\u0633\u062a\u063a\u0631\u0627\u0645\n\u062a\u0635\u0627\u0645\u064a\u0645 \u062d\u0633\u0628 \u0627\u0644\u0637\u0644\u0628\n\u0627\u0644\u062a\u0648\u0635\u064a\u0644 \u0644\u0643\u0644 \u0627\u0644\u0648\u0644\u0627\u064a\u0627\u062a\n\u0627\u0644\u062f\u0641\u0639 \u0628\u0627\u0644\u062a\u062d\u0648\u064a\u0644') on conflict (id) do nothing;
