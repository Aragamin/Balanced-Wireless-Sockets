# Balanced Wireless Sockets

A UE4SS mod for **The Last Caretaker** that extends the connection range for newly built wireless wall sockets from **5 to 50 meters**.

- Building a socket still uses its standard recipe. When a newly built electric, gas, water, or fuel socket connects to its partner, the mod takes the matching cable from your backpack. The cost is one unit per meter of straight-line distance between the ports, rounded up to a whole unit. Data sockets get the increased range at their standard construction cost.
- When the build preview finds one eligible partner, it shows the estimated cost using the localized cable name, with English as a fallback. A red `10 / ≈ 12` means you have 10 units and need about 12.
- The cable cost is stored in the save. Dismantling either socket in a paid pair refunds the recorded amount to your backpack once, provided the other socket is loaded.
- Existing pairs keep their saved partners on load. Automatic connections between two previously built, unpaired sockets still use the standard 5-meter range.

## Installation

1. Install a compatible version of UE4SS with the `EngineTick` hook enabled. Tested with UE4SS `4.0.0` (`30afe5ff`) on The Last Caretaker `0.11.0.655540` (Steam build `27024100`). [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS)
2. Download the `BalancedWirelessSockets` installation ZIP. [GitHub Releases](https://github.com/Aragamin/Balanced-Wireless-Sockets/releases)
3. Close the game and extract the `BalancedWirelessSockets` folder into `Voyage/Binaries/Win64/ue4ss/Mods/` inside the game's installation directory. The mod folder should contain `enabled.txt` and `Scripts/main.lua`.

## Console commands

- `bws_payment` reports whether cable payment is active.
- `bws_quote` shows the distance between the ports and the estimated cable cost for a nearby wireless pair.
- `bws_quote status` shows the range and pairing state of a nearby wall socket.
- `bws_quote cable` shows how much cable a nearby standard connection used, its length, and the straight-line distance between its ends.

## По-русски

Мод увеличивает дальность соединения при строительстве настенных розеток **с 5 до 50 м**.

- Рецепт строительства остаётся обычным. Когда новая электрическая, газовая, водяная или топливная розетка соединяется с другой, мод списывает из рюкзака кабель нужного типа. Расход — одна единица кабеля за метр по прямой между портами с округлением вверх. Например, на 20 м нужно 20 единиц, а на 20,5 м — 21. Для розеток данных действует та же дальность, и достаточно обычного рецепта.
- Когда рядом есть ровно одна подходящая розетка, в предпросмотре появляются примерный расход и название кабеля на языке игры. Если перевод недоступен, используется английское название. Красная надпись `10 / ≈ 12` означает, что в рюкзаке есть 10 единиц, а потребуется около 12.
- Количество списанного кабеля записывается в сохранение. При демонтаже любой из двух розеток мод один раз возвращает это количество в рюкзак, если вторая розетка загружена в мире.
- При загрузке существующие пары сохраняют исходные связи. Для автоматического соединения двух уже построенных свободных розеток по-прежнему действует обычная дальность 5 м.

Для установки нужна совместимая сборка UE4SS с включённым хуком `EngineTick`. Скачайте ZIP-архив мода, закройте игру и распакуйте папку `BalancedWirelessSockets` в `Voyage/Binaries/Win64/ue4ss/Mods/` внутри папки игры. [Релизы на GitHub](https://github.com/Aragamin/Balanced-Wireless-Sockets/releases)
