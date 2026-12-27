#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""把 GitHub Release 自动同步到 Telegram 频道 @ksuadb。

【文件作用】
GitHub Actions 在正式版发布后执行本脚本：
1. 读取 Release 信息与安装包；
2. 从 ZIP 内 module.prop 读取 versionCode；
3. 计算安装包 SHA256；
4. 按精简模板生成频道消息；
5. 通过 Telegram Bot API 上传安装包并发送消息。

【调用关系】
由 .github/workflows/telegram-release.yml 调用，也可维护者手动执行。
输入：GITHUB_EVENT_PATH 或 RELEASE_TAG、GITHUB_REPOSITORY、GITHUB_TOKEN、
      TELEGRAM_BOT_TOKEN、TELEGRAM_CHAT_ID。
输出：Telegram 频道消息；标准输出只打印结果，不打印密钥。

【依赖】
Python 3 标准库与 requests。

【修改注意】
1. 只发送版本化安装包（disable_adb_inte-v*.zip），不重复发送固定名 ZIP；
2. 消息需要控制在 Telegram caption 的 1024 字符限制内；
3. 不要把 Bot Token、频道 ID 等敏感信息写入日志或仓库。
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import sys
import tempfile
import time
import zipfile
from pathlib import Path
from typing import Any


# Telegram 单条媒体消息 caption 的硬限制是 1024 个字符。
MAX_CAPTION = 1024
# 预留一点余量，避免不同客户端按 UTF-16 计算产生边界问题。
TARGET_CAPTION = 1000


def _event_payload() -> dict[str, Any]:
    """读取 GitHub Actions 的事件 JSON；本地试跑时可能为空。"""
    event_path = os.environ.get("GITHUB_EVENT_PATH")
    if event_path and Path(event_path).is_file():
        return json.loads(Path(event_path).read_text(encoding="utf-8"))
    return {}


