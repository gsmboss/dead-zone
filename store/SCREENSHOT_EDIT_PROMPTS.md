# Промпты для правки скриншотов Google Play (store/screenshots/)

Это промпты не для новых картинок, а для **правки готовых скриншотов** в нейросети, которая редактирует фото
(ChatGPT / GPT Image, Gemini «Nano Banana», Photoshop Generative Fill). Загружаешь скриншот, вставляешь
промпт. Промпты на английском — так нейросети понимают точнее; надписи в кавычках оставлены по-русски.

Важно для Google Play: скриншот должен показывать настоящую игру. Можно добавить кнопки, эффекты, подписи,
но не менять графику на «красивее, чем в игре» — иначе отклонят или будут плохие отзывы.

## Общая приписка (добавляй в конец каждого промпта)

```
Keep the original low-poly game graphics, camera angle, characters and colors exactly as they are.
Do not redraw the scene in a different art style. Keep the existing HUD (health bar top-left,
wave counter top-center, weapon name and ammo top-right). All new UI text in Russian, uppercase,
bold rounded sans-serif font, white with a dark outline. 16:9, 1920x1080, sharp, no watermark.
```

## Кнопки управления (вставляй в промпт, где нужен сенсорный интерфейс)

```
Add a mobile touch-control overlay like a real phone game:
- bottom-left: a virtual joystick — semi-transparent dark circle with a lighter thumb knob;
- bottom-right: a big round red FIRE button with a white bullet icon, around it smaller round
  3D buttons with soft shadows: green jump button (arrow up icon), yellow reload button
  (circular arrows icon), blue weapon-switch button (two arrows icon), a purple aim button
  labeled "ПРИЦЕЛ" (crosshair icon), an orange grenade button with a small "3" badge;
- top-right corner: small square buttons "II" (pause) and "СУМКА" (backpack icon);
- a thin white dynamic crosshair in the center of the screen.
Buttons look glossy and slightly 3D (rim highlight, darker side), 70–80% opacity.
```

---

## 01_street.jpg — улица, день

```
Edit this mobile zombie shooter screenshot. [Кнопки управления]. Add action effects:
a bright yellow-orange muzzle flash at the end of the player's rifle, two thin glowing tracer lines
flying from the rifle towards the zombies, a few small brass shell casings in the air on the right
of the player, red blood splash on the nearest green zombie, a small white X hit marker around
the crosshair. Add a big announcement text in the upper middle: "СЕРИЯ ×5!" in orange with glow.
Make the sky a bit warmer (late afternoon) and add soft long shadows. [Общая приписка]
```

## 02_night_headshot.jpg — ночь, хедшот

```
Edit this night city screenshot. [Кнопки управления]. Make the scene a bit brighter and more readable
(raise shadows slightly, keep it night). Add: a car headlight beams on the asphalt, orange street-lamp
glow, a zombie in the center with a red blood burst from the head, muzzle flash and one tracer line from
the player's gun to that zombie. Keep the "ХЕДШОТ!" popup with the skull, add "×2" next to it.
Add subtle red damage glow on the left screen edge with a small red arrow pointing left (an attacker
on the left). [Общая приписка]
```

## 03_mountain_tank.jpg — перевал, танк

```
Edit this snowy mountain-pass screenshot. [Кнопки управления]. Replace the heavy orange tint with
a clear cold sunset: blue-grey snow, warm orange sky only near the horizon. Add falling snow particles.
The big brute zombie in the center: add a red boss health bar at the top center under the wave
counter with the label "ТАНК", blood hits on its chest, the player's AWM sniper rifle with a strong
muzzle flash. Add the text "+45 XP" floating near the zombie in green. [Общая приписка]
```

## 04_harbor.jpg — порт, маяк

```
Edit this harbor/lighthouse screenshot. [Кнопки управления]. Make it dawn: soft pink-orange sky,
light fog over the water, the lighthouse light beam visible. Add 4–5 more low-poly zombies walking
along the pier towards the player, a shotgun blast — wide muzzle flash with several short tracer
lines spreading out, one zombie knocked back with blood splash. Top-center announcement:
"ВОЛНА 2 — ОНИ ИДУТ С ПРИЧАЛА!" in yellow. [Общая приписка]
```

## 05_shelter.jpg — убежище

```
Edit this shelter hub screenshot (no combat, no fire buttons). Add the hub menu UI on top:
top-left a round "☰ МЕНЮ" button, next to it "СЮЖЕТ" and "ЕЖЕДНЕВНО" with a small red "!" badge,
top-right a coin counter with a gold coin icon "12 450" and a player level badge "УР. 14".
Bottom-left the virtual joystick, bottom-right a big green interaction button "МИССИИ".
Make the evening lights warmer: string lights glowing, lamp posts on, soft golden hour sky.
Keep the DEAD ZONE title in the sky. [Общая приписка]
```

## 06_camp.jpg — лагерь спасённых

```
Edit this survivors camp screenshot. Evening atmosphere: dark-blue sky, warm orange campfire light on
people's faces and the fence, sparks rising from the grill, glowing string lights. Add a speech bubble
above one survivor with the text "КОФЕ ЕСТЬ? А ЕСЛИ НАЙДУ?" and a big green button bottom-right
"ПОГОВОРИТЬ". Keep the labels "СПАСЁННЫЕ", "В ЛАГЕРЕ: 22 ЧЕЛОВЕКА", "КАССА ЛАГЕРЯ". Remove the
large out-of-focus player head in the bottom-right corner. [Общая приписка]
```

## 07_lounge.jpg — зона отдыха и гараж

```
Edit this lounge and garage screenshot. Make it evening: warm lamps on, TV screen glowing with
a zombie image, neon purple underglow under the pickup truck in the garage, the arcade machines'
screens lit. Add a small UI card in the top-right: "ГАРАЖ — ТЮНИНГ, ПОКРАСКА, НЕОН". Bottom-right
a big button "СЕСТЬ" with a sofa icon. Remove the pipes and tires in the bottom-left foreground so the
furniture is better visible. [Общая приписка]
```

---

## Подписи поверх скриншотов (по желанию)

Если хочешь скриншоты с крупной рекламной подписью (так делают топовые игры):

```
Add a bold caption banner across the top 18% of the image: dark red-to-black gradient strip with
a torn-paper bottom edge, big white uppercase text "<ПОДПИСЬ>", small blood drips from the letters.
Shift the game picture down slightly so the HUD is not covered.
```

Подписи: 01 «ВЫЖИВИ В ГОРОДЕ МЁРТВЫХ», 02 «ХЕДШОТЫ И НОЧНЫЕ ОХОТЫ», 03 «БОССЫ И ТАНКИ»,
04 «30 ГЛАВ СЮЖЕТА», 05 «СВОЁ УБЕЖИЩЕ», 06 «СПАСАЙ ЛЮДЕЙ», 07 «МАШИНЫ, ТЮНИНГ, ОТДЫХ».

English: 01 "SURVIVE THE DEAD CITY", 02 "HEADSHOTS & NIGHT HUNTS", 03 "BOSSES & TANKS",
04 "30-CHAPTER STORY", 05 "BUILD YOUR SHELTER", 06 "RESCUE SURVIVORS", 07 "CARS, TUNING, CHILL".

Готовые картинки клади обратно в store/screenshots/ (1920×1080, JPG).
