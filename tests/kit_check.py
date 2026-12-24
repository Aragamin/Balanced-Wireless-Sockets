"""Use the local Kit service in an isolated Lua VM. No game process required."""
from argparse import ArgumentParser
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
from lupa.lua54 import LuaRuntime

tests = Path(__file__).resolve().parent
parser = ArgumentParser()
parser.add_argument("archive", type=Path)
parser.add_argument("host", type=Path, help="Local CaretakerKit mod directory")
args = parser.parse_args()

with TemporaryDirectory() as folder, ZipFile(args.archive) as z:
    dest = Path(folder)
    for member in z.namelist():
        if member.startswith("BalancedWirelessSockets/Scripts/") and member.endswith(".lua"):
            z.extract(member, dest)
    module = dest/"BalancedWirelessSockets"
    for name in ("service", "shortcut_keys"):
        source = args.host/"Scripts"/"caretakerkit"/f"{name}.lua"
        target = dest/"caretakerkit"/source.name
        target.parent.mkdir(exist_ok=True)
        target.write_bytes(source.read_bytes())
    for initial, updated in [(100, 135), (135, 10), (10, 200), (200, 100)]:
        lua = LuaRuntime()
        lua.globals().package.path = f"{module.as_posix()}/Scripts/?.lua;{dest.as_posix()}/?.lua"
        check = lua.execute("""
            local initial, updated = ...
            local shared, poll = {}
            ModRef = {
                GetSharedVariable=function(_,k) return shared[k] end,
                SetSharedVariable=function(_,k,v) shared[k]=v end,
            }
            function LoopInGameThreadWithDelay(_,fn) poll=fn; return true end
            local wire=require("bws.vendor.CaretakerKitClient")._wire
            local host=require("caretakerkit.service").new(wire,{
                version="1.5.0", protocols="1", features=wire.features, log=function() end,
            })
            host:pump()
            return function(current)
                assert(poll and current()==initial*100, "initial range or Kit registration failed")
                for i=1,5 do poll(); host:pump() end
                local sdk=require("bws.vendor.CaretakerKitClient")
                local locale=require("bws_locale")
                local find, now, culture, reads=StaticFindObject, os.time(), nil, 0
                os.time=function() return now end
                function StaticFindObject(path)
                    if path=="/Script/Engine.Default__KismetInternationalizationLibrary" then
                        reads=reads+1
                        return {GetCurrentLanguage=function() return culture end}
                    end
                    return find(path)
                end
                for _,lang in ipairs(sdk._menuEntry.locales) do
                    culture=lang[1]
                    now=now+1
                    for i=1,3 do poll(); host:pump() end
                    local text=assert(locale.catalogs[culture])
                    local page=host.clients.BalancedWirelessSockets.settings.sockets
                    local slider=page.byId.range
                    assert(page.label==text.group, culture.." group: "..tostring(page.label))
                    assert(slider.label==text.range and slider.hint==text.hint, culture.." slider")
                    assert(#page.fields==1 and tonumber(slider.value)==initial and current()==initial*100)
                end
                assert(reads==#sdk._menuEntry.locales)
                -- A stationary Kit client reads only the language, once per SDK second.
                local lookup, scan=FindAllOf, FindFirstOf
                local unexpected=0
                FindAllOf=function() unexpected=unexpected+1 end
                FindFirstOf=FindAllOf
                local langAPI=StaticFindObject
                function StaticFindObject(path)
                    if path~="/Script/Engine.Default__KismetInternationalizationLibrary" then
                        unexpected=unexpected+1
                    end
                    return langAPI(path)
                end
                for second=1,120 do
                    now=now+1
                    for i=1,10 do poll(); host:pump() end
                end
                assert(unexpected==0 and reads==#sdk._menuEntry.locales+120)
                StaticFindObject,FindAllOf,FindFirstOf=find,lookup,scan
                local entry=assert(host.clients.BalancedWirelessSockets)
                assert(entry.category.id=="wiring" and entry.icon.preset=="power")
                local group=assert(entry.settings.sockets)
                assert(group.status=="ready" and group.byId.range)
                local field=group.byId.range
                assert(field.widget=="slider" and field.unit=="meter" and field.integer=="1")
                assert(tonumber(field.min)==10 and tonumber(field.max)==200 and tonumber(field.step)==5)
                assert(tonumber(field.default)==100 and tonumber(field.value)==initial)
                assert(field.hint and #field.hint>0 and not field.description)
                local result
                assert(host:applySettings(entry.id,"sockets",entry.owner,group.gen,group.revision,
                    {range=tostring(updated)},function(status) result=status end))
                for i=1,5 do host:pump(); poll() end
                assert(result=="ok",tostring(result))
                assert(current()==updated*100, "stale class default")
                ModRef.OnUnload()
                host:pump()
                assert(not host.clients.BalancedWirelessSockets)
            end
        """, initial, updated)
        log = lua.execute((tests/"perf/world.lua").read_text(encoding="utf-8"),
                          40, True, 120, True, 6000, True, False, check)
        assert "Caretaker Kit range setting registered" in log
        assert f"RangeMeters={updated}" in (module/"Config.ini").read_text()
        print(f"Kit service + packaged mod: {initial} -> {updated} m, 14 languages, disk and live range OK")
