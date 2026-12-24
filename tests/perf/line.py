"""Build a preview experiment from the verified regular package."""
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZIP_DEFLATED
import sys
from lupa.lua54 import LuaRuntime

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent))
import package

scripts = "BalancedWirelessSockets/Scripts/"
base = package.ROOT / "dist/BalancedWirelessSockets-0.6.0.zip"
target = base.with_name(base.stem + "-line.zip")
with ZipFile(base) as z:
    data = {n: z.read(n) for n in z.namelist()}
    for name, contents in data.items():
        assert contents == (package.ROOT / "src" / name).read_bytes()

def change(module, old, new):
    name = scripts + module + ".lua"
    text = data[name].decode("utf-8").replace("\r\n", "\n")
    assert text.count(old) == 1, old
    data[name] = text.replace(old, new).encode("utf-8")

data[scripts+"bws_line.lua"] = (here / "line.lua").read_bytes()
change("main", 'local version = "0.6.0"', 'local version = "0.6.0-line"')
change("bws_placement", 'require("bws_preview")', 'require("bws_line")')
change("bws_placement", 'preview.show(component, entry, cached, log)',
       'preview.frame(component, entry, limit, now, cached)')
del data[scripts+"bws_preview.lua"]

with TemporaryDirectory(dir=target.parent) as temp:
    archive = Path(temp)/target.name
    with ZipFile(archive, "w", ZIP_DEFLATED) as z:
        for name, content in data.items():
            z.writestr(name, content)
    with ZipFile(archive) as z:
        assert z.testzip() is None
        assert data == {n: z.read(n) for n in z.namelist()}
        z.extractall(temp)
    folder = Path(temp)/package.MOD
    lua = LuaRuntime()
    lua.globals().package.path = (folder/"Scripts/?.lua").as_posix()
    lua.execute((here / "line_check.lua").read_text(encoding="utf-8"), name="@line_check.lua")
    lua = LuaRuntime()
    lua.globals().package.path = (folder/"Scripts/?.lua").as_posix()
    fixture = (here.parent / "card.lua").read_text(encoding="utf-8").split("\ntick()\n", 1)[0]
    lua.execute(fixture + """
        local original, rendered = StaticFindObject, 0
        local cdo = object({Range=5000, ConnectionLineMaterial=object()})
        local drawer = object()
        function drawer:DrawVoyageLine(a,b,m)
            assert(a.X==0 and b.X==4900 and m==cdo.ConnectionLineMaterial)
            rendered=rendered+1
        end
        entry.defaultPath="mock"
        function StaticFindObject(path)
            if path=="mock" then return cdo end
            if path:find("DrawingSubsystem") then return object() end
            if path:find("SubsystemBlueprintLibrary") then
                return object({GetWorldSubsystem=function() return drawer end})
            end
            return original(path)
        end
        local partner = object({K2_GetActorLocation=function() return {X=4900,Y=0,Z=0} end})
        placement.findPlan = function(_,_,_,_,_,limit)
            assert(limit==5000)
            return {partner=partner, count=49, lineTarget=partner:K2_GetActorLocation()}
        end
        for i=1,120 do tick(1/60) end
        assert(cdo.Range==500 and rendered==120 and #failures==0)
        cursor.CanPlace=false
        tick()
        assert(cdo.Range==5000 and rendered==120)
        print("Packaged builder kept the full quote range and restored the stock preview")
    """, name="@line_hud.lua")
    archive.replace(target)
print("Verified", target.name)
