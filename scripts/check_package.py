# SPDX-License-Identifier: MIT
"""打包后核对版本、文件格式和正式版下载目录，不上传构建产物。"""
import re
import subprocess
import zipfile
from build_zip import HAS_EVENTS, ABIS, FILES, ROOT, OUT_DIR, PACKAGES_DIR, read_version

version = read_version(ROOT / "module.prop")
with zipfile.ZipFile(OUT_DIR / f"disable_adb_inte-v{version}.zip") as z:
    if z.testzip() or len(z.namelist()) != len(FILES)+2:
        raise ValueError("文件数或 CRC 异常")
    for name in FILES:
        if z.read(name) != (ROOT/name).read_bytes():
            raise ValueError(name)
    if HAS_EVENTS:
        for abi in ABIS:
            for name in (f"bin/events-{abi}.so", f"bin/cable-event-{abi}"):
                if not z.read(name).startswith(b"\x7fELF"):
                    raise ValueError(name)
        if not z.read("bin/observer.dex").startswith(b"dex\n"):
            raise ValueError("DEX 文件异常")
    html = z.read("webroot/index.html").decode()
    if f"CURRENT_VERSION = 'v{version}'" not in html or "https://t.me/ksuadb" not in html:
        raise ValueError("请核对 WebUI 版本和频道入口")
    for js in re.findall(r"(?m)^<script>(.*?)</script>", html, re.S):
        subprocess.run(["node","--check"], input=js, text=True, check=True)
for path in (ROOT/"webroot").glob("*.js"):
    subprocess.run(["node","--check",str(path)],check=True)
for path in PACKAGES_DIR.glob("*.zip"):
    if not re.fullmatch(r"disable_adb_inte-v[1-9]\d*\.\d+\.\d+\.zip",path.name):
        raise ValueError(f"正式版目录中不应出现 {path.name}")
    with zipfile.ZipFile(path) as archive:
        tag = path.stem.removeprefix("disable_adb_inte-")
        if archive.testzip() or "version="+tag not in archive.read("module.prop").decode().splitlines():
            raise ValueError(path)
print("检查通过",version)
