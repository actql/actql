from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from setuptools import Extension, setup
from setuptools.command.build_ext import build_ext

ROOT = Path(__file__).resolve().parent


class NativeBuild(build_ext):
    def build_extension(self, extension: Extension) -> None:
        source = Path(os.environ["MOON_HOME"]).resolve(strict=True)
        pin = json.loads((ROOT.parents[1] / "toolchain.json").read_text())
        for binary, argument in (("moon", "version"), ("moonc", "-v")):
            actual = subprocess.check_output([source / "bin" / binary, argument], text=True)
            if pin[binary] not in actual:
                raise RuntimeError(f"{binary} does not match the repository toolchain pin")
        with tempfile.TemporaryDirectory(prefix="actql-embed-") as scratch:
            work = Path(scratch)
            toolchain = work / "toolchain"
            runtime = toolchain / "lib/runtime"
            runtime.parent.mkdir(parents=True)
            for entry in source.iterdir():
                if entry.name != "lib":
                    (toolchain / entry.name).symlink_to(entry)
            for entry in (source / "lib").iterdir():
                if entry.name != "runtime":
                    (runtime.parent / entry.name).symlink_to(entry)
            shutil.copytree(source / "lib/runtime", runtime)
            with (ROOT / "moonbit-rc1-embed-posix.patch").open("rb") as patch:
                subprocess.run(["patch", "--batch", "--fuzz=0", "-p1", "-d", toolchain],
                               stdin=patch, check=True, timeout=30)
            env = {
                **os.environ,
                "MOON_HOME": str(toolchain),
                "MOONBIT_NEW_NATIVE": "0",
                "MOON_CC_WRAPPER": str(ROOT / "native/runtime-cc.sh"),
                "ACTQL_EMBED_RUNTIME": str(runtime),
            }
            target = work / "build"
            subprocess.run([toolchain / "bin/moon", "build", "--target-dir", target, "--frozen",
                            "--target", "native", "--release", "--deny-warn", "-j1"],
                           cwd=ROOT / "moon", env=env, check=True, timeout=240)
            extension.include_dirs.extend([str(source / "include"), str(runtime)])
            extension.extra_objects.append(str(target / "native/release/build/bridge/bridge.a"))
            super().build_extension(extension)


if sys.platform == "darwin":
    exports = ["-Wl,-exported_symbol,_PyInit__native"]
elif sys.platform == "linux":
    exports = ["-Wl,--exclude-libs,ALL"]
else:
    raise RuntimeError("The Native embedding prototype requires POSIX Darwin or Linux")

setup(
    ext_modules=[Extension(
        "actql_native_embed._native",
        sources=["native/module.c", "native/transport.c"],
        libraries=["sqlite3", "m"],
        define_macros=[("MOONBIT_EMBED_POSIX", "1")],
        extra_compile_args=["-fPIC", "-fvisibility=hidden", "-pthread", "-Wall", "-Wextra", "-Werror"],
        extra_link_args=["-pthread", *exports],
    )],
    cmdclass={"build_ext": NativeBuild},
)
