# Balanced Wireless Sockets

A UE4SS mod for **The Last Caretaker** that extends the connection range for newly built wireless wall sockets from **5 to 50 meters**.

- Building a socket still uses its standard recipe. When a newly built electric, gas, water, or fuel socket connects to its partner, the mod takes the matching cable from your backpack. The cost is one unit per meter of straight-line distance between the ports, rounded up to a whole unit. Data sockets get the increased range at their standard construction cost.
- When exactly one partner is in range and eligible, the build preview shows the cable icon, localized name, estimated cost and backpack stock. If you have 42 units and need 49, the panel highlights the shortage in red and shows how many more you need.
- The cable cost is stored in the save. Dismantling either socket in a paid pair refunds the recorded amount to your backpack once, provided the other socket is loaded.
- Existing pairs keep their saved partners on load. Automatic connections between two previously built, unpaired sockets still use the standard 5-meter range.

## Installation

1. Install [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) with the `EngineTick`, `BeginPlay` and `EndPlay` hooks enabled. Version 0.5.0 targets The Last Caretaker `0.12.0.656598` (Steam build `27464364`) with UE4SS `4.0.0` (`30afe5ff`).
2. Download the `BalancedWirelessSockets` installation ZIP. [GitHub Releases](https://github.com/Aragamin/Balanced-Wireless-Sockets/releases)
3. Close the game and install the ZIP using either method.

   - **Vortex.** Enable The Last Caretaker support, choose **Install From File** on the **Mods** page, and select the ZIP. Enable the mod and deploy it. Keep Vortex's mod staging folder on the same drive as the game. [The Last Caretaker Vortex Extension](https://www.nexusmods.com/site/mods/1624)
   - **Manual.** Extract the `BalancedWirelessSockets` folder into `Voyage/Binaries/Win64/ue4ss/Mods/` inside the game's installation directory. The mod folder should contain `enabled.txt` and `Scripts/main.lua`.

## Console commands

- `bws_payment` reports whether cable payment is active.
- `bws_quote` shows the distance between the ports and the estimated cable cost for a nearby wireless pair.
- `bws_quote status` shows the range and pairing state of a nearby wall socket.
- `bws_quote links` counts reciprocal pairs, unresolved references, one-way links and free sockets in the loaded world. An unresolved partner may still be loading.
- `bws_quote cable` shows how much cable a nearby standard connection used, its length, and the straight-line distance between its ends.

## По-русски

Мод увеличивает дальность соединения при строительстве настенных розеток **с 5 до 50 м**.

- Рецепт строительства остаётся обычным. Когда новая электрическая, газовая, водяная или топливная розетка соединяется с другой, мод списывает из рюкзака кабель нужного типа. Расход — одна единица кабеля за метр по прямой между портами с округлением вверх. Например, на 20 м нужно 20 единиц, а на 20,5 м — 21. Для розеток данных действует та же дальность, и достаточно обычного рецепта.
- Если подходит ровно одна розетка, при строительстве видны значок и название кабеля на языке игры, примерный расход и запас в рюкзаке. Если нужно 49 единиц, а в рюкзаке 42, панель покажет красным «Не хватает 7».
- Количество списанного кабеля записывается в сохранение. При демонтаже любой из двух розеток мод один раз возвращает это количество в рюкзак, если вторая розетка загружена в мире.
- При загрузке существующие пары сохраняют исходные связи. Для автоматического соединения двух уже построенных свободных розеток по-прежнему действует обычная дальность 5 м.

Версия 0.5.0 рассчитана на The Last Caretaker `0.12.0.656598` (сборка Steam `27464364`) и UE4SS `4.0.0` (`30afe5ff`) с включёнными хуками `EngineTick`, `BeginPlay` и `EndPlay`. Скачайте [ZIP-архив мода](https://github.com/Aragamin/Balanced-Wireless-Sockets/releases) и закройте игру.

- **Через Vortex.** Включите поддержку The Last Caretaker, на вкладке **Mods** нажмите **Install From File** и выберите ZIP. Включите мод и выполните **Deploy Mods**. Папка Vortex для подготовки модов должна быть на одном диске с игрой. [Расширение Vortex для The Last Caretaker](https://www.nexusmods.com/site/mods/1624)
- **Вручную.** Распакуйте папку `BalancedWirelessSockets` в `Voyage/Binaries/Win64/ue4ss/Mods/` внутри папки игры.

## Команды консоли

- `bws_payment` показывает, активно ли списание кабеля.
- `bws_quote` показывает расстояние между портами ближайшей пары и расчётный расход кабеля.
- `bws_quote status` показывает дальность и состояние связи ближайшей розетки.
- `bws_quote links` считает взаимные пары, односторонние связи, ссылки на незагруженные объекты и свободные розетки. Если вторая розетка ещё загружается, ссылка на неё может временно отображаться как `unresolved`.
- `bws_quote cable` показывает длину обычного кабеля, расход и расстояние между его концами по прямой.