def _github_headers() -> dict[str, str]:
    """构造 GitHub API 请求头；公开仓库也能在没有 Token 时读取。"""
    headers = {
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return headers


def load_release() -> dict[str, Any]:
    """获取触发本次发布的 Release。

    Release 事件直接使用事件中的 release 对象；手动 workflow_dispatch
    或本地用 RELEASE_TAG 试跑时，再通过 GitHub API 按 tag 查询。
    """
    event = _event_payload()
    event_release = event.get("release")
    tag = os.environ.get("RELEASE_TAG") or (event.get("inputs") or {}).get("tag")

    if isinstance(event_release, dict) and (
        not tag or event_release.get("tag_name") == tag
    ):
        return event_release

    repo = os.environ.get("GITHUB_REPOSITORY")
    if not repo:
        raise RuntimeError("缺少 GITHUB_REPOSITORY，无法查询 Release")
    if not tag:
        raise RuntimeError("缺少 RELEASE_TAG，无法查询 Release")

    url = f"https://api.github.com/repos/{repo}/releases/tags/{tag}"
    import requests
    response = requests.get(url, headers=_github_headers(), timeout=30)
    if response.status_code != 200:
        raise RuntimeError(
            f"查询 Release 失败：HTTP {response.status_code} {response.text[:200]}"
        )
    return response.json()


def select_asset(release: dict[str, Any]) -> dict[str, Any]:
    """选择版本化安装包，避免重复上传固定文件名安装包。"""
    assets = release.get("assets") or []
    for name in ("disable_adb_inte-" + release["tag_name"] + ".zip", "disable_adb_inte.zip"):
        for asset in assets:
            if asset.get("name") == name:
                return asset
    raise RuntimeError("没有找到该版本的模块附件")


def verify_download(asset, path):
    if asset.get("size") is not None and path.stat().st_size != asset["size"]:
        raise ValueError("附件大小不符")
    digest = sha256_file(path)
    if asset.get("digest") and asset["digest"] != "sha256:" + digest:
        raise ValueError("附件摘要不符")
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if len(names) != len(set(names)) or archive.testzip() is not None:
            raise ValueError("安装包存在重复路径或损坏文件")
    return digest


def download_asset(asset: dict[str, Any], destination: Path) -> None:
    """下载 Release 附件到临时目录。"""
    url = asset.get("browser_download_url")
    if not url:
        raise RuntimeError(f"附件缺少下载地址：{asset.get('name')}")

    headers = {"Accept": "application/octet-stream"}
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"

    import requests
    with requests.get(url, headers=headers, stream=True, timeout=(30, 120)) as response:
        if response.status_code != 200:
            raise RuntimeError(
                f"下载安装包失败：HTTP {response.status_code} {response.text[:200]}"
            )
        with destination.open("wb") as output:
            for chunk in response.iter_content(chunk_size=128 * 1024):
                if chunk:
                    output.write(chunk)


def read_version_code(zip_path: Path) -> str:
    """从模块 ZIP 的 module.prop 读取 versionCode。"""
    with zipfile.ZipFile(zip_path) as archive:
        names = archive.namelist()
        if "module.prop" in names:
            prop_name = "module.prop"
        else:
            prop_name = next(
                (name for name in names if name.endswith("/module.prop")),
                "",
            )
        if not prop_name:
            return "未知"
        content = archive.read(prop_name).decode("utf-8", errors="replace")

    for line in content.splitlines():
        if line.startswith("versionCode="):
            return line.split("=", 1)[1].strip() or "未知"
    return "未知"


def sha256_file(path: Path) -> str:
    """计算文件 SHA256。"""
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def extract_updates(body: str) -> str:
    """把 Release 正文压缩为适合频道阅读的短更新列表。"""
    lines: list[str] = []
    for raw_line in (body or "").splitlines():
        line = raw_line.strip()
        if not line:
            continue
        # “发布”段落只记录版本号与 Release 状态，频道模板已经单独展示。
        if re.match(r"^#{2,3}\s*发布", line):
            break
        if line.startswith("## "):
            continue
        if line.startswith("### "):
            label = line[4:].strip()
            if label:
                lines.append(f"【{label}】")
            continue
        if line.startswith("- "):
            lines.append(f"• {line[2:].strip()}")
            continue
        if line.startswith("-"):
            lines.append(f"• {line[1:].strip()}")
            continue
        if line.startswith(">"):
            continue
        lines.append(line)
    return "\n".join(lines).strip()


def build_caption(
    release: dict[str, Any],
    asset_name: str,
    version_code: str,
    sha256: str,
) -> str:
    """按精简模板生成 caption，并保证不超过 Telegram 长度限制。"""
    tag = str(release.get("tag_name") or "").strip()
    if not tag:
        raise RuntimeError("Release 缺少 tag_name")
    is_prerelease = bool(release.get("prerelease"))
    kind = "预发布" if is_prerelease else "正式版"
    note = (
        "预发布版本可能不稳定；问题请附机型和日志。"
        if is_prerelease
        else "正式版；问题请附机型和日志。"
    )

    head = f"ADB 智能控制 {tag} · {kind}\n\n更新\n"
    tail = (
        f"\n\n版本：{tag}（versionCode {version_code}）\n"
        f"安装包：{asset_name}\n"
        f"SHA256：{sha256}\n\n"
        f"{note}"
    )

    updates = extract_updates(str(release.get("body") or ""))
    if not updates:
        updates = "• 暂无更新说明"

    budget = TARGET_CAPTION - len(head) - len(tail)
    if budget < 1:
        raise RuntimeError("模板自身超过 Telegram caption 长度限制")
    if len(updates) > budget:
        updates = updates[: max(0, budget - 1)].rstrip() + "…"

    caption = f"{head}{updates}{tail}"
    if len(caption) > MAX_CAPTION:
        raise RuntimeError(f"caption 超过 Telegram 限制：{len(caption)} 字符")
    return caption


def send_to_telegram(
    token: str,
    chat_id: str,
    asset_path: Path,
    asset_name: str,
    caption: str,
) -> int:
    """上传安装包并发送频道消息，返回 message_id。"""
    url = f"https://api.telegram.org/bot{token}/sendDocument"
    last_error = ""

    for attempt in range(1, 4):
        try:
            with asset_path.open("rb") as document:
                import requests
                response = requests.post(
                    url,
                    data={"chat_id": chat_id, "caption": caption},
                    files={"document": (asset_name, document, "application/zip")},
                    timeout=120,
                )
            payload = response.json()
        except Exception as exc:  # 网络错误或非 JSON 响应
            last_error = f"{type(exc).__name__}: {exc}"
            if attempt < 3:
                time.sleep(2 * attempt)
            continue

        if payload.get("ok"):
            return int(payload["result"]["message_id"])

        error_code = payload.get("error_code")
        description = payload.get("description", "未知错误")
        last_error = f"{error_code}: {description}"
        if error_code == 429:
            retry_after = int((payload.get("parameters") or {}).get("retry_after", 5))
            if attempt < 3:
                time.sleep(retry_after + 1)
                continue

    raise RuntimeError(f"Telegram 发送失败：{last_error}")


def main() -> int:
    """执行一次 Release 到 Telegram 的同步。"""
    dry_run = "--dry-run" in sys.argv or os.environ.get("DRY_RUN") == "1"
    release = load_release()

    if (release.get("draft") or release.get("prerelease") or
            not re.fullmatch(r"v[1-9]\d*\.\d+\.\d+", release.get("tag_name") or "")):
        print("跳过非正式版")
        return 0
    asset = select_asset(release)
    if asset.get("name") not in ("disable_adb_inte.zip", "disable_adb_inte-" + release["tag_name"] + ".zip"):
        raise ValueError("附件与正式版标签不一致")
    asset_name = str(asset.get("name") or "disable_adb_inte.zip")

    token = os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
    chat_id = os.environ.get("TELEGRAM_CHAT_ID", "").strip() or "@ksuadb"
    if not dry_run and not token:
        raise RuntimeError("缺少 TELEGRAM_BOT_TOKEN")

    with tempfile.TemporaryDirectory(prefix="tg-release-") as temp_dir:
        asset_path = Path(temp_dir) / asset_name
        download_asset(asset, asset_path)
        sha256 = verify_download(asset, asset_path)
        with zipfile.ZipFile(asset_path) as archive:
            props = archive.read("module.prop").decode("utf-8").splitlines()
            if "version=" + release["tag_name"] not in props or "id=disable_adb_inte" not in props:
                raise ValueError("安装包版本或模块 ID 不匹配，已取消同步")
        version_code = read_version_code(asset_path)
        caption = build_caption(release, asset_name, version_code, sha256)

        if dry_run:
            print(f"[dry-run] tag={release.get('tag_name')}")
            print(f"[dry-run] prerelease={release.get('prerelease')}")
            print(f"[dry-run] caption_len={len(caption)}")
            print(caption)
            return 0

        message_id = send_to_telegram(
            token=token,
            chat_id=chat_id,
            asset_path=asset_path,
            asset_name=asset_name,
            caption=caption,
        )
        print(
            f"已发送 {release.get('tag_name')} 到 Telegram，"
            f"message_id={message_id}"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
