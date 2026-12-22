-- Çınar Çalışıyor: Supabase şeması
-- Supabase > SQL Editor > New query > bu dosyayı yapıştır > Run

-- 1) Aile verisi: iki belge (core: plan/puan/takvim, lib: kitaplar/özetler)
create table if not exists public.family_state (
  user_id    uuid        not null default auth.uid() references auth.users(id) on delete cascade,
  doc        text        not null check (doc in ('core','lib')),
  data       jsonb       not null,
  rev        bigint      not null default 1,
  updated_at timestamptz not null default now(),
  primary key (user_id, doc)
);

alter table public.family_state enable row level security;

drop policy if exists "aile okur" on public.family_state;
drop policy if exists "aile ekler" on public.family_state;
drop policy if exists "aile günceller" on public.family_state;
drop policy if exists "aile siler" on public.family_state;
create policy "aile okur"      on public.family_state for select using (auth.uid() = user_id);
create policy "aile ekler"     on public.family_state for insert with check (auth.uid() = user_id);
create policy "aile günceller" on public.family_state for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "aile siler"     on public.family_state for delete using (auth.uid() = user_id);

-- 2) Kitap sayfası fotoğrafları (özel bucket, her aile kendi klasörü)
insert into storage.buckets (id, name, public) values ('pages', 'pages', false)
on conflict (id) do nothing;

drop policy if exists "sayfa okur" on storage.objects;
drop policy if exists "sayfa yükler" on storage.objects;
drop policy if exists "sayfa günceller" on storage.objects;
create policy "sayfa okur" on storage.objects for select
  using (bucket_id = 'pages' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "sayfa yükler" on storage.objects for insert
  with check (bucket_id = 'pages' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "sayfa günceller" on storage.objects for update
  using (bucket_id = 'pages' and (storage.foldername(name))[1] = auth.uid()::text);

-- 3) Classroom köprüsü: Çınar'ın Apps Script'i buraya gönderir
create table if not exists public.bridge_keys (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  secret  text not null unique check (length(secret) >= 32)
);
alter table public.bridge_keys enable row level security;
drop policy if exists "anahtar okur" on public.bridge_keys;
drop policy if exists "anahtar ekler" on public.bridge_keys;
create policy "anahtar okur"  on public.bridge_keys for select using (auth.uid() = user_id);
create policy "anahtar ekler" on public.bridge_keys for insert with check (auth.uid() = user_id);

create table if not exists public.classroom_inbox (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  data       jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.classroom_inbox enable row level security;
drop policy if exists "kutu okur" on public.classroom_inbox;
create policy "kutu okur" on public.classroom_inbox for select using (auth.uid() = user_id);

create or replace function public.push_classroom(p_secret text, p_data jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  select user_id into u from public.bridge_keys where secret = p_secret;
  if u is null then raise exception 'yetkisiz'; end if;
  insert into public.classroom_inbox (user_id, data, updated_at) values (u, p_data, now())
  on conflict (user_id) do update set data = excluded.data, updated_at = now();
  return 'ok';
end $$;
revoke all on function public.push_classroom(text, jsonb) from public;
grant execute on function public.push_classroom(text, jsonb) to anon, authenticated;

-- 4) Erişim izinleri ("Grant API access" kapalı olsa da çalışsın diye)
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.family_state to authenticated;
grant select, insert on public.bridge_keys to authenticated;
grant select on public.classroom_inbox to authenticated;
