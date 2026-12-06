-- Dead Zone: друзья, уровень игрока, «в сети», ник только латиницей.
-- Запустить в Supabase → SQL Editor ПОСЛЕ docs/supabase_schema.sql (можно повторно — ничего не сломает).

-- ---------- Профиль: уровень, время активности, комната ----------
alter table public.profiles add column if not exists level int not null default 1;
alter table public.profiles add column if not exists last_seen timestamptz not null default now();
alter table public.profiles add column if not exists room_code text;

alter table public.profiles drop constraint if exists profiles_level_range;
alter table public.profiles add constraint profiles_level_range check (level between 1 and 1000);
alter table public.profiles drop constraint if exists profiles_room_code_len;
alter table public.profiles add constraint profiles_room_code_len
  check (room_code is null or char_length(room_code) <= 8);

-- Ник — только латиница, цифры и _ (старые ники с кириллицей остаются, игра попросит сменить)
alter table public.profiles drop constraint if exists nickname_format;
alter table public.profiles add constraint nickname_format check (
  char_length(nickname) between 3 and 16 and nickname ~ '^[A-Za-z0-9_]+$'
) not valid;

-- Любое изменение своего профиля = «я в сети»
create or replace function public.profiles_touch() returns trigger
language plpgsql as $$
begin
  new.last_seen := now();
  return new;
end $$;
drop trigger if exists profiles_touch on public.profiles;
create trigger profiles_touch before update on public.profiles
  for each row execute function public.profiles_touch();

-- Всем видны только ник, ID и уровень; время активности и комната — только друзьям (через get_friends)
revoke select on public.profiles from anon, authenticated;
grant select (id, player_id, nickname, level) on public.profiles to anon, authenticated;
revoke update on public.profiles from authenticated;
grant update (nickname, level, room_code) on public.profiles to authenticated;

-- ---------- Друзья ----------
create table if not exists public.friendships (
  requester uuid not null references public.profiles (id) on delete cascade,
  addressee uuid not null references public.profiles (id) on delete cascade,
  accepted boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (requester, addressee),
  constraint friendships_not_self check (requester <> addressee)
);
alter table public.friendships enable row level security;
-- Напрямую таблицу клиенты не трогают — только функции ниже
revoke all on public.friendships from anon, authenticated;

-- Заявка в друзья по ID игрока. Ответ: sent | accepted | already | not_found | self | limit | auth
create or replace function public.add_friend(target bigint) returns text
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  other uuid;
begin
  if me is null then return 'auth'; end if;
  select id into other from profiles where player_id = target;
  if other is null then return 'not_found'; end if;
  if other = me then return 'self'; end if;
  if exists (select 1 from friendships where requester = other and addressee = me) then
    update friendships set accepted = true where requester = other and addressee = me;
    return 'accepted';
  end if;
  if exists (select 1 from friendships where requester = me and addressee = other) then
    return 'already';
  end if;
  if (select count(*) from friendships where requester = me or addressee = me) >= 200 then
    return 'limit';
  end if;
  insert into friendships (requester, addressee) values (me, other);
  return 'sent';
end $$;

-- Принять заявку от игрока target
create or replace function public.accept_friend(target bigint) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  other uuid;
begin
  select id into other from profiles where player_id = target;
  update friendships set accepted = true where requester = other and addressee = auth.uid();
  return found;
end $$;

-- Удалить из друзей / отклонить / отменить заявку
create or replace function public.remove_friend(target bigint) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  other uuid;
begin
  select id into other from profiles where player_id = target;
  delete from friendships
    where (requester = auth.uid() and addressee = other) or (requester = other and addressee = auth.uid());
  return found;
end $$;

-- Список: друзья и заявки. online — был активен 3 минуты; room_code — только у друзей в сети
create or replace function public.get_friends()
returns table (player_id bigint, nickname text, level int, online boolean, room_code text,
  accepted boolean, incoming boolean)
language sql stable security definer set search_path = public as $$
  select p.player_id, p.nickname, p.level,
    p.last_seen > now() - interval '3 minutes',
    case when f.accepted and p.last_seen > now() - interval '3 minutes' then p.room_code end,
    f.accepted,
    f.addressee = auth.uid()
  from friendships f
  join profiles p on p.id = case when f.requester = auth.uid() then f.addressee else f.requester end
  where auth.uid() in (f.requester, f.addressee)
  order by f.accepted, p.last_seen desc
  limit 200;
$$;

revoke all on function public.add_friend(bigint) from public, anon;
revoke all on function public.accept_friend(bigint) from public, anon;
revoke all on function public.remove_friend(bigint) from public, anon;
revoke all on function public.get_friends() from public, anon;
grant execute on function public.add_friend(bigint) to authenticated;
grant execute on function public.accept_friend(bigint) to authenticated;
grant execute on function public.remove_friend(bigint) to authenticated;
grant execute on function public.get_friends() to authenticated;
