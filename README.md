# Balanced Wireless Sockets

A UE4SS mod for **The Last Caretaker** that extends the connection range for newly built wireless wall sockets from **5 to 100 meters** by default.

- Building a socket still uses its standard recipe. When a newly built electric, gas, water, or fuel socket connects to its partner, the mod takes the matching cable from your backpack. The cost is one unit per meter of straight-line distance between the ports, rounded up to a whole unit. Data sockets get the increased range at their standard construction cost.
- When exactly one partner is in range and eligible, the build preview shows the cable icon, localized name, estimated cost and backpack stock. If you have 42 units and need 49, the panel highlights the shortage in red and shows how many more you need.
- For a single eligible partner more than 5 m away, the preview draws the white line to the partner already found for the cable estimate. Data sockets keep the game’s preview.
- The cable cost is stored in the save. Dismantling either socket in a paid pair refunds the recorded amount to your backpack once, provided the other socket is loaded.
- Existing pairs keep their saved partners on load. Automatic connections between two previously built, unpaired sockets still use the standard 5-meter range.

## Installation

1. Install [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) with the `EngineTick`, `BeginPlay` and `EndPlay` hooks enabled. Version 1.0.0 targets The Last Caretaker `0.12.0.656598` (Steam build `27464364`) with UE4SS `4.0.0` (`30afe5ff`).
2. Download the `BalancedWirelessSockets` installation ZIP. [GitHub Releases](https://github.com/Aragamin/Balanced-Wireless-Sockets/releases)
3. Close the game and install the ZIP using either method.

   - **Vortex.** Enable The Last Caretaker support, choose **Install From File** on the **Mods** page, and select the ZIP. Enable the mod and deploy it. Keep Vortex's mod staging folder on the same drive as the game. [The Last Caretaker Vortex Extension](https://www.nexusmods.com/site/mods/1624)
   - **Manual.** Extract the `BalancedWirelessSockets` folder into `Voyage/Binaries/Win64/ue4ss/Mods/` inside the game's installation directory. The mod folder should contain `enabled.txt` and `Scripts/main.lua`.

## Range setting

Choose a distance from **10 to 200 m** in **5 m steps**. The default is **100 m**. The setting is shared across worlds.

With [Caretaker Kit](https://github.com/umanamente/tlc-caretaker-kit), open **Mod Settings → Cables & sockets → Balanced Wireless Sockets**, adjust the **Connection range** slider and select **OK**. The new value applies to new connections immediately. This integration uses the [MIT-licensed Caretaker Kit SDK 1.2.0](src/BalancedWirelessSockets/LICENSE-CaretakerKit).

Without Kit, start the game once, close it, then edit `ue4ss/Mods/BalancedWirelessSockets/Config.ini`. Both methods use the same file. Older values are rounded to the nearest setting on load. Values above 200 m from previous tests are capped at 200 m for new connections. The file stays unchanged until you save a new value. Keep a copy of the file when replacing the whole mod folder.

```ini
[WirelessSockets]
RangeMeters=100
```

Reducing the range does not recalculate existing payments. For long links, check that both sockets are loaded before dismantling. A missing partner can prevent a refund. Data sockets have no cable receipt. Test unusually long links in a separate world before using them in your main save.

The range slider and construction preview follow the game language. Both Spanish variants, Brazilian Portuguese, Simplified Chinese, English, French, German, Italian, Japanese, Polish, Russian, Ukrainian, Finnish and Swedish (Finland) are supported. The builder prefers the game's cable names. Unknown languages fall back to English.

## Manual rescan

- `bws_rescan` retries pairing in the loaded world. Use it after an external tool moves a socket without triggering a build event. A successful new connection can spend cable.

## По-русски

Мод увеличивает дальность соединения при строительстве настенных розеток **с 5 до 100 м** по умолчанию.

- Рецепт строительства остаётся обычным. Когда новая электрическая, газовая, водяная или топливная розетка соединяется с другой, мод списывает из рюкзака кабель нужного типа. Расход — одна единица кабеля за метр по прямой между портами с округлением вверх. Например, на 20 м нужно 20 единиц, а на 20,5 м — 21. Для розеток данных действует та же дальность, и достаточно обычного рецепта.
- Если подходит ровно одна розетка, при строительстве видны значок и название кабеля на языке игры, примерный расход и запас в рюкзаке. Если нужно 49 единиц, а в рюкзаке 42, панель покажет красным «Не хватает 7».
- Если подходит одна розетка дальше 5 м, мод рисует белую линию до уже найденного партнёра. Для розеток данных остаётся штатный предпросмотр.
- Количество списанного кабеля записывается в сохранение. При демонтаже любой из двух розеток мод один раз возвращает это количество в рюкзак, если вторая розетка загружена в мире.
- При загрузке существующие пары сохраняют исходные связи. Для автоматического соединения двух уже построенных свободных розеток по-прежнему действует обычная дальность 5 м.

Версия 1.0.0 рассчитана на The Last Caretaker `0.12.0.656598` (сборка Steam `27464364`) и UE4SS `4.0.0` (`30afe5ff`) с включёнными хуками `EngineTick`, `BeginPlay` и `EndPlay`. Скачайте [ZIP-архив мода](https://github.com/Aragamin/Balanced-Wireless-Sockets/releases) и закройте игру.

- **Через Vortex.** Включите поддержку The Last Caretaker, на вкладке **Mods** нажмите **Install From File** и выберите ZIP. Включите мод и выполните **Deploy Mods**. Папка Vortex для подготовки модов должна быть на одном диске с игрой. [Расширение Vortex для The Last Caretaker](https://www.nexusmods.com/site/mods/1624)
- **Вручную.** Распакуйте папку `BalancedWirelessSockets` в `Voyage/Binaries/Win64/ue4ss/Mods/` внутри папки игры.

## Настройка дальности

Выберите дальность **от 10 до 200 м** с шагом **5 м**. По умолчанию установлено **100 м**. Значение общее для всех миров.

С [Caretaker Kit](https://github.com/umanamente/tlc-caretaker-kit) откройте **Настройки модов → Кабели и розетки → Balanced Wireless Sockets**, передвиньте ползунок **Дальность связи** и нажмите **ОК**. Новая дальность сразу применяется к новым соединениям.

Без Kit запустите игру один раз, закройте её и измените `RangeMeters=100` в разделе `[WirelessSockets]` файла `ue4ss/Mods/BalancedWirelessSockets/Config.ini`. Меню Kit использует тот же файл. Старые значения округляются до ближайшего деления. При загрузке настроек из прошлых тестов дальность свыше 200 м ограничивается 200 м для новых пар. Файл меняется только при сохранении нового значения. При замене папки мода целиком сохраните копию настроек.

Уменьшение дальности не меняет уже списанную сумму. Перед демонтажем длинного соединения убедитесь, что обе розетки загружены. При выгруженном партнёре возврат может не сработать. Розетки Data работают без записи об оплате. Очень длинные соединения сначала проверьте в отдельном мире.

Ползунок и подсказки при строительстве используют язык игры. Поддерживаются все 12 вариантов интерфейса из Steam, а также финский и шведский (Финляндия). Для кабелей в первую очередь используются названия из игры. Если язык не распознан, мод показывает английский текст.

## Повторный поиск

- `bws_rescan` повторяет поиск пар в загруженном мире. Пригодится, если сторонний инструмент перенёс розетку без события строительства. Новое соединение может потребовать кабель.
