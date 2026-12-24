"""Build and verify the uninstrumented mod. Run from any directory with lupa."""
from pathlib import Path
from hashlib import sha256
import re
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

from lupa.lua54 import LuaRuntime

TESTS = Path(__file__).resolve().parent
ROOT = TESTS.parent
MOD = "BalancedWirelessSockets"
SOURCE = ROOT / "src" / MOD
SCRIPTS = ("main", "bws_card", "bws_economy", "bws_locale", "bws_native", "bws_paid_build", "bws_placement", "bws_preview", "bws_quote", "bws_settings")
VENDOR = {
    "CaretakerKitClient.lua": "dd6f7c339b45bb03541ec263326d53449a2949dd55197fe45f59e49f0d0e1de9",
    "CaretakerKitIni.lua": "36e4de37d95cbe989390482cbee3686007921785169261154aad80b19dcf45d8",
}


def verify(folder):
    scripts = (folder / "Scripts/?.lua").as_posix()
    for test in sorted(TESTS.glob("*.lua")):
        lua = LuaRuntime()
        lua.globals().package.path = scripts
        with TemporaryDirectory() as working:
            lua.execute(test.read_text(encoding="utf-8"), Path(working).as_posix(), name="@" + test.as_posix())
    world = (TESTS / "perf/world.lua").read_text(encoding="utf-8")
    for n, paired, spacing in [(0, False, 6000), (40, True, 6000), (100, False, 6000),
                               (300, False, 6000), (100, False, 1200)]:
        lua = LuaRuntime()
        lua.globals().package.path = scripts
        lua.execute(world, n, paired, 120, True, spacing, True)
    print("Five idle and lifecycle scenarios passed without a profiler")


def package():
    main = (SOURCE / "Scripts/main.lua").read_text(encoding="utf-8")
    version = re.search(r'local version = "([0-9]+\.[0-9]+\.[0-9]+(?:-test\.[0-9]+)?)"', main)[1]
    paths = [SOURCE / "enabled.txt", *(SOURCE / "Scripts" / f"{s}.lua" for s in SCRIPTS)]
    for name, digest in VENDOR.items():
        module = SOURCE / "Scripts/bws/vendor" / name
        assert sha256(module.read_bytes()).hexdigest() == digest
        paths.append(module)
    paths.append(SOURCE / "LICENSE-CaretakerKit")
    contents = {p.relative_to(SOURCE.parent).as_posix(): p.read_bytes() for p in paths}
    for path, data in contents.items():
        for forbidden in (b"bws_perf", b"bwsprobe", b"probe.", b"os.clock", b"bws spike", b"bws detail",
                          b"bws_line", b"bws_payment", b'handler("bws_quote"', b"bws_console", b"hud intervals", b"ctrl+alt+l"):
            if forbidden in data.lower():
                raise RuntimeError(f"Unexpected diagnostic code in {path}")
    out = ROOT / "dist" / f"{MOD}-{version}.zip"
    out.parent.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=out.parent) as temp:
        archive = Path(temp) / out.name
        with ZipFile(archive, "w", ZIP_DEFLATED) as z:
            for name, data in contents.items():
                z.writestr(name, data)
        with ZipFile(archive) as z:
            assert z.testzip() is None
            assert contents == {name: z.read(name) for name in z.namelist()}
            z.extractall(temp)
        verify(Path(temp) / MOD)
        archive.replace(out)
    print(f"Verified {len(paths)} files in {out.name}")


if __name__ == "__main__":
    package()
