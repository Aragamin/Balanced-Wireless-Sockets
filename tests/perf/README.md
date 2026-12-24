# Background socket profiling

## Building the regular ZIP

Run `python -B tests/package.py` from the repository root with Python 3 and lupa.lua54. Use the resulting versioned ZIP without the `-perf` suffix for regular play. The packager reads the shipping files directly from src, checks for profiling code, runs every top-level Lua test against the extracted archive and verifies that the profiler command is absent and the idle scheduler is quiet. The diagnostic packager instruments copies of main.lua and bws_paid_build.lua in memory. Keep diagnostic ZIPs out of public releases.

## In-game test for 0.6.0-perf

Use a separate test world with saves backed up. Check the version and diagnostic startup messages in UE4SS.log. Let the world settle for 10 seconds, run `bws_perf hooks`, close the console and repeat a 20-second route twice. Choose a route where objects load and unload. Keep weather and movement comparable. Record frame times independently.

The first 20 seconds use the original exact class lookup (`fullNames`). The next 20 seconds apply the native class filter before exact matching (`classFilter`). Both phases use the event scheduler. The command stops automatically. Compare BeginPlay and EndPlay separately by call count, time per call and peak. The `filtered` count records early exits for unrelated actors. A run with few callbacks or different workloads is inconclusive. Hook measurements include Lua instrumentation overhead and may overlap with other timings.

### Historical polling comparison

Only use `bws_perf compare` to investigate the original periodic hitch.

The diagnostic build replays the test.2 polling schedule for 20 seconds (`mode=control`), then observes the event scheduler alone for 20 seconds (`mode=events`). It prints both summaries and details to UE4SS.log automatically. Keep the log before restarting the game. The control uses the same real socket logic, including pairing and payment, as the event phase. It is a scheduler comparison within one build. The first phase can produce the original hitch. Repeat after streaming finishes if the two parts have different world activity.

For a separate event sample, run `bws_perf start`, perform a build, move or dismantle a socket, then run `bws_perf stop`. Check the HUD, backpack, reloaded pair and single refund separately. `bws_perf` alone reports current totals. Stop, a new recording or changing maps cancels an active comparison. Recording stops at 2048 passes or 32768 lifecycle events in one phase. The log retains up to five slowest passes per phase above 2 ms.

### Reading the results

* `passes`, `total_ms`, `peak_ms` and `over_2ms` describe callbacks queued by main.lua on the game thread. With no events after settling, zero passes is expected. Lua os.clock has platform-dependent resolution. A zero duration can be below timer resolution.
* `stage` partitions the callback. `hooks` covers registration, `player` covers controller and world validation, `default.<kind>` covers each class default, including whether lookup failed (`misses`). `discovery` covers class enumeration. `resolve` is lookup by actor path, `validate` checks identity and world, `guard` checks range fields, `receipts` tracks payment tags and `scan` covers candidate selection and connection. `other` includes bookkeeping. Per-stage peaks are per call.
* `group` and `reason` aggregate the same work by refreshed class and trigger. Do not add them to stage totals. `dominant` is the largest cumulative stage within a slow pass. `offset_ms` uses the same clock as the durations.
* Lookup counters cover direct calls in main.lua only. `global_search_ms` covers FindFirstOf and FindAllOf. `found` counts FindAllOf results including repeated discoveries. The probe does not time the delay queue, rendering, all direct hook bodies or other mods.

After loading, spawning, moving, building or ending play, affected socket groups have up to two follow-up checks. Delayed possession is retried up to 30 times after an event. There is no continuous movement or inventory polling. If an external tool changes placement without firing an observed event, or supplies arrive after retries, `bws_rescan` asks the mod to retry normal pairing in the loaded world. This can spend cable for an eligible new build. Keep it out of the walking test.

## Offline verification

Run from the repository root with Python 3 and lupa.lua54. Use a trusted local copy of the original 0.5.0 release archive.

```powershell
python -B tests/perf/compare.py --baseline BalancedWirelessSockets-0.5.0.zip --seconds 30 --pack
python -B tests/perf/compare.py --previous dist/BalancedWirelessSockets-0.5.1-test.5.zip --seconds 120
```

Omit `--pack` to skip writing diagnostic ZIPs. Use `--previous` with the plain test.5 archive to compare class lookups over 10000 simulated BeginPlay and 10000 EndPlay events. Use `--baseline-only` with the original 0.5.0 ZIP to profile just the release. The diagnostic packager uses instrument.py to add stage markers and prepend probe.lua. A changed or ambiguous hook point stops this build. Regular builds have no control timer or bws_perf command. The optional 0.5.0 baseline supports manual start and stop only.

The harness loads the Lua mod in a fresh VM per case and advances a simulated game-thread queue. It warms up for three simulated seconds, measures idle callbacks, then checks event-driven movement, explicit rescan, late construction, invalidation, map travel and delayed possession. Cases use a single socket class with free sockets 60 m or 12 m apart or paired sockets 2 m apart. The fixture counts GetDistanceTo and GetComponentByClass calls separately. Engine calls are Lua fixtures, so idle counts are reproducible but timings are local to the harness. A separate comparison uses an injected clock with artificial lookup costs to verify stage attribution, cancellation and auto-stop. Run the top-level Lua tests separately, including spatial.lua for nearby sockets and 3D range checks.

## Long socket preview experiment

Run `python -B tests/package.py` and then `python -B tests/perf/line.py`. Only the separate `-line` archive contains the experiment. Keep a backup of your test world.

The separate `-perf` build also carries the developer commands `bws_payment` and `bws_quote` (including `status`, `links` and `cable`). They are excluded from the regular archive.

Aim at a valid second electric socket more than 100 m away with a cable quote visible. Press Ctrl+Alt+L or enter `bws_line test` and hold the preview still for until the last phase finishes without placing it (allow at least 30 seconds if the world clock runs slowly). Four 4-second phases compare the original radius, a 5 m search with no long line, a 5 m search with a line drawn from the existing quote, and the original radius again. The first 0.6 seconds of each phase are excluded. Compare the mean and p95 HUD update intervals in UE4SS.log and check that the cable quote was stable. This measures builder update cadence, not GPU frame time.

Manual commands are `bws_line full`, `bws_line short` and `bws_line cached`. The latter is the initial mode. Only a unique long candidate for a paid socket activates the experiment. Data sockets keep their original preview. The full configured limit still governs quotes, checks and connection attempts.
