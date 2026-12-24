"""Instrument copies of the Lua scripts. Fail if a hook point no longer matches."""
from pathlib import Path


def instrument_end_play(payment: bytes) -> bytes:
    anchor = b"RegisterEndPlayPreHook(protect(onSocketEndPlay))"
    if payment.count(anchor) != 1:
        raise ValueError("Check EndPlay registration")
    return payment.replace(anchor, b'RegisterEndPlayPreHook(paidBuild.measure("EndPlay", protect(onSocketEndPlay)))')


def instrument(main: bytes, optimized: bool) -> bytes:
    text = main.decode("utf-8").replace("\r\n", "\n")

    def change(anchor, replacement):
        nonlocal text
        if text.count(anchor) != 1:
            raise ValueError(f"Check diagnostic hook point {anchor!r}")
        text = text.replace(anchor, replacement)

    if optimized:
        change('RegisterConsoleCommandHandler("bws_rescan",',
               'require("bws_console").register(socketTypes, socketInstanceType, log, paymentStatus)\n'
               '        RegisterConsoleCommandHandler("bws_rescan",')
        text = text.replace("registerPayment, _, availableCable", "registerPayment, paymentStatus, availableCable")
        change("if paymentLoaded then\n    registerPayment,",
               "if paymentLoaded then\n    payment.measure = bwsProbe.measure\n    registerPayment,")
        change("RegisterBeginPlayPreHook(function(context)",
               'RegisterBeginPlayPreHook(bwsProbe.measure("BeginPlay", function(context)')
        change("end)\n    lifecycleReady = true", "end))\n    lifecycleReady = true")
        change("local function lifecycleType(actor)",
               "local function lifecycleType(actor)\n    if bwsProbe.unfiltered then return socketInstanceType(actor) end")
        change("if ok and matches == false then return end",
               "if ok and matches == false then bwsProbe.filtered(); return end")
        for anchor, stage in (
            ("if socketType(socket) ~= entry then return end", "validate"),
            ("if not native.guard(socket, targetRange)", "guard"),
            ("trackSocket(socket)", "receipts"),
            ("collect(StaticFindObject(name), name)", "resolve"),
            ("local sockets = FindAllOf(entry.className)", "discovery"),
            ("local free = scanSockets and scanSockets(group)", "scan"),
            ("local world = playerWorld()", "player"),
        ):
            change(anchor, f'bwsProbe.step("{stage}"); {anchor}')
        change("local function sweep(work)",
               'local function sweep(work)\n    bwsProbe.reason(work.reason)\n    bwsProbe.step("hooks")')
        change("if needed or (work.spawned and work.spawned[entry]) then",
               'if work.defaults or needed or (work.spawned and work.spawned[entry]) then\n'
               '            bwsProbe.step("default." .. entry.kind)')
        change("if valid(default) and type(default.Range)",
               "if not valid(default) then bwsProbe.miss() elseif type(default.Range)")
        change("default.Range = targetRange\n            end",
               'default.Range = targetRange\n            end\n            bwsProbe.step("other")')
        change("local unresolved = refresh(entry, discover)",
               "bwsProbe.group(entry.kind)\n            local unresolved = refresh(entry, discover)\n"
               "            bwsProbe.group(nil)")
        change("scheduleSweep = function(entry, reason)", '''scheduleSweep = function(entry, reason)
    if mapLoading then return end
    pending.reason = pending.reason or reason
    if reason == "control" then
        if entry == socketTypes[1] then pending.defaults = true end
        reason = "retry"
    end''')
        change("mapLoading = true", "mapLoading = true\n        bwsProbe.cancel()")
        change('scheduleSweep(nil, "startup")',
               "bwsProbe.attach(socketTypes, function(entry) return activeWorldAddress and paths[entry] end, scheduleSweep)\n"
               '    scheduleSweep(nil, "startup")')
    else:
        change("scanSockets(group)", 'bwsProbe.step("scan"); scanSockets(group); bwsProbe.step("other")')
    return Path(__file__).with_name("probe.lua").read_bytes() + b"\n" + text.encode("utf-8")
