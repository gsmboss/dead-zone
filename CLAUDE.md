# Dead Zone — мобильный зомби-FPS на Godot

## Цель
Мобильный FPS в стиле Dead Trigger 2 для Google Play. Студия: SalamanderLab.
Цикл игры: убежище (3D-хаб) → миссия → монеты → покупка и улучшение оружия → следующая миссия.

## Окружение (критично, не нарушать)
- Godot 4.7.2 stable, только GDScript.
- Разработка на macOS, MacBook Pro с Intel Iris Graphics 6100. Эта видеокарта НЕ поддерживает
  RenderingDevice (Vulkan/Metal падают с "Placement heap type is not supported").
- В project.godot обязательно и не менять:
  - renderer/rendering_method="gl_compatibility" (редактор и ПК)
  - textures/vram_compression/compress_with_gpu=false (иначе импорт текстур крашит редактор)
- renderer/rendering_method.mobile в project.godot не добавлять: "mobile" (Android) — значение
  по умолчанию, Godot его не сохраняет.
- Ничего, что требует RenderingDevice в редакторе: GPU-сжатие, compute shaders, SDFGI, VoxelGI.
- Работа в облаке (Claude Code on the web): Godot недоступен. Проверяй код особенно тщательно
  (типы, имена нод, пути ресурсов, uid в .tscn/.tres). В конце каждой задачи давай чек-лист
  проверки в редакторе. Ошибки из Godot я присылаю текстом.
- Локально (если когда-то будет CLI на Маке): Godot находится через
  mdfind "kMDItemCFBundleIdentifier == 'org.godotengine.godot'", проверка:
  "$GODOT" --headless --path . --import и "$GODOT" --headless --path . --quit-after 300.
- Цель: Android, альбомная ориентация, тач-управление, слабые телефоны (30–60 FPS).

## Архитектура (уже сделано)
Автозагрузки:
- InputSetup — autoload/input_setup.gd: действия move_*, jump, fire (F/Ctrl), reload (R),
  switch_weapon (Q), interact (E), aim (Z / правая кнопка мыши).
- Impacts — weapons/impacts.gd (class_name ImpactPool): пул CPUParticles3D искр попаданий и пул пятен
  крови spawn_blood() (Blood_1..3, контейнер внутри текущей сцены).
- GameState — autoload/game_state.gd: монеты, купленное оружие, улучшения (damage/magazine/reload),
  рекорды, звёзды и число побед миссий (уровень миссии → сложность x1.15/победу, награда x1.1),
  улучшения игрока (health/armor, player/player_stats.tres), ежедневная награда (серия до 7 дней)
  и задания (quests/quest_pool.tres, report_event(&"kill"...)), selected_mission, start_mission(),
  сохранение в user://save.json (атомарно через .tmp), F9 = +1000 монет в debug-сборке.
  Каталог: res://weapons/data/weapon_catalog.tres.
- Settings — autoload/settings.gd: user://settings.cfg (чувствительность, инверсия Y, автоогонь,
  громкость, тени, разрешение 3D, FPS, тряска камеры), set_value(key, value, save), сигнал changed.
  Окно ui/settings_panel.gd (SettingsPanel) — в убежище (кнопка НАСТРОЙКИ) и в меню паузы.
- Music — autoload/music.gd: фоновая и боевая музыка (боевая громче, когда рядом зомби в погоне),
  громкость Settings.music_volume.
- Sfx — autoload/sfx.gd: пулы AudioStreamPlayer/3D, play_2d/play_3d/pick, звуки в audio/game_sounds.tres
  (GameSounds); звуки оружия — поля fire_sound/reload_sound/reload_end_sound в WeaponData.

Слои физики (combat/physics_layers.gd, class PhysicsLayers): WORLD=1, PLAYER=2, ENEMY=3 (бит 4),
HITBOX=4 (бит 8), SHOT_MASK = WORLD|HITBOX. Скрипты сами выставляют свои слои в _ready.

Ключевые скрипты:
- player/player.gd (Player, CharacterBody3D): движение, обзор свайпом, отдача, aim assist,
  защита от падения за карту (ниже fall_limit_y — возврат на последнюю точку на полу),
  группа "player", поля touch_controls, weapon_manager, health, input_enabled.
- ui/touch/: touch_controls.gd (TouchControls, мультитач по индексам пальцев),
  virtual_joystick.gd (class_name TouchJoystick — встроенный VirtualJoystick в 4.7 занимает имя),
  touch_action_button.gd (TouchActionButton: поля action, label; 3D-стиль: тень, боковина, блик,
  вдавливание; цвет по действию ACTION_COLORS; show_aim_state подсвечивает кнопку прицела).
  В уровнях кнопки FIRE, JUMP, R, ⇄ и AimButton (action "aim", «ПРИЦЕЛ»). Кнопки меню UIKit —
  объёмные StyleBoxFlat (UIKit.apply_3d_style).
- weapons/: weapon_data.gd (WeaponData + группа Shop: id, price, улучшения, make_upgraded()),
  weapon_catalog.gd (WeaponCatalog), weapon_manager.gd (WeaponManager: стволы из GameState.get_loadout()).
- combat/: health.gd (Health), hitbox.gd (Hitbox), target_dummy.gd, target_dummy.tscn (тест).
- enemies/: zombie_data.gd (ZombieData), zombie.gd (Zombie: WANDER/CHASE/SEARCH/ATTACK/STAGGER/DEAD,
  видимость, слух выстрелов и бега, зов стаи, окружение по золотому углу, упреждение, очередь атак
  (MAX_ATTACKERS=3, остальные кружат на кольце), заход со спины и зигзаг (бегун), обыск точек вокруг
  последней позиции игрока (параметры — группа Tactics в ZombieData), notify_target(), анимации
  Idle/Walk/Run/Punch/HitReact/Death через AnimationPlayer внутри Visual).
- missions/: mission_data.gd (MissionData: WAVES/KILL_COUNT/SURVIVE, id, level_scene),
  spawn_point.gd (ZombieSpawnPoint, группа "zombie_spawn"), zombie_spawner.gd (ZombieSpawner),
  mission_manager.gd (MissionManager: берёт GameState.selected_mission, начисляет монеты).
