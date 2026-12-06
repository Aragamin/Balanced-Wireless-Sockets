# Balanced Wireless Sockets

A UE4SS mod for **The Last Caretaker**. Build wireless wall sockets up to **50 metres** apart and spend cable according to the straight-line distance between their ports.

- Electric, gas, water and fuel pairs use one unit of the matching cable per metre, rounded up. Data sockets keep their vanilla recipe and receive the increased range.
- The build preview shows the estimated cost and highlights the shortage in red. Cable is charged when the completed sockets connect. Both sockets still require their vanilla construction parts.
- The game saves the amount paid with the pair. Dismantling either end returns the recorded cable to the backpack once.
- Existing links keep their saved partners. Two unpaired sockets already in the world can still connect within the vanilla 5 m range.

## Installation

1. Install a game-compatible build of UE4SS with its `EngineTick` hook enabled. The mod was tested with UE4SS `4.0.0` (`30afe5ff`) and The Last Caretaker `0.11.0.655540` (Steam build `27024100`). [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS)
2. With the game closed, download `BalancedWirelessSockets-0.4.4.zip` from the [GitHub release](https://github.com/Aragamin/Balanced-Wireless-Sockets/releases/tag/v0.4.4).
3. Extract the `BalancedWirelessSockets` folder into `Voyage/Binaries/Win64/ue4ss/Mods/` inside the game's installation. The installed mod folder should contain `enabled.txt` and `Scripts/main.lua`.

## Console commands

- `bws_payment` reports whether cable payment is active.
- `bws_quote` shows the exact port-to-port distance and estimated cost for a nearby wireless pair.
- `bws_quote status` shows the nearest wall socket's range and pairing state.
- `bws_quote cable` compares the recorded cost and length of a nearby ordinary cable.

## По-русски

Мод увеличивает дальность настенных розеток до 50 м. Электрические, газовые, водяные и топливные пары при сопряжении расходуют кабель своего типа по прямому расстоянию между портами. Например, на 20 м нужно 20 единиц кабеля, а на 20,5 м — 21. Розеткам данных хватает обычного рецепта.

Предпросмотр использует локализованное название кабеля. Красная запись вида `10 / ≈ 12` означает, что в рюкзаке 10 единиц и требуется около 12. При демонтаже одного из концов оплаченной пары возвращается сохранённое количество кабеля.

С установленным UE4SS распакуйте папку `BalancedWirelessSockets` из ZIP релиза в `Voyage/Binaries/Win64/ue4ss/Mods/` при закрытой игре.