"""Run from the repo with Python 3 and lupa.lua54. No game files needed."""
from argparse import ArgumentParser
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZIP_DEFLATED

from lupa.lua54 import LuaRuntime

from instrument import instrument, instrument_end_play

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MOD = "BalancedWirelessSockets"


def files(folder):
    return {f"{MOD}/{p.relative_to(folder).as_posix()}": p.read_bytes()
            for p in [folder/"enabled.txt", folder/"LICENSE-CaretakerKit", *sorted((folder/"Scripts").rglob("*.lua"))]}


def run(label, content, optimized, args):
    main = f"{MOD}/Scripts/main.lua"
    content[main] = instrument(content[main], optimized)
    if optimized:
        content[f"{MOD}/Scripts/bws_console.lua"] = (HERE / "console.lua").read_bytes()
        payment = f"{MOD}/Scripts/bws_paid_build.lua"
        content[payment] = instrument_end_play(content[payment])
    if args.pack:
        out = ROOT/"dist"/f"{MOD}-{label}-perf.zip"
        out.parent.mkdir(exist_ok=True)
        with ZipFile(out, "w", ZIP_DEFLATED) as z:
            for name, data in content.items():
                z.writestr(name, data)
        with ZipFile(out) as z:
            assert z.testzip() is None
            assert content == {name: z.read(name) for name in z.namelist()}
    with TemporaryDirectory() as folder:
        for name, data in content.items():
            dest = Path(folder)/name
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
        if optimized:
            lua = LuaRuntime()
            lua.globals().package.path = (Path(folder)/MOD/"Scripts/?.lua").as_posix()
            lua.execute((HERE.parent/"range.lua").read_text(encoding="utf-8"), None, True)
            lua.execute('assert(type(require("bws_quote").audit) == "function")')
        for n, paired, spacing in [(0, False, 6000), (40, True, 6000), (100, False, 6000),
                                   (300, False, 6000), (100, False, 1200)]:
            lua = LuaRuntime(unpack_returned_tuples=True)
            lua.globals().package.path = (Path(folder)/MOD/"Scripts/?.lua").as_posix()
            line, distances, components, lifecycle = lua.execute((HERE/"world.lua").read_text(encoding="utf-8"),
                                                       n, paired, args.seconds, optimized, spacing)
            if lifecycle:
                print(label, lifecycle)
            print(label, n, "paired" if paired else f"free/{spacing//100}m", line,
                  f"distances={distances} components={components}")


if __name__ == "__main__":
    cli = ArgumentParser()
    cli.add_argument("--baseline", type=Path, help="Local trusted 0.5.0 release ZIP")
    cli.add_argument("--previous", type=Path, help="Trusted plain test.5 ZIP for the lifecycle comparison")
    cli.add_argument("--baseline-only", action="store_true")
    cli.add_argument("--seconds", type=int, default=30)
    cli.add_argument("--pack", action="store_true", help="Write diagnostic ZIPs to dist")
    args = cli.parse_args()
    if not 1 <= args.seconds <= 120 or (args.baseline_only and not args.baseline):
        cli.error("Use 1..120 seconds and provide --baseline for --baseline-only")
    current = files(ROOT/"src"/MOD)
    if args.previous:
        with ZipFile(args.previous) as z, TemporaryDirectory() as folder:
            for name in current:
                if name not in z.namelist():
                    continue
                dest = Path(folder)/name
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(z.read(name))
            lua = LuaRuntime()
            lua.globals().package.path = (Path(folder)/MOD/"Scripts/?.lua").as_posix()
            print("0.5.1-test.5", lua.execute((HERE/"world.lua").read_text(encoding="utf-8"),
                                             0, False, args.seconds, True, 6000, True, True))
    if args.baseline:
        with ZipFile(args.baseline) as z:
            baseline = {name: z.read(name) for name in current if name in z.namelist()}
        run("0.5.0-deep", baseline, False, args)
    if not args.baseline_only:
        run("1.0.0", current, True, args)