- ui/: ammo_display.gd, health_display.gd (HealthLabel: рисованная 3D-полоска здоровья — градиент,
  след урона, значок аптечки, мигание при низком HP; сама ставит себя в левый верхний угол),
  crosshair.gd (рисованный динамический прицел: зазор = текущий разброс
  WeaponManager.get_current_spread() с учётом FOV; прицеливание — WeaponManager.set_aiming(),
  зум ads_fov_multiplier, разброс ads_spread_multiplier, расхождение bloom_per_shot в WeaponData), health_display.gd, damage_overlay.gd,
  mission_hud.gd (UI миссии создаётся кодом; кнопка «В УБЕЖИЩЕ» появляется, если есть res://hub/hub.tscn),
  ui_kit.gd (UIKit), ui/hub/: hub_window.gd (HubWindow), shop_panel.gd (ShopPanel),
  mission_board_panel.gd (MissionBoardPanel), hub_hud.gd (HubHUD: поле missions: Array[MissionData]).
- hub/interactable.gd (Interactable, Area3D: поля prompt, action_id "missions"/"shop";
  сам ставит collision_layer=0, collision_mask=PLAYER).

Ресурсы:
- weapons/data/: pistol.tres, shotgun.tres, rifle.tres (вью-модели подогнаны вручную, НЕ менять
  model_position/model_rotation_degrees/model_scale/muzzle_position), weapon_catalog.tres.
- enemies/: walker.tres, runner.tres, tank.tres.
- missions/data/: mission_waves.tres, mission_kill.tres, mission_survive.tres.
- models/zombies/ и models/weapons/: Quaternius Zombie Apocalypse Kit (CC0, glTF).
  Модель зомби в zombie.tscn: Visual/Model = Zombie_Basic.gltf, scale 1.6, rotation y 180.

Сцены: player/player.tscn, enemies/zombie.tscn, combat/target_dummy.tscn, hub/hub.tscn,
levels/test_level.tscn, levels/street_level.tscn (улица, 60×60), levels/yard_level.tscn (стоянка
контейнеров, 56×56). В уровнях: NavigationRegion3D со скриптом levels/runtime_nav_region.gd (навмеш
строится при запуске по коллизиям WORLD — «Bake» в редакторе не нужен), Bounds (невидимые стены),
SpawnPoints, DefendPoint (missions/defend_point.gd), ItemPoints (missions/item_spawn_point.gd),
MissionManager+ZombieSpawner, HUD.

Инвентарь: items/item_data.gd (ItemData: medkit.tres, ammo_pack.tres), GameState.add_item/use_item/buy_item,
ненужный подбор кладётся в сумку; окно ui/inventory_panel.gd; «ПРИПАСЫ В СУМКУ» в оружейной.
Меню уровня ui/game_menus.gd (GameMenus в HUD всех уровней): кнопки «II» и «СУМКА», пауза
(продолжить, сумка, настройки, заново, в убежище — MissionManager.leave_mission() сохраняет монеты).
Режимы миссий ENDLESS (волны без конца, рекорд волн, босс каждые boss_every_waves) и FREE_ROAM
(открытый мир без цели). ZombieSpawner.dynamic_spawn — спавн на навмеше вокруг игрока, despawn далёких.
Машины: vehicles/drivable_car.gd (DrivableCar, аркадная езда, бампер сбивает зомби —
Zombie.hit_by_vehicle), vehicles/drive_controller.gd (кнопка СЕСТЬ/ВЫЙТИ, E, спидометр).
Город: levels/city_level.tscn, levels/city/city_generator.gd + city_config.tres (CityConfig): кварталы,
дороги и здания Kenney City Kit (models/city/commercial, suburban — у каждого своя Textures/colormap.png)
через MultiMesh, коробки коллизий в одном StaticBody, навмеш cell_size 0.5.

Расширение (код): типы зомби crawler/spitter/exploder/dog (ZombieData.behavior, anim_*, hitbox_lying,
tint, specials в MissionData), effects/explosion.gd, effects/thrown_item.gd (граната/коктейль, кнопка
ГРАНАТА и G), effects/fire_area.gd, огнемёт (WeaponData.is_flamethrower), лом и крафт (ItemData.craft_cost),
база base/*.tres (BuildingData, окно ui/hub/base_panel.gd, hub/base_visuals.gd), гараж (таран, двигатель),
стрельба из машины и фары, levels/day_night_cycle.gd (DayNightCycle.night_amount), levels/weather.gd,
город: LootSpot, Survivor, EvacPoint; игрок: выносливость, бег, подкат (sprint/slide);
события дня (DailyEventData в quest_pool.tres); музыка autoload/music.gd (Music, динамическая боевая).
Выбор миссий: терминал МИССИИ открывает ui/hub/mission_select.gd (MissionSelect, «КАРТА ЗАРАЖЕНИЯ»):
3D-фон ui/hub/mission_map_3d.gd (маяки миссий по кругу, камера облетает выбранную), список с
MissionIcon, досье (тип, локация, цель, враги, DangerMeter, награда, рекорд, звёзды, «В БОЙ»),
полосы ui/hazard_stripe.gd. Огнемёт — своя модель weapons/models/flamethrower.tscn (примитивы).

Этап 6 (код): вью-модель уменьшена в VIEW_MODEL_SHRINK=0.35 раз и придвинута к камере (не входит
в стены; камера near=0.02), спрайт вспышки; хитмаркер (ui/hit_marker.gd), индикатор урона
(ui/damage_indicator.gd, создаёт DamageOverlay); подборы pickups/pickup.gd (AMMO/HEALTH/MISSION_ITEM,
дропы из зомби по шансам MissionData); босс enemies/boss.tres (ZombieData.is_boss, рывок charge_*,
удар slam_*), полоска босса в MissionHUD; хитбоксы растут по высоте кости Head скелета модели
(эталон Zombie_Basic: 1.216 м), хитбокс головы следует за костью Head в анимации; типы миссий DEFEND и COLLECT;
звёзды (победа, здоровье ≥ star_health, точность ≥ star_accuracy); оружие smg.tres и axe.tres
(WeaponData.is_melee — веер лучей, замах модели); окно «ЕЖЕДНЕВНО» (ui/hub/daily_panel.gd);
карточка «ВЫЖИВШИЙ» в оружейной. Анимации: покачивание оружия при дыхании/ходьбе и наклон
при перезарядке (WeaponManager._animate_model), звёзды ui/star_rating.gd (StarRating, play()),
3D-превью оружия в оружейной ui/weapon_preview.gd (SubViewport с own_world_3d), «впрыгивающие»
объявления и окно итогов, счёт монет.

## Правила кода
- Статическая типизация везде, комментарии и тексты на русском, UI-надписи ЗАГЛАВНЫМИ.
- Production-ready: проверки null, push_warning/push_error с именем ноды, безопасные fallback.
- Данные — в Resource (.tres), логика — в скриптах.
- UI создавать кодом через UIKit (мне тяжело настраивать якоря вручную). Кнопки не ниже 72 px.
- Мобильная производительность: без аллокаций в каждом кадре, пулы, лимит живых зомби.
- Правка .tscn вручную: сохранять ext_resource uid и id, uid брать из .uid-файлов и заголовков.
  Если формат сцены сомнителен — дать мне пошаговую инструкцию для редактора.
- Не ломать настроенное: имена анимаций, вью-модели, автозагрузки, настройки рендера.

## Как работать со мной
- Отвечай по-русски, кратко, без вступлений.
- Перед задачей: план по шагам и список файлов. Если не хватает данных — спроси.
- Коммиты небольшие, с понятными сообщениями.
- В конце: что сделано и чек-лист, что мне проверить в Godot.

## Этап 5 — убежище (hub/hub.tscn)
- Корень Hub (Node3D, скрипт hub/hub.gd): в _ready через call_deferred находит игрока по группе
  "player" и отключает оружие: weapon_manager.process_mode = PROCESS_MODE_DISABLED, visible = false.
- Свет и небо: WorldEnvironment (ProceduralSky) + DirectionalLight3D с тенями. Потолок не нужен
  (открытый двор убежища), чтобы не было темно на Compatibility.
- Room: пол CSGBox3D 32×0.5×32 (y = -0.25, use_collision); стены — невидимые коллизии Room/Bounds
  (StaticBody3D, 4 бокса по краям ±16); OutsideGround — земля вокруг без коллизии.
- Надпись DEAD ZONE в небе на севере — hub/hub_sky_title.gd (HubSkyTitle: ui/splash/title.png на плоскости без света и тумана,
  (0, 21, -62), ширина 46 м, покачивается; без картинки — Label3D).
- Ограда — кодом hub/hub_yard.gd (HubYard: контейнеры за стенами, ворота-грузовик, склад у севера, фонари).
- Уголок спасённых (запад, за забором, вход с табличкой СПАСЁННЫЕ) — hub/hub_camp.gd (HubCamp.FIRE): костёр,
  палатки, спальники, кухня с кофемашиной, диван Couch.gltf — на нём сидят спасённые (PlayerBody.set_seated).
- Зона отдыха (восток) — hub/hub_lounge.gd (HubLounge, мебель models/furniture — Kenney Furniture Kit, ×2.1,
  HubCamp.add_centered): 2 дивана (кнопка СЕСТЬ/ВСТАТЬ → Player.sit_at/stand_up, seated_changed), ТВ с живой
  картинкой с видеокамеры (SubViewport, только когда игрок ближе 11 м), штатив КАМЕРА → ui/hub/video_mode.gd
  (VideoMode: ШТАТИВ/СЛЕЖКА/ОБЛЁТ/КРУПНО, зум, ПРИВЕТ, ● ЗАПИСЬ — чистый экран для записи экрана телефона).
  Тело игрока видно камерам и от 1-го лица: Player.add_body_viewer/remove_body_viewer, слой BODY_CAMERA_LAYER
  (своя камера его не рисует). PlayerSkin.anim_sit (Kenney «sit», у Quaternius — Duck). Interactable.set_prompt.
  Props: машина, бочки, ящики, фонари и т.п. (StaticProp); Props/Outside: башня, знак, дорога.
- Player: экземпляр player/player.tscn в (0, 0.1, 4), touch_controls → HUD/TouchControls.
- MissionTerminal (Interactable) в (-4, 0, -5): prompt «МИССИИ», action_id &"missions";
  дети: CollisionShape3D BoxShape3D 3×2×3 (y = 1), стол CSGBox3D 2×1×1 (y = 0.5, use_collision),
  Hologram (hub/hologram.gd: вращающийся полупрозрачный Zombie_Basic с анимацией Idle, y = 1.3),
  Label3D «МИССИИ» (font_size 64, outline 16, pixel_size 0.004, billboard, y = 2.7).
- ShopTerminal (Interactable) в (4, 0, -5): prompt «ОРУЖЕЙНАЯ», action_id &"shop", такие же дети,
  Hologram с моделью Rifle (y = 1.75), Label3D «ОРУЖЕЙНАЯ».
- HUD (CanvasLayer): TouchControls (скрипт touch_controls.gd, Full Rect, поле joystick → Joystick)
  с детьми Joystick (TouchJoystick, якоря 0,0,0.4,1, отступы 0) и JumpButton (TouchActionButton,
  action "jump", label "JUMP", якоря все 1, отступы -370,-170,-260,-60); последним ребёнком HUD —
  HubHUD (Control, скрипт ui/hub/hub_hud.gd, missions = [mission_waves, mission_kill, mission_survive]).
- project.godot: run/main_scene = boot/boot.tscn (экран загрузки: ui/splash/splash.jpg или 3D-зомби,
  3D-полоса boot/loading_bar_3d.gd, фоновая загрузка hub/hub.tscn; название DEAD ZONE — картинка
  ui/splash/title.png (прозрачный фон, «дышит»), без неё — 3D TextMesh Boot.Title3D; в начале логотип ui/splash/salamanderlab.png 1.6 с, он же — boot_splash/image
  движка, фон Color(0.024, 0.09, 0.17)). Промпт картинки — ui/splash/PROMPT.md.
- Иконка: res://icon.png (1024, углы залиты фоном, оригинал icons/icon_source.png); для экспорта Android —
  icons/icon_192.png, adaptive_foreground_432.png, adaptive_background_432.png (прописаны в export_presets.cfg,
  пресет «Android»: arm64, com.salamanderlab.deadzone, разрешения сети). Заставка Godot выключена.
  import_etc2_astc=true — сжатие текстур для Android (не GPU-сжатие, правило выше не нарушает).

## Статус и план
Готово: этапы 1–4 и код этапа 5 (GameState, магазин, доска миссий, HUD убежища).
Осталось по этапу 5: hub.tscn, проверка магазина и сохранений на устройстве.

Этап 6 — сделан в коде, нужна проверка в Godot: подбор view-модели топора и SMG, громкость звуков,
разметка звуков зомби (audio/game_sounds.tres), баланс босса и миссий.

Этап 7 — AdMob: rewarded (воскрешение, x2 монеты), баннер только в убежище, плагин, совместимый
с Godot 4.7, согласие UMP/GDPR.

Этап 8 — релиз: сплэш SalamanderLab; настройки (чувствительность, инверсия Y, автоогонь,
громкость, ссылки Telegram https://t.me/SalamanderLab и Instagram
https://www.instagram.com/salamandersec/); откат на OpenGL для Android без Vulkan; экспорт AAB,
подпись keystore, Play Console.

Этап 6, сделано: ассеты (models/environment, models/vehicles, audio/, CREDITS.md);
levels/static_prop.gd (StaticProp: StaticBody3D с моделью-ребёнком, коробка коллизии по мешам,
custom_size для фонарей/светофоров); props в hub.tscn и test_level.tscn (дороги, машины, контейнеры,
пятна крови в Decals); ZombieData.model_scene/model_scale — runner = Zombie_Arm, tank = Zombie_Chubby 1.9.

Кат-сцены (cutscene/): CutsceneData (id, shots, time_scale, once) из CutsceneShot (from/to, look_from/look_to,
duration, subtitle, relative_to WORLD/ANCHOR); CutscenePlayer.play(tree, data, anchor) — своя камера, чёрные
полосы, субтитры, «ПРОПУСТИТЬ», HUD скрыт, ввод игрока выключен; is_blocking_input() глушит паузу.
hub_intro.tres — вступление в убежище (hub/hub.gd), интро миссии и замедленное появление босса строятся кодом
в MissionManager (по разу; флаги GameState.has_seen_cutscene, сброс в настройках, Settings.cutscenes).

Управление (настройки): ui/touch/control_layout.gd (ControlLayout: стандартные места кнопок DEFAULTS —
держать в синхроне со сценами уровней, GameMenus и DriveController; apply_to_button/apply_to_joystick),
редактор раскладки ui/touch/control_layout_editor.gd (перетаскивание, ЗЕРКАЛО, СБРОС; Settings.button_layout —
центры в долях экрана, joystick_right). Settings: button_style (3D/ПЛОСКИЕ/КОНТУР), button_scale,
button_opacity, crosshair_scale, crosshair_color, гироскоп gyro_* (режим ВСЕГДА/В ПРИЦЕЛЕ, чувствительность X/Y,
инверсия, сглаживание, частота опроса gyro_rate Гц; Player._process_gyro; project.godot
input_devices/sensors/enable_gyroscope=true). Зомби: обход стен (_steer_around_wall), шаг на бордюры
(STEP_HEIGHT), выход из застревания по шагам и перенос на навмеш (_snap_to_navmesh).

Вид от 3-го лица: Settings.camera_mode (кнопка «ВИД» / V), Player: SpringArm3D «CameraArm» за плечом,
тело PlayerBody (player/player_body.gd: скин, анимации, оружие на BoneAttachment3D, вспышка), скины
PlayerSkin (player/skins/*.tres, GameState.SKIN_PATHS, покупка/выбор — окно ПЕРСОНАЖ ui/hub/skin_panel.gd).
Player.set_weapons_enabled() — убежище. Модели Kenney: models/characters/kenney (скины), models/graveyard
(скелет, гниляк — enemies/skeleton.tres, ghoul.tres; уровень levels/graveyard_level.tscn строит
levels/graveyard/graveyard_builder.gd через levels/prop_batch.gd), models/survival (лагерь hub/hub_camp.gd).
Оружие ближнего боя: knife, bat, saw_bat, spear (модели Quaternius).
Мультиплеер (ENet, Wi-Fi/точка доступа, до 4): автозагрузка Net (autoload/net.gd: лобби, поиск игр UDP 24681,
игра на порту 24680, join_hotspot — шлюз x.x.x.1, все RPC), окно ui/hub/lobby_panel.gd (кнопка «ПО СЕТИ»).
В матче MissionManager отключается и создаёт net/match_manager.gd (MatchManager): копии игроков —
player.tscn с is_remote (без WeaponManager, группа remote_player, PvP-хитбоксы врагам), состояние 20/с;
зомби ведёт хост (Zombie.multi_target — ближайший игрок), клиенты — копии Zombie.net_puppet;
урон уходит владельцу (Hitbox.applying — признак выстрела). Режимы Net.Mode: COOP_SCORE, FREE_FOR_ALL,
TEAMS, LAST_STANDING (AUTO по числу игроков). Интерфейс ui/match_hud.gd. Для Android в экспорте нужны
разрешения INTERNET, ACCESS_NETWORK_STATE, ACCESS_WIFI_STATE, CHANGE_WIFI_MULTICAST_STATE.

Реклама (этап 7): плагин Poing Studios AdMob 5.1.0 (стабильная; у 5.2 нет Android-библиотек) в addons/admob (включён в editor_plugins; Android-бинарники
скачивает сам при включении → addons/admob/android/bin, в .gitignore). Нужна сборка Gradle (export_presets:
use_gradle_build=true, Project → Install Android Build Template, папка android/ в .gitignore).
App ID ca-app-pub-5010684167263731~1270406484 — project.godot [admob] general/android/app_id. Автозагрузка Ads (autoload/ads.gd): UMP-согласие,
баннер вверху только в убежище (HubHUD, меню сдвинуто на BANNER_RESERVE), межстраничная после миссии
(Ads.after_mission: каждая 2-я, не чаще 120 с), с наградой — воскрешение (MissionManager.revive_offered/revive)
и x2 монеты на экране итогов. В debug-сборке тестовые блоки Google. GameMenus не ставит паузу во время рекламы.
Прокрутка окон пальцем: ui/touch_scroll.gd (TouchScroll.attach(scroll), кнопка под свайпом отключается).

Сюжет: story/campaign.tres (CampaignData: пролог, эпилог, 7 глав ChapterData — место на карте, миссия
missions/data/story_1..7.tres, тексты до/после, награды: люди, дом, машина). GameState: _chapters_done,
get_campaign_progress (процент), get_rescued_count, get_house_count, get_owned_cars, pop_pending_story
(концовка главы показывается в убежище). Окно «СЮЖЕТ» ui/hub/campaign_panel.gd: карта ui/hub/campaign_map.gd,
лагерь в 3D ui/hub/camp_diorama_3d.gd, рассказы ui/hub/story_panel.gd (StoryPanel.open). Люди у костра в
убежище — hub/hub_camp.gd; своя машина — первая у старта в городе (city_generator).
Новые локации: levels/forest_level.tscn (ForestBuilder), levels/industrial_level.tscn (IndustrialBuilder) —
база levels/location_builder.gd (LocationBuilder: PropBatch, свободные места, видимая ограда, туман, земля
за краем); стены Bounds ±28 из шаблона уровня. Модели промзоны: models/industrial (Kenney).
Факел: items/torch.tres (GearData, items/gear_data.gd), GameState.gear/owns_gear/buy_gear, карточка
«СНАРЯЖЕНИЕ» в оружейной, player/torch.gd (Torch на Head), кнопка «ФАКЕЛ» / T.
Оружие по умолчанию: нож (бесплатно, первый в каталоге), пистолет (бесплатно, второй), остальное — покупка.

Настройки по вкладкам (ui/settings_panel.gd: колонка вкладок слева, SettingsPanel._tab запоминается).
Эффекты урона: Health.take_damage_from(amount, pos, head, Health.Kind, source_name, source) — тип урона
(MELEE/BULLET/EXPLOSION/FIRE/ACID) и источник; ui/damage_indicator.gd — свечение края, дуга, шеврон, значок,
имя стрелявшего, стрелка следит за атакующим; Player — толчок камеры (camera.rotation, _hit_roll/_hit_pitch).
Settings: damage_direction, damage_flash, hit_shake, attacker_marker (вкладка ЭФФЕКТЫ).
Сеть: карта матча грузится в фоне (Net._load_map, экран ЗАГРУЗКА КАРТЫ, снимает MatchManager), ENet timeout
30–60 с, Net.pending_go/loaded не теряются, опоздавшему досылаются зомби; метка ▼ над тем, кто стреляет
(MatchManager._mark_attacker), MatchHUD.show_attacker, кнопка В УБЕЖИЩЕ при долгом ожидании.
TouchControls.input_blocked — меню по сети блокирует касания. HubWindow.refresh() — отложенный, раз за кадр.
Ads: реклама грузится только после колбэка MobileAds.initialize (иначе краш на Android); hide_banner уничтожает AdView.

Взрывные бочки: effects/explosive_barrel.gd (ExplosiveBarrel — компонент StaticProp: Health, Hitbox flesh=false,
auto_target=false, шипение, Explosion + FireArea, цепная реакция через группу explosive_barrel, по сети
Net.rpc_barrel_explode по пути узла). StaticProp с Barrel.gltf взрывной сам (не в убежище), ExplosiveBarrel.spawn —
в городе, промзоне, лесу. Explosion.damage_zombies=false у клиента по сети.
Факел: Settings.torch_auto — Player._update_auto_torch зажигает ночью (DayNightCycle.night_amount ≥ 0.5),
гасит ≤ 0.3; превью ui/torch_preview.gd в оружейной.
Стройки в убежище нет (была и убрана по просьбе): в старых сохранениях ключ "blocks" игнорируется.

Озвучка: ui/voice_over.gd (VoiceOver — синтез речи устройства DisplayServer TTS, язык ru/en по
OS.get_locale_language и наличию голоса; project.godot audio/general/text_to_speech=true). CutsceneShot.voice_ru/
voice_en — смешные реплики рассказчика (hub_intro.tres; интро миссии и босс — случайные из
cutscene/voice_lines.tres, VoiceLines), текст реплики сверху, план ждёт конца фразы. Settings: voice_cutscenes,
voice_camp, voice_volume (вкладка СЮЖЕТ).
Разговоры у костра: hub/hub_camp.gd — у костра минимум 2 человека, диалоги hub/camp_chatter.tres (CampChatter:
ru/en, по очереди двух людей, solo для одного), Label3D над головой, поворот друг к другу, голос со своим тоном
(VOICE_PITCHES), если игрок ближе 6 м.

Хедшот: enemies/head_pop_modifier.gd (HeadPopModifier — SkeletonModifier3D сжимает кость Head), Zombie._headshot_death
(кровь из шеи на BoneAttachment3D Neck, брызги, откидывание), ui/headshot_popup.gd (череп, ХЕДШОТ ×N, миг
замедления — Settings.headshot_slowmo, не по сети). AWM: weapons/data/awm.tres (Rifle.gltf, WeaponData.has_scope,
bolt_sound), ui/scope_overlay.gd (оптика на весь экран; WeaponManager.is_scoped прячет модель и прицел).
Crosshair кладёт ХЕДШОТ и оптику в CanvasLayer HUD (прицел лежит в CenterContainer).
Город по сети: Net.MAPS + city_level («ГОРОД»), CityGenerator по сети ставит Marker3D группы mp_spawn (дворы)
вместо выживших/эвакуации, MatchManager берёт mp_spawn раньше item_spawn, ZombieSpawner в открытом мире
спавнит вокруг случайного игрока и убирает зомби далеко от всех.

Модели оружия: ВИНТОВКА — models/weapons/AssaultRifle.glb, AWM — SniperRifle.glb (Quaternius Ultimate Gun Pack,
перегнаны в оси старых моделей: ствол +Z, кончик ствола как у SMG.gltf — подгонка rifle.tres сохранена).
Конвертер OBJ→GLB был скриптом trimesh (оси, масштаб по кончику ствола, цвета MTL ×2.5).

Обучение (этап 1 плана улучшений): missions/data/mission_tutorial.tres (MissionData.tutorial, KILL_COUNT 6, полигон
test_level) → MissionManager.spawning_enabled = false, без интро; missions/tutorial_director.gd (TutorialDirector:
10 шагов — ходьба, обзор, бег, прыжок, смена оружия, огонь, прицел, перезарядка, первый зомби (spawn_single), добить;
кольцо вокруг кнопки / джойстик / свайп, «ПРОПУСТИТЬ»). Флаги GameState cutscene «tutorial_done», «tutorial_offered».
Предложение — HubHUD.offer_tutorial() после вступления (hub.gd), повтор — настройки, вкладка СЮЖЕТ (GameState.start_tutorial).
Меню убежища (этап 2): сверху «☰ МЕНЮ», «СЮЖЕТ», «ЕЖЕДНЕВНО» (!) и монеты; МЕНЮ — ui/hub/hub_menu.gd (HubMenu: сетка 5×2
плиток — значок ui/hub/icons/*.svg, название, состояние; chosen(id) → HubHUD._choose(id) открывает окно; терминалы МИССИИ
и ОРУЖЕЙНАЯ тоже через _choose). HubHUD._open_dialog — окно-вопрос по центру (CenterContainer).
Английский (этап 3): ключи перевода — сами русские строки; перевод locale/en.json → tools/l10n/build_po.py → locale/en.po
(project.godot internationalization/locale/translations). Label/Button/Label3D переводятся сами; текст, склеенный с
числами (% или +) или нарисованный draw_string, — через UIKit.t("…") (статический TranslationServer.translate),
данные в таких строках тоже (UIKit.t(mission.title)). UIKit.count по-английски: 1 → перевод one, иначе — many.
Settings.language (АВТО/РУССКИЙ/ENGLISH, get_language_code, is_english) → TranslationServer.set_locale; в убежище смена языка
перезагружает сцену; VoiceOver берёт язык из Settings. Новые строки: python3 tools/l10n/extract_keys.py — список
непереведённых, добавить в locale/en.json и пересобрать en.po. Кнопка машины — «ЗА РУЛЬ» (СЕСТЬ — диван).
Производительность (этап 4): Zombie._update_lod — дальше FAR_DISTANCE 26 м анимация вручную ~20 к/с
(AnimationMixer MANUAL + advance), хитбокс головы не двигается; на смерти/смене модели — обычный режим (_set_far).
ТВ в убежище — 15 к/с (UPDATE_ONCE по таймеру). Settings.get_detail_tier (LOW/MEDIUM/HIGH): тени ORTHOGONAL 40 м
(высокое — 2 сплита 70 м), дождь 140/220/320 капель, get_crowd_factor — на LOW живых зомби ×0.75.
Баланс: ближний бой — нож 26×3.0 (78/с, как пистолет), топор 80, бита 60 (дуга 50°), копьё 75 (3.4 м), пила-бита 100.
Напарник (этап 5) был сделан и убран по просьбе: в старых сохранениях ключи companions_owned/companion игнорируются.
План улучшений по этапам: 1 обучение, 2 меню убежища, 3 английский, 4 производительность и баланс, 5 напарник,
6 оборона убежища/ловушки/турели, 7 новые зомби, 8 обвесы оружия, 9 машины (бронелисты, мотоцикл, заезды),
10 достижения/облако/события, 11 релиз, 12 онлайн (сервер).
Бэклог: звуки взмаха топора и шагов по разным поверхностям, иконки звёзд вместо текста.

Поломка машин: DrivableCar.health/max_health (CarData.durability, гараж «таран» +10%/ур.), take_damage — зомби бьют
кузов, если цель внутри (Zombie: дистанция до кузова distance_to_body, DrivableCar.find_car_with); ниже 50% мотор
слабеет (get_power_factor), дым из-под капота, на нуле глохнет и не защищает. Ремонт — DriveController: кнопка ЧИНИТЬ
(действие repair, H, значок monkey-wrench), держать; с ломом 3 с (тратится 1), без — 8 с. По сети прочность и ремонт —
через хоста (Net.send_car_health/request_car_repair, PROTOCOL = 5). В матче MatchManager._place_player_cars ставит
PlayerCar_<id> рядом с точкой появления игрока (DrivableCar.teleport).
Машины: DrivableCar — фары и рассеянный свет, пока в машине кто-то есть (ночью ярче), стоп-сигналы (материалы
Headlights/BrakeLight моделей), занос (speed вдоль + lateral вбок, grip/drift_grip, ручник — кнопка прыжка
становится «ДРИФТ», Space), дым шин, очки дрифта и монеты (DriveController, только одиночная игра).
Автосалон: vehicles/car_data.gd (CarData: класс D/C/B/A, цена, ходовые), vehicles/cars/*.tres, GameState.cars,
owns_car (бесплатная, купленная или модель из сюжета), select_car, тюнинг CAR_TUNING engine/turbo/handling/ram,
покраска CAR_PAINTS (DrivableCar.paint_body умножает атлас кузова), неон CAR_NEONS (-1 — куплен, выключен);
окно ui/hub/car_panel.gd (CarPanel, кнопка «МАШИНЫ»), превью ui/hub/car_preview.gd. Гараж базы — общий бонус.
Машины по сети: места DrivableCar.seats (водитель + 3 пассажира) раздаёт хост (Net.request_car_seat,
rpc_car_seats), водитель шлёт rpc_car_state 20/с, у остальных машина — копия; копии игроков в машинах
прячет MatchManager.set_proxy_in_car. В Net.players[*]["car"] — GameState.get_car_net_info(), Net.PROTOCOL = 2.
Город: 7×7 кварталов по 48 м, проспекты 24 м (кольцо и бульвар вокруг центра, асфальт + разметка MultiMesh),
дрифт-площадь за бульваром (CityConfig.wide_avenues/drift_plaza), своя машина «MyCar» у старта,
по сети — «PlayerCar_<peer_id>» у каждого игрока в ближних дворах.
Лагерь: hub/camp_chatter.tres — 36 диалогов, шутки игрока jokes_*, факты facts_*, ask_*; зона «ПОГОВОРИТЬ»
у костра (HubCamp: меню ПОШУТИТЬ / УЗНАТЬ ФАКТ, реплика игрока субтитром, ответ ближайшего выжившего).
Фары: кроме SpotLight — пятно света на асфальте и лучи (аддитивные сетки DrivableCar._build_light_pool), видны на телефоне.
Бандиты: ZombieData.Behavior.GUNNER + группа Gunner (human, held_weapon — встроенный ствол модели Characters_*,
burst_shots, accuracy, preferred_distance, gun_sound, taunts_ru/en — крики над головой); enemies/bandit*.tres,
baron.tres (босс). Миссии story_bandits (стоянка), story_baron (улица, босс Барон); бандиты и в story_5/6.
Сюжетное кино: story/film/ — StoryFilm/StoryShot (mood LIVING/OUTBREAK/DEAD/BANDITS/HOPE/BLACK, camera — заготовка
StoryStage.CAMERAS, caption, voice_ru/en, speaker+pitch, title, effect), StoryStage (диорама улицы: дома, светофоры,
жители Kenney/Quaternius — StageActor, машины Kenney Car Kit — StageCar), StoryCinema.play(tree, film) — SubViewport
со своим миром, основной 3D на время выключен. Фильмы story/films/*.tres генерировались скриптом (правки — прямо в .tres).
Кампания 9 глав (story/campaign.tres): пролог (живой город, день ноль, гибель мамы, брат Тёма пропал), главы с
фильмами intro_film/outro_film (ChapterData), «Стервятники», «Логово Барона» (Тёма найден), эпилог. Фильм-пролог —
при первом входе в убежище (hub.gd), фильм главы — при первом старте (CampaignPanel._play_film), повтор — ИСТОРИЯ/ПРОЛОГ.
Герои: мама, Тёма, Марина и Денис, Вера, Лев, дядя Гоша с кофемашиной, Шнырь-бухгалтер, Барон (охранник Генка).
Часть вторая (главы 10–13): «Рецепт вакцины» (story_pharmacy, улица, сбор; доктор Ирина, аптекарша Нина),
«Голоса с юга» (story_tower, лес, оборона вышки; капитан Якорев, запись мамы из архива), «Крыса» (story_rat,
стоянка, бандиты Кабана; Шнырь и калькулятор, спорткар Кабана — Vehicle_Sports), «Старый мост» (story_bridge, улица,
5 волн + босс enemies/kaban.tres). Концовки у глав 1 и 9 тоже с фильмами.
Часть третья (главы 14–17, «Южный порт»): «Дорога на юг» (story_south, лес, KILL_COUNT 45; дальнобойщик Михалыч),
«Южный порт» (story_port, порт, сбор канистр; кок Борщов), «Маяк» (story_lighthouse, порт, оборона у маяка; смотритель
Палыч), «Последний рейс» (story_voyage, порт, 5 волн + босс enemies/drowned.tres УТОПЛЕННИК). Эпилог — после «Последнего рейса».
30 глав, по 10 в части (story/campaign.tres, порядок — массив chapters). Новые главы: ч.1 «Осада» (story_siege, стоянка,
DEFEND; Кабан впервые), ч.2 «Холодная цепь» (story_cold, промзона, сбор; Люба), «Больница» (story_hospital, улица, SURVIVE;
медбрат Костя), «Голос мамы» (story_mother, кладбище, сбор страниц дневника), «По следу Кабана» (story_trail, промзона, KILL),
«Переправа» (story_crossing, улица, DEFEND), «Праздник» (story_feast, стоянка, 4 волны; конец ч.2); ч.3 «Портовые склады»
(story_depot), «Курорт «Чайка»» (story_resort; аниматор Эдик), «Горный перевал» (story_pass), «Верхние Ключи» (story_keys;
баба Шура), «Пастух» (story_shepherd, босс enemies/shepherd.tres), «Домой» (story_home, стоянка; конец ч.3, потом эпилог).
Номера глав в титрах фильмов («ГЛАВА N\n…») — по порядку кампании; при вставке глав их надо перенумеровать (и en.json).
Достижение chapter_all — 30 глав. Части: ChapterData.part (1–3), CampaignData.part_titles (СЕВЕР-9 / ВАКЦИНА /
ЮЖНЫЙ ПОРТ); окно СЮЖЕТ — вкладки ЧАСТЬ 1/2/3 над картой (CampaignPanel._part, static), CampaignMap.set_part рисует
только главы части (map_position — в карте своей части, номера сквозные), у части 3 — море. Картинки глав части третьей и loc_harbor готовы (промпты — docs/ART_PROMPTS.md, раздел 4).
StoryShot.Mood.CAMP — ночной лагерь в кино (костёр, палатки, люди сидят — Kenney «sit»), камеры camp_orbit/camp_fire/camp_high.
Mood.HARBOR (ночь, мертвецы на причале) и HARBOR_DAWN (рассвет, посадка): диорама порта StoryStage._build_harbor_set в
HARBOR_ORIGIN (300, 0, 0) — строится при первом плане в порту; камеры harbor_aerial/quay/ship/gangway/sea/zombies, lighthouse.
Локация «Южный порт»: levels/harbor_level.tscn + levels/harbor/harbor_builder.gd (HarborBuilder): вода севернее QUAY_Z = -10
(шейдер WATER_SHADER, без вершин), пол — CSGBox Floor (суша), Pier (пирс), Mole (мол с маяком); невидимые стены по кромке
причала (_edge_wall) с жёлтым бордюром и кнехтами; кран из примитивов (static make_crane), маяк с лучом (make_lighthouse_light),
сухогруз, буксир, лодки, затонувший парусник; модели models/harbor/ (Kenney Watercraft и Pirate Kit). Корень уровня —
metadata/edge_cover_y = -2 (EdgeCover опускает землю и стены тумана под воду); LocationBuilder.outside_ground = false.
Кино по местам: story/film/stage_locations.gd (StageLocations) — диорамы FOREST (лес, трасса, вышка связи, лагерь),
GRAVEYARD (могилы, часовня, мамина могила), INDUSTRIAL (цеха, трубы, бочки с огнём), MOUNTAIN (снег, скалы, частокол, деревня)
в своих точках мира (ORIGINS), камеры forest_*/grave_*/ind_*/mount_* (StoryStage.get_camera/has_camera ищет и там).
Локация «Горный перевал»: levels/mountain_level.tscn + levels/mountain/mountain_builder.gd (MountainBuilder): снег, стена скал,
дорога, частокол с воротами деревни на севере (GATE_Z, DefendPoint у ворот), дома за частоколом, спавн только с юга и боков.
Карта части 3 (CampaignMap): море внизу и горы справа вверху.
Оформление глав: levels/level_dressing.gd (LevelDressing, ставит MissionManager.apply до сборки навмеша, ребёнок
NavigationRegion3D): MissionData.dressing — набор _set_<имя> (hospital, pharmacy, quiet_street, convoy, baron, bridge, crossing,
resort, cold, kaban_base, port_depot, gas_station, nest, camp_gate, festival, home, rat, radio_tower, highway, ambulance_station,
pink_bus, village_queue, lodge, highway_yard) — предметы на свободных местах (_spot: не у точек спавна/подборов/обороны/игрока,
физика WORLD), фасады с вывесками у стен (_facade), гирлянды, зонты, костры; MissionData.time_of_day (DAY/DUSK/NIGHT/DAWN) —
небо, солнце, окружение (ночью DayNightCycle.night_amount = 0.55 — фонарик сам; EdgeCover.refresh_environment).
Курорт — в порту (harbor_level днём); в кино — Mood.RESORT (StoryStage._build_resort: пальмы, зонты, мертвецы в
надувных кругах, аниматор на ларьке). Камера camp_fire — выше и сзади, сидящие у костра оставляют просвет к камере;
у кафе на улице (x = -16) нет дерева — там камеры sidewalk/close_up/window. Лес под набор highway оставляет просвет под трассу (ForestBuilder).
Модели: models/market, food, holiday, roads, nature (Kenney, CC0). Перевал: скалы и сосны Nature Kit, снежные ёлки Holiday Kit.
Проверка без редактора: tools/validate/validate.tscn (ресурсы, сюжет, миссии, модели кино, переводы глав/титров/подписей;
«ждут картинок» — не ошибка)
и runtime_test.tscn (все фильмы ускоренно и все уровни по 6 с), shelter_test.tscn (убежище). Godot 4.7.2 для Linux: --headless --path . <сцена>.
На выходе после прогона движок иногда падает (double free при завершении) — это завершение движка, не наш код.
Значки на экранных кнопках: ui/touch/icons/*.svg (game-icons.net, CC BY 3.0 — атрибуция в CREDITS.md);
TouchActionButton.ACTION_ICONS (действие → значок), icon, badge (счётчик гранат), set_icon_name(), load_icon();
Settings.button_icons (вкладка УПРАВЛЕНИЕ) — значки или старые надписи. Машина: ключ/сиденье/дверь, дрифт — колесо.
UIKit.label: в HBox/HFlow без EXPAND и без своей ширины перенос слов выключается (иначе текст «столбиком»);
UIKit.count(n, one, few, many) и coins_text — русские окончания у чисел. Кнопки «НАЧАТЬ ГЛАВУ» и «В БОЙ» — вверху досье.
Графика: Settings.graphics_quality (Quality AUTO/LOW/MEDIUM/HIGH/CUSTOM, QUALITY_PRESETS: тени, render_scale, msaa,
lod_threshold), auto_tier — ступень по железу (detect_tier: память, ядра, видеочип) и снижение при FPS < 70% цели
8 с (_watch_auto_quality); fps_limit (Engine.max_fps, FPS_LIMITS). Ручная правка теней/разрешения → СВОЁ.
Края карт: levels/edge_cover.gd (EdgeCover, ставит MissionManager): только у границы — «стена тумана» (4 слоя
полупрозрачных полос цвета горизонта за стенами Bounds, кверху тают), земля 1200 м без освещения того же цвета,
страховочный пол. Туман уровня не трогает (общий густой туман пользователю не нужен; FOG_MODE_DEPTH на Compatibility
не виден — не использовать).
Персонажи: +6 Kenney (male/female b, d, f) и костюмы зомби (zombie_cosplay, zombie_chubby).
Аксессуары (шляпы/очки) были и убраны по просьбе: в старых сохранениях ключи accessories_* игнорируются; Net.PROTOCOL = 4.
Метка «стреляет в тебя» по сети: маленькая ▼ над именем (font 48, pixel_size 0.0028).
Вкладки: UIKit.tab_bar(names, current, on_select); МАШИНЫ — МАШИНЫ/ТЮНИНГ/ПОКРАСКА И НЕОН (static var _tab).
Ловушки (этап 6): ItemData.Effect TURRET/TRAP/MINE (items/turret.tres, bear_trap.tres, land_mine.tres — оружейная
и мастерская), кнопка «ЛОВУШКА» (действие deploy, B; GameMenus._deploy, значки sentry-gun/mantrap/land-mine) или
«ПОСТАВИТЬ» в сумке → Deployable.place (effects/deployable.gd: луч на пол перед игроком, не по сети и не в убежище,
не больше MAX_ACTIVE). Turret (16 м, 120 патронов, видимость лучом WORLD), BearTrap (Zombie.hold — держит 4 с,
3 раза), LandMine (взвод 1.5 с, Explosion). Набег: GameState.is_raid_ready (раз в 20 ч после первой победы,
next_raid в сохранении), HubHUD «ОРДА У ВОРОТ!» → start_raid (RAID_KIT в сумку) → missions/data/mission_shelter.tres
(DEFEND, стоянка, MissionData.location_name), награда ×2 (raid_active, end_raid при победе/выходе/в убежище).
Новые зомби (этап 7): enemies/helmet.tres (КАСКА: ZombieData.helmet_health — каска поглощает урон в голову,
helmet_pass проходит не как хедшот, потом слетает), screamer.tres (КРИКУН: Behavior.SCREAMER, Characters_Lis без
стволов — BUILT_IN_WEAPONS, держит дистанцию, крик по ranged_*: Zombie.boost соседям в scream_radius, кольцо,
MissionManager.call_reinforcements), brute.tres (БУГАЙ: front_armor 0.35 — урон спереди по телу, нагрудник,
рывок charge_*, без вздрагивания). Каска/броня — Hitbox.damage_filter (Zombie._filter_damage). Добавлены в specials
обычных миссий, бесконечного режима, города, набега и глав 6, 7, «Голоса с юга», «Старый мост»; советы в boot.gd.
Обвесы (этап 8): weapons/attachment_data.gd (AttachmentData: slot ДУЛО/ПРИЦЕЛ/МАГАЗИН/ПОД СТВОЛ, look, множители,
fits — огнестрел без огнемёта, коллиматор не на оптику; get_price растёт с ценой ствола), weapons/attachments/*.tres
(глушитель, компенсатор, коллиматор, большой и быстрый магазин, лазер, рукоять). GameState.ATTACHMENT_PATHS,
_attachments_owned/_attachments_on (сохранение attachments/attachments_on), buy_attachment (сразу ставит, один на слот),
toggle_attachment; get_upgraded применяет поставленные. WeaponData (не в .tres): hearing_multiplier (Zombie._on_player_fired),
hide_flash, attachment_looks. WeaponManager._build_attachments — примитивы у среза ствола (узел Attachments в осях
менеджера, константы SILENCER_SIZE, RED_DOT_BACK/UP, UNDER_BACK/DOWN — подгонка), лазер: луч к точке попадания луча
камеры + точка LaserDot. Crosshair: с коллиматором в прицеле — красная точка. Оружейная: «ОБВЕСЫ (n) ▼» в карточке ствола.
Озвучка нейросетью: tools/voice/build_voice.py (Piper, бесплатно) собирает реплики (фильмы, hub_intro, voice_lines с
подстановкой локаций/боссов, camp_chatter), голос роли — tools/voice/voices.json (speaker фильма, narrator, player,
camp_1..4; auto:female/male:N — подбор голоса многоголосой модели по высоте, кэш speaker_cache.json), пишет
audio/voice/<ru|en>/<md5[:16]>.ogg + voice_pack.tres, manifest.json. VoiceOver: find_recording(text) — сначала запись
(свой AudioStreamPlayer в корне, громкость voice_volume, estimate_duration — длина записи), иначе TTS устройства.
Голоса качаются с huggingface.co в tools/voice/models/ (.gitignore); лицензии — MODEL_CARD рядом с моделью.
Машины (этап 9): тюнинг CAR_TUNING + armor (БРОНЕЛИСТЫ: прочность +15%, удар −6%/ур.) и spikes (ШИПЫ: DrivableCar.take_damage
(amount, from, attacker) ранит бьющего зомби, таран +10%/ур.); DrivableCar.add_armor_visuals — листы/таран/шипы примитивами
(и в CarPreview.show_car(…, armor, spikes)); Net.PROTOCOL = 6. Мотоцикл: CarData.bike (vehicles/cars/bike.tres, класс C) —
DrivableCar.make_bike_model (примитивы: WheelFront/WheelBack, Headlight, BrakeLight), наклон _update_bike, водитель PlayerBody
в позе anim_sit (RIDER_OFFSET), одно место, protects_rider() = false — Zombie бьёт водителя, а не кузов.
Заезды: levels/city/race_director.gd (RaceDirector, ставит CityGenerator._add_races у MyCar только в FREE_ROAM одиночной игры):
флаг ЗАЕЗДЫ на перекрёстке, подъехать и встать → СПРИНТ/КРУГ ПО ГОРОДУ/МАРАФОН (7/12/18 чекпоинтов, случайная прогулка по
сетке _lines с зерном), отсчёт, кольца + столб света, стрелка над машиной, медали по PAR_SPEED, монеты REWARDS,
GameState.get_race_best/record_race (сохранение race_best); вышел из машины — заезд отменён.
Достижения и события (этап 10): GameState.report_event копит _stats (за всю игру) → _check_achievements по
quests/achievements.tres (AchievementList из AchievementData: event, target, record, reward — 34 шт.), награда сразу,
плашка ui/achievement_toast.gd (AchievementToast.show_achievement, очередь) + сигнал achievement_unlocked; report_record —
рекорды (endless_wave, daily_streak). События: kill/headshot_kill/melee_kill/screamer_kill/brute_kill/boss_kill/tank_kill,
helmet_off (Zombie), car_kill (DrivableCar), drift_points (DriveController), race_finish/race_gold, deploy, craft,
weapon_buy, attachment_buy, chapter, mission_win/stars3/raid_win, coins_earned (add_coins), weekly_done. Окно ДОСТИЖЕНИЯ
ui/hub/achievements_panel.gd (вкладки ДОСТИЖЕНИЯ/СТАТИСТИКА, медали ui/achievement_badge.gd), плитка в HubMenu (6 колонок).
Событие недели: quests/weekly_events.tres (WeeklyEventList/WeeklyEventData: zombie+zombie_chance, coin_multiplier,
испытание challenge_*), GameState.get_week (с понедельника), get_weekly_event (по кругу), _weekly (week/progress/claimed),
claim_weekly; MissionManager._weekly — свой зомби в _pick_zombie_type и монеты в _event_value; карточка в DailyPanel.
Код сохранения: GameState.export_save_code/import_save_code ("DZ1-md5-base64(gzip JSON)"), вкладка настроек СОХРАНЕНИЕ
(копировать в буфер, вставить, загрузка в два нажатия и только в убежище). Облако Google Play Games — на этапе релиза.
Картинки: промпты — docs/ART_PROMPTS.md. Главы: story/art/<id главы>.jpg, prologue.jpg, epilogue.jpg (1280×720, JPG q85) —
StoryPanel.art_for(id): фон рассказа (затемнение 0.72) и картинка сверху досье в CampaignPanel; нет файла — как раньше.
Магазин: store/ (.gdignore, в игру не попадает) — feature_graphic.png 1024×500 для Google Play.
Карточки локаций: ui/hub/locations/loc_<локация>.jpg (960×540) — MissionSelect.location_art (по сцене уровня, набег — loc_shelter),
сверху досье миссии на КАРТЕ ЗАРАЖЕНИЯ; нет файла — без картинки.

Развитие убежища: base/shelter_state.gd (ShelterState — GameState.shelter, сохранение "shelter", сигнал
GameState.shelter_changed), параметры base/shelter_config.tres (ShelterConfig). Уровни ЛАГЕРЬ/ДВОР/ФОРТ/БАЗА/КРЕПОСТЬ
(монеты + лом): полуразмер двора 16/20/20/22.8/22.8 (кратно контейнеру 5.71 — hub.gd двигает Room/Floor, Room/Bounds и
Props/Outside, HubYard и HubCamp пересобираются), места для жильцов (больше — «тесно», потолок настроения ниже), часы кассы.
Жильцы = спасённые в сюжете (не меньше 2) + позванные по радио (recruit). Провизия (ящики): обед раз в день «НАКОРМИТЬ»
(ящик кормит 5, со столовой 8), день без обеда — настроение −20; провизия — покупка в окне БАЗА, победа (MissionManager →
add_mission_food, строка в итогах), огород +4/день. Настроение 0–100, потолок = 50 + уют (comfort построек и обустройства);
≥ 75 — награда за миссии ×1.1 (get_reward_multiplier). Касса лагеря: монет в час (база + люди) × настроение × генератор,
копится до часов уровня (_bank_income перед сменой скорости). Новые постройки (BuildingData.builder/hub_position/
required_level/comfort): garden, watchtower (набег — tower_raid_kit), radio, generator (+25% кассы, гирлянды), canteen.
Обустройство: base/decor_list.tres (DecorList из DecorData: zone, price, comfort, required_level, builder, position, yaw) —
15 вещей (клумбы, гирлянды, шезлонги, спортуголок, качели, ёлка, мангал, душ, баскетбол, автоматы, бар, бильярд,
бассейн, ветряк, кинотеатр). Сборщики моделей — hub/hub_decor.gd (HubDecor.build: модели Kenney через PropBatch и
примитивы, возвращают места жильцов {pos, yaw, seated}). Во дворе всё ставит hub/hub_base.gd (HubBase): постройки и
обустройство (пересборка по подписи набора), жильцы сверх лагеря (HubCamp.SHOWN_IN_CAMP) на местах, лимит по
Settings.get_detail_tier, двое гуляют по STROLL_PATH; кухня «НАКОРМИТЬ» (KITCHEN), касса «ЗАБРАТЬ» (CASH_BOX, сундук),
штабель ящиков провизии, котёл на костре после обеда. HubCamp: табличка с настроением, жалобы голодных, cheer() после обеда.
BaseVisuals ставит в слоты BaseBuildings только постройки без builder. HubHUD подключает Interactable, созданные позже
(node_added). Окно БАЗА — вкладки УБЕЖИЩЕ/ПОСТРОЙКИ/ОБУСТРОЙСТВО/МАСТЕРСКАЯ/ГАРАЖ; плитка БАЗА подсвечена, если голодны
или касса полна (needs_attention). Достижения shelter_level (record), camp_meal, decor_buy, camp_recruit.
Отладка: F10 в debug — убежище на максимум. Тест: tools/validate/shelter_test.tscn (логика и сборка на всех уровнях,
сохранение игрока возвращает).
Напоминания (уведомления Android): автозагрузка Reminders (autoload/reminders.gd) поверх плагина Notification Scheduler 6.0
(Godot Mobile Plugins, MIT; ставит пользователь из AssetLib в addons/NotificationSchedulerPlugin, нужна сборка Gradle) —
вызовы только динамические (load скрипта + call), без плагина/не на Android ничего не делает. Свернули игру
(APPLICATION_PAUSED/WM_CLOSE_REQUEST) — ставит: касса лагеря полна, завтра 12:00 награда дня и обед, набег
(GameState.get_raid_time), «соскучились» через 3 и 7 дней в 18:00; ночь 22–10 переносит на утро, не чаще раза в 1.5 ч;
вернулись — снимает (cancel по IDS). Тексты — MESSAGES (ключи перевода). Значки: assets/NotificationSchedulerPlugin/android/
drawable-*/ic_deadzone_small.png (белый череп) и drawable-xxhdpi/ic_deadzone_large.png (иконка игры) — плагин при экспорте
копирует их в android/build/res (из pck исключены). Разрешение POST_NOTIFICATIONS — один раз (флаг notifications_asked) в
убежище после первой победы (HubHUD). Settings.notifications — вкладка СЮЖЕТ.
Соцсети: ui/social/social_links.tres (SocialLinkList из SocialLink: id, title, description, url, reward, color, icon —
ui/social/icons/*.svg) — YouTube, Instagram, Telegram по 300 монет. GameState.open_social (OS.shell_open + время перехода),
can_claim_social (через claim_delay после перехода), claim_social, get_social_reward_left; сохранение "socials"
(visited/claimed/prompt_time/prompts). Окно ui/hub/social_panel.gd (SocialPanel: ПОДПИСАТЬСЯ → ЗАБРАТЬ +N), плитка СОЦСЕТИ
в HubMenu (значок ui/hub/icons/social.svg), напоминание HubHUD._offer_social (после prompt_min_wins побед, раз в
prompt_interval_days, не больше prompt_max; перешёл хоть в одну соцсеть — больше не спрашивает никогда, плитка пишет «ЗАБЕРИ НАГРАДУ!»), кнопки в настройках (ПРОЧЕЕ). Подписку проверить нельзя — награда за переход.
Экспорт Android: плагин редактора addons/deadzone_export (DeadZoneAndroidExport, включён в editor_plugins) вставляет в манифест
<uses-permission … tools:node="remove"> для REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, SCHEDULE_EXACT_ALARM, USE_EXACT_ALARM
(их приносит Notification Scheduler; Google Play придирается) — android/build/AndroidManifest.xml руками не правится.
Релиз: store/RELEASE.md (пошагово: экспорт AAB, политика, анкеты Play Console — возрастной рейтинг, безопасность данных AdMob,
закрытый тест 12×14), store/listing.md (тексты ru/en), store/privacy_policy.md (ru/en; опубликована — SocialLinkList.privacy_url, кнопка ПОЛИТИКА КОНФИДЕНЦИАЛЬНОСТИ в настройках ПРОЧЕЕ),
store/screenshots/ (7 шт. 1920×1080, сняты в Godot). version/name 1.0.0, code 1. Label3D вывесок LevelDressing — double_sided = false.
Трейлер: tools/trailer/ (README.md) — trailer_clip.tscn снимает клипы Movie Maker'ом (фильм, бой с автонаведением и подтягиванием
зомби, облёт убежища; язык ru/en — VoiceOver._language), make_cards.py — титры и заставки, build.py — сборка ffmpeg с переходами
и музыкой CC0. Готовые ролики DeadZone_trailer_ru/en.mp4 (47 с, 1080p) в git не хранятся.
Ролики YouTube: tools/trailer/shorts.py + shorts_edits.py (Shorts на 14 дней, монтаж в такт музыке), longform.py (пролог, обзор
1080p), trailer_clip.gd — режимы drive, hub <уровень> <камера>, опции боя boss@/spawn=/deploy/hold; план и тексты — store/youtube_plan.md.
Скин «РАЗРАБОТЧИК» (player/skins/hero.tres, бесплатный, второй в SKIN_PATHS): models/characters/hero/Characters_Hero.gltf +
Hero_Atlas.png — перекраска Characters_Matt по фото (кожа светлее, без бороды и шрама, пышные чёрные волосы, белая рубашка
с длинными рукавами, тёмно-синие брюки); пересобрать — python3 tools/make_hero_skin.py. trailer_clip: опция skin=<id>.

Онлайн (по интернету): автозагрузка Account (autoload/account.gd) — Supabase (online/online_config.tres: supabase_url,
anon_key, STUN/TURN): вход по почте кодом (/auth/v1/otp → /auth/v1/verify), ник и player_id (таблица profiles),
сессия в user://account.cfg; облачное сохранение (таблица saves, код GameState.export_save_code; Account.auto_backup
из hub.gd раз в 15 мин, Settings.cloud_backup; кнопки в настройках СОХРАНЕНИЕ); online/crash_reporter.gd (флаг
user://running.flag, лог прошлого запуска → crash_reports, Settings.crash_reports; project.godot file_logging).
Схема — docs/supabase_schema.sql, инструкция — docs/ONLINE_SETUP.md. Комнаты: online/online_room.gd (OnlineRoom — WebRTC,
плагин addons/webrtc 1.1.0: macOS + Android arm64; Linux-библиотеки только локально), сигналинг
online/realtime_channel.gd (Supabase Realtime Broadcast, Phoenix v1), код из 5 знаков; хост — peer 1.
Net.host_online/join_online, Net.room_code, is_online_room; Net.PROTOCOL = 7 (в _rpc_register — player_id).
Лобби: вкладки ПО WI-FI / ОНЛАЙН (LobbyPanel._tab). Тест без сервера: tools/validate/online_test.tscn.
Обвесы: WeaponManager._get_gun_geometry — кончик ствола/верх/низ по вершинам вью-модели (muzzle_position у SMG,
винтовки, AWM указывал на приклад; вспышка тоже берёт кончик, если muzzle_position дальше 20% длины).
Звуки: взмах ближнего боя (GameSounds.melee_swings, если у оружия нет fire_sound), шаги по поверхностям
GameSounds.get_footsteps — метаданные footstep_surface (grass/snow/metal) у коллайдера пола или корня уровня;
синтез — tools/sfx/make_sfx.py. Сохранение подписано (sha256 + соль, ключ "sig" первым), копия user://save.json.bak.
Друзья и уровни: player/player_level.gd (PlayerLevel — XP_PER_EVENT, xp_to_next, награда reward_for, MAX_LEVEL 100),
GameState.xp / add_xp / get_level, сигналы xp_changed, level_changed (плашка AchievementToast «НОВЫЙ УРОВЕНЬ!», id level_N);
старые сохранения — опыт по _stats. Значок ui/level_badge.gd (LevelBadge) в верхней строке убежища. Окно ui/hub/friends_panel.gd
(FriendsPanel, плитка ДРУЗЬЯ): поиск по ID/нику, заявки, «В СЕТИ», «ИГРАТЬ ВМЕСТЕ» (код комнаты друга-хоста → HubHUD
открывает лобби ОНЛАЙН и Net.join_online). Account: search_players, get_friends/add_friend/accept_friend/remove_friend (RPC),
_send_presence раз в минуту (level, room_code; last_seen ставит триггер), friends_unavailable — сервер без
docs/supabase_friends.sql. Ник только A–Z, 0–9, _ (Account.filter_nickname; старый ник с кириллицей → NEED_NICKNAME).
Почта: Brevo SMTP в Supabase, шаблон docs/supabase_email_code.html ({{ .Token }}), вход — 6 цифр из письма.
Графика «реализм» (Settings.realism, Realism.Level ВЫКЛ/ОБЫЧНАЯ/МАКСИМУМ; пресеты качества: низкое — выкл, среднее — обычная,
высокое — максимум; вкладка ГРАФИКА «РЕАЛИСТИЧНАЯ ГРАФИКА»): effects/realism.gd (Realism — ребёнок автозагрузки Settings,
получает node_added). Пост-обработка effects/shaders/post_process.gdshader (canvas_item, hint_screen_texture, CanvasLayer -50 —
под интерфейсом): экспозиция, S-кривая, насыщенность, холодные тени/тёплые света, виньетка; на максимуме — резкость (больше при
render_scale < 1), зерно, цветные края. Поверхности effects/shaders/surface_detail.gdshader: простые StandardMaterial3D без текстур
у CSG и BoxMesh/PlaneMesh/CylinderMesh/PrismMesh (не QuadMesh, не у Player, не в SubViewport) → мировой трипланарный шум и грязь
у земли (ground_y 0); один ShaderMaterial на исходный (meta realism_shader), CSG без материала — бетон; меняется при появлении ноды
(со следующей миссии). Glow окружения — только на максимуме (исходное в meta realism_glow).
Снимки для сравнения графики: tools/validate/look_shot.tscn (xvfb-run … --rendering-driver opengl3 … -- <сцена> <реализм> <png> [поворот]).
Стрельба: WeaponManager — подброс/крен модели (_kick_rot, KICK_*; в осях камеры поверх поворота модели), толчок FOV (_fov_kick),
лёгкая тряска (Player.shake), отставание от поворота камеры (_look_sway); Impacts: spawn_tracer (летящий отрезок, у дробовика 2 на
выстрел), spawn_shell (гильзы в масштабе вью-модели), spawn_hole (следы пуль на StaticBody/CSG, пул 40 в текущей сцене).
PlayerBody.get_muzzle_position — трассеры от 3-го лица.
Интерфейс: ui/xp_bar.gd (XpBar — полоска опыта в итогах миссии, play(from, to)), ui/scene_fader.gd (SceneFader.change_to_file /
reload — затемнение при смене сцены; GameState.start_mission, MissionHUD, GameMenus).
Серии убийств: MissionManager (STREAK_WINDOW 3 с, пороги STREAK_STEPS — «СЕРИЯ ×N», очки, событие kill_streak = 25 XP,
рекорд best_streak → достижения kill_streak_10/25), «Лучшая серия» в итогах.
Гостевой аккаунт: Account.ensure_guest (при запуске, call_deferred; повтор — открыли ОНЛАЙН) → sign_in_guest: POST /auth/v1/signup
{"data":{}} (анонимный вход Supabase, включить Allow anonymous sign-ins), профиль Survivor<1000–99999> (занят — другое число),
is_guest из user.is_anonymous. auto_guest = false после ручного «ВЫЙТИ» (в форме входа есть «ИГРАТЬ БЕЗ ПОЧТЫ»). Привязка почты:
request_link_code → PUT /auth/v1/user {email} (письмо Change Email Address с {{ .Token }}), verify_link_code → /auth/v1/verify
type email_change; почта занята (email_exists) → link_conflict_email, кнопка «ВОЙТИ В АККАУНТ …» (switch_to_email). LobbyPanel:
карточка ГОСТЕВОЙ АККАУНТ (_build_link_email), выход гостя — второе нажатие «ТОЧНО? ГОСТЬ ПРОПАДЁТ».
