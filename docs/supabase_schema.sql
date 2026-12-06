-- Dead Zone: схема онлайна для Supabase (бесплатный план).
-- Выполнить один раз: Supabase → SQL Editor → New query → вставить всё → Run.
-- Потом выполнить docs/supabase_friends.sql (друзья, уровень, «в сети»).

-- ID игрока: число по порядку, начиная с 100000
create sequence if not exists public.player_id_seq start 100000;

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  player_id bigint not null unique default nextval('public.player_id_seq'),
  nickname text not null,
  created_at timestamptz not null default now(),
  constraint nickname_format check (
    char_length(nickname) between 3 and 16 and nickname ~ '^[A-Za-z0-9_]+$'
  )
);

-- Ник уникален без учёта регистра (Вася и ВАСЯ — один ник)
create unique index if not exists profiles_nickname_lower on public.profiles (lower(nickname));

alter table public.profiles enable row level security;

drop policy if exists "profiles: читать всем" on public.profiles;
create policy "profiles: читать всем" on public.profiles
  for select using (true);

drop policy if exists "profiles: создать свой" on public.profiles;
create policy "profiles: создать свой" on public.profiles
  for insert to authenticated with check (auth.uid() = id);

drop policy if exists "profiles: менять свой" on public.profiles;
create policy "profiles: менять свой" on public.profiles
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

-- Клиент может писать только ник (ID выдаёт сервер, подменить нельзя)
revoke insert, update on public.profiles from anon, authenticated;
grant select on public.profiles to anon, authenticated;
grant insert (id, nickname) on public.profiles to authenticated;
grant update (nickname) on public.profiles to authenticated;
grant usage on sequence public.player_id_seq to authenticated;

-- ---------- Облачное сохранение (одно на игрока) ----------
create table if not exists public.saves (
  user_id uuid primary key references auth.users (id) on delete cascade,
  code text not null check (char_length(code) < 400000),
  coins bigint not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.saves enable row level security;
drop policy if exists "saves: только свои" on public.saves;
create policy "saves: только свои" on public.saves
  for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
revoke all on public.saves from anon;
grant select, insert, update on public.saves to authenticated;

-- ---------- Отчёты о сбоях (писать может любой, читать — только вы в панели Supabase) ----------
create table if not exists public.crash_reports (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  version text,
  platform text,
  device text,
  gpu text,
  errors text check (char_length(errors) < 20000),
  log_tail text check (char_length(log_tail) < 20000)
);
alter table public.crash_reports enable row level security;
drop policy if exists "crash_reports: только отправка" on public.crash_reports;
create policy "crash_reports: только отправка" on public.crash_reports
  for insert to anon, authenticated with check (true);
revoke all on public.crash_reports from anon, authenticated;
grant insert (version, platform, device, gpu, errors, log_tail) on public.crash_reports to anon, authenticated;
