#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""按 KernelSU 模块规范打包 ZIP。

ZIP 根目录直接包含 module.prop、service.sh 等文件，不会多套一层文件夹。
脚本会保留可执行权限，便于 KernelSU 安装器与运行脚本直接使用。

【给第一次看代码的人】
- 这是 Python 脚本，用命令 `python3 scripts/build_zip.py` 运行。
- FILES 是一张“要打包哪些文件、每个文件权限是多少”的清单。
- 0o755 里的 0o 表示八进制数字：755 = 文件所有者可读/写/执行，其他人可读/执行；
  644 = 普通只读文件权限。
- build() 会做三件事：
  1) 把 FILES 里的文件写进 dist/ 下的版本号 ZIP；
  2) 复制一份固定名字 disable_adb_inte.zip，方便下载；
  3) 复制到 packages/，供 WebUI 内置更新下载使用，并删除旧版本副本。
- 仓库里的 README、CHANGELOG 等不会被打进安装包，保持包体积最小。

调用关系：由开发者或 CI 手动执行 `python3 scripts/build_zip.py`，不依赖其它仓库脚本。
输入：module.prop、config.prop、customize.sh、service.sh、hotinstall.sh、action.sh、
      bin/ 下的脚本、webroot/ 下的网页文件。
输出：dist/disable_adb_inte-v<版本>.zip、dist/disable_adb_inte.zip、
      packages/disable_adb_inte-v<版本>.zip 三个文件。
依赖：Python 3 标准库（os、stat、zipfile、pathlib），不需要额外安装包。
修改注意：新增需要安装到手机的文件时，必须同步更新 FILES 清单与权限；
          不要把 README、CHANGELOG、.git 等仓库文件打进 ZIP。
"""

from __future__ import annotations

import stat
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "dist"
PACKAGES_DIR = ROOT / "packages"

# 需要打入模块 ZIP 的文件及权限（不需要把 README、.github 等仓库文件打进去）
FILES: dict[str, int] = {
    "module.prop": 0o644,
    "config.prop": 0o644,
    "customize.sh": 0o755,
    "service.sh": 0o755,
    "hotinstall.sh": 0o755,
    "bin/common.sh": 0o644,
    "bin/policy.sh": 0o644,
    "bin/health.sh": 0o644,
    "bin/usb_watch.sh": 0o755,
    "bin/ctl.sh": 0o755,
    "bin/apply.sh": 0o755,
    "webroot/index.html": 0o644,
    "webroot/locales.js": 0o644,
    "webroot/controls-l10n.js": 0o644,
    "webroot/preferences.js": 0o644,
    "webroot/preferences.css": 0o644,
    "webroot/controls.js": 0o644,
    "webroot/controls.css": 0o644,
    "action.sh": 0o755,
}

# 需要在 ZIP 中显式创建的目录条目；没有这些条目时部分解压工具不会创建空目录。
DIRS = ("bin/", "webroot/")


def read_version(module_prop: Path) -> str:
    """从 module.prop 读取版本号，返回去掉前缀 v 的纯数字版本字符串。

    例如 module.prop 中 version=v0.11.1 时返回 "0.11.1"；
    读取失败时返回 "unknown"，由调用方生成兜底文件名。
    """
    for line in module_prop.read_text(encoding="utf-8").splitlines():
        if line.startswith("version="):
            return line.split("=", 1)[1].strip().lstrip("v")
    return "unknown"


def build() -> Path:
    """按固定文件清单打包模块 ZIP，并输出 dist 与 packages 两份副本。

    - 不包含 README / CHANGELOG / .git 等仓库文件，保持安装包最小化。
    - 通过 ZipInfo.external_attr 写入可执行权限，确保 service.sh 等脚本可执行。
    - packages/disable_adb_inte-v*.zip 只保留当前版本，供 WebUI 内置更新下载。
    """
    # 打包前先做完整性检查，缺文件时尽早失败并指出具体文件名。
    for name in FILES:
        path = ROOT / name
        if not path.is_file():
            raise FileNotFoundError(f"缺少模块文件: {name}")

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    version = read_version(ROOT / "module.prop")
    out = OUT_DIR / f"disable_adb_inte-v{version}.zip"

    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
        for d in DIRS:
            info = zipfile.ZipInfo(d)
            info.create_system = 3
            info.compress_type = zipfile.ZIP_STORED
            info.external_attr = (stat.S_IFDIR | 0o755) << 16
            zf.writestr(info, b"")
        for name, mode in FILES.items():
            info = zipfile.ZipInfo(name)
            # 保留 2.0.0 正式包中新增入口的原始 ZIP 时间，便于复现发布文件。
            if version == "2.0.0" and name == "action.sh":
                info.date_time = (2026, 12, 22, 22, 33, 12)
            info.create_system = 3
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = (stat.S_IFREG | mode) << 16
            zf.writestr(info, (ROOT / name).read_bytes())

    # 额外输出固定名称的 ZIP，便于下载/CI 上传；内容与版本包完全一致。
    alias = OUT_DIR / "disable_adb_inte.zip"
    alias.write_bytes(out.read_bytes())
    print(f"built {out} ({out.stat().st_size} bytes)")
    print(f"built {alias} ({alias.stat().st_size} bytes)")

    # 仓库内置下载源：保留当前版本包，供 WebUI 通过 raw/jsDelivr 下载。
    # 每次打包后删除旧版本副本，避免仓库体积持续增长。
    PACKAGES_DIR.mkdir(parents=True, exist_ok=True)
    pkg = PACKAGES_DIR / out.name
    pkg.write_bytes(out.read_bytes())
    for old in PACKAGES_DIR.glob("disable_adb_inte-v*.zip"):
        if old.name != pkg.name:
            old.unlink()
    print(f"built {pkg} ({pkg.stat().st_size} bytes)")
    return out


if __name__ == "__main__":
    build()
