# Онлайн: настройка бесплатного сервера (Supabase)

Онлайн в Dead Zone: вход по почте (код из письма) → ник → ID игрока; игра по коду комнаты через интернет.
Сервер — **Supabase, бесплатный план** (без карты). Сама игра идёт напрямую между телефонами (WebRTC),
Supabase нужен только для входа и «знакомства» телефонов, трафик матча через него не идёт.

## 1. Проект
1. https://supabase.com → Sign up (через GitHub) → **New project**. Регион — ближайший (Frankfurt).
   Пароль базы сохрани где-нибудь — в игру он не нужен.
2. **Project Settings → API**: скопируй **Project URL** и ключ **anon public**.
3. В Godot открой `online/online_config.tres` и вставь: `supabase_url` = Project URL, `anon_key` = anon public.
   anon-ключ публичный (он в любом клиенте). Ключ **service_role** в игру не класть никогда.

## 2. Таблица профилей
**SQL Editor → New query** → вставь весь `docs/supabase_schema.sql` → **Run**. Должно быть «Success».

## 3. Письмо с кодом
1. **Authentication → Sign In / Providers → Email**: Email включён, **Confirm email** — включено.
2. **Authentication → Emails → Templates → Magic Link** — замени текст письма, чтобы в нём был код:
   - Subject: `Код входа Dead Zone: {{ .Token }}`
   - Body: `<h2>Dead Zone</h2><p>Твой код: <b style="font-size:28px">{{ .Token }}</b></p><p>Код действует 1 час.</p>`
   Так же поправь шаблон **Confirm signup** (первое письмо новому игроку приходит по нему).
3. Длина кода — 6 цифр (Authentication → Providers → Email → Email OTP Length = 6).

### Почта без лимитов (важно для релиза)
Встроенная почта Supabase — только для проверки: **2–4 письма в час на весь проект**.
Для игроков подключи бесплатный SMTP, например **Brevo** (300 писем/день бесплатно):
1. brevo.com → регистрация → **SMTP & API → SMTP**: сервер `smtp-relay.brevo.com`, порт `587`, логин и SMTP-ключ.
2. Добавь и подтверди адрес отправителя (Senders) — можно свою Gmail.
3. Supabase → **Authentication → Emails → SMTP Settings** → Enable custom SMTP → вставь данные Brevo.
4. **Authentication → Rate Limits** — подними лимит писем (например, 100 в час).

## 4. Realtime (комнаты)
Ничего делать не нужно: публичные Broadcast-каналы включены по умолчанию.
Если в **Realtime → Settings** включено «Allow public access» = off — включи обратно.

## 5. Если не соединяется (мобильный интернет)
Прямое соединение (STUN) проходит в большинстве Wi-Fi сетей. Некоторые мобильные операторы его режут —
нужен TURN-ретранслятор. Бесплатный вариант: **metered.ca → Open Relay / TURN Server, Free plan**
(до 20–50 ГБ/мес). В кабинете возьми адреса `turn:` и логин/пароль и впиши в `online/online_config.tres`:
`turn_urls`, `turn_username`, `turn_credential`.

## Ограничения бесплатного плана
- Проект **засыпает после 7 дней без запросов** — первый вход после паузы разбудит его в панели Supabase
  (Restore project). Пока игроки заходят, он не спит.
- 50 000 активных пользователей в месяц, 200 одновременных соединений Realtime (знакомство идёт секунды,
  потом канал закрывается).

## Проверка
`godot --headless --path . tools/validate/online_test.tscn` — плагин WebRTC, коды, ники, разбор сообщений.
В игре: убежище → «ПО СЕТИ» → вкладка **ОНЛАЙН** → почта → код из письма → ник → видно ID.
На втором телефоне: тот же путь → «ВОЙТИ ПО КОДУ» с кодом с первого телефона.
