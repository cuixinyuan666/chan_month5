#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""K 线缓存的 GitHub 云同步（上传 / 下载），供 APP 后台调用。

用法：
  python cloud_cache_sync.py push  --repo <repoRoot> --file <cacheAbsPath> [--proxy 127.0.0.1:19828]
  python cloud_cache_sync.py pull  --repo <repoRoot> --file <cacheAbsPath> [--proxy 127.0.0.1:19828]
  python cloud_cache_sync.py has   --repo <repoRoot> --file <cacheAbsPath> [--proxy 127.0.0.1:19828]

约定：
  - 缓存文件位于 <repoRoot>/a_Data/.kline_cache/<code>/...，仓库相对路径即 a_Data/.kline_cache/...
  - push：算内容 sha256；远端同名文件哈希相同则跳过（返回 skipped），不同则覆盖并 commit+push。
  - pull：从当前分支远端拉取同名文件到本地（git show origin/<branch>:<relpath>）。
  - has：远端是否存在该路径。
  - 输出单行 JSON 到 stdout：{"ok":bool,"action":"push|pull|has","state":"uploaded|skipped|downloaded|absent|...","rel":...,"sha256":...,"error":...}
  - proxy 仅影响 git 的网络操作（HTTPS_PROXY/HTTP_PROXY 环境变量），不写死端口。
只依赖 Python 标准库。
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path


def emit(payload: dict) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def git_env(proxy: str) -> dict:
    env = os.environ.copy()
    p = (proxy or "").strip()
    if p:
        if not p.startswith("http"):
            p = "http://" + p
        env["HTTPS_PROXY"] = p
        env["HTTP_PROXY"] = p
        env["https_proxy"] = p
        env["http_proxy"] = p
    else:
        # 显式清掉可能失效的继承代理，让 git 走当前网络环境默认值。
        for k in ("HTTPS_PROXY", "HTTP_PROXY", "https_proxy", "http_proxy"):
            env.pop(k, None)
    return env


def run_git(repo: Path, args: list[str], env: dict, timeout: int = 180) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", *args],
        cwd=str(repo),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=timeout,
    )


def rel_path(repo: Path, path: Path) -> str:
    rp = path.resolve()
    try:
        return rp.relative_to(repo.resolve()).as_posix()
    except ValueError:
        return ""


def current_branch(repo: Path, env: dict) -> str:
    r = run_git(repo, ["rev-parse", "--abbrev-ref", "HEAD"], env)
    return r.stdout.decode("utf-8", "replace").strip() if r.returncode == 0 else ""


def remote_sha(repo: Path, env: dict, rel: str, branch: str) -> str:
    r = run_git(repo, ["show", f"origin/{branch}:{rel}"], env)
    if r.returncode != 0:
        return ""
    return hashlib.sha256(r.stdout).hexdigest()


def remote_blob(repo: Path, env: dict, rel: str, branch: str) -> bytes | None:
    r = run_git(repo, ["show", f"origin/{branch}:{rel}"], env)
    if r.returncode != 0:
        return None
    return r.stdout


def do_push(repo: Path, path: Path, env: dict, rel: str, branch: str, local_sha: str) -> dict:
    if not path.is_file():
        return {"ok": False, "action": "push", "state": "missing_local", "rel": rel}
    if not rel:
        return {"ok": False, "action": "push", "state": "outside_repo", "rel": rel}

    rsha = remote_sha(repo, env, rel, branch)
    if rsha == local_sha:
        return {"ok": True, "action": "push", "state": "skipped", "rel": rel, "sha256": local_sha}

    add = run_git(repo, ["add", "--", rel], env)
    if add.returncode != 0:
        return {"ok": False, "action": "push", "state": "git_add_failed",
                "error": add.stderr.decode("utf-8", "replace")[-500:], "rel": rel}

    msg = f"cache: sync {rel} {local_sha[:12]}"
    commit = run_git(repo, ["commit", "-m", msg, "--", rel], env)
    # 没有 staged 变更时 commit 返回非零，视为 skipped（并发另一进程已提交）。
    if commit.returncode != 0:
        out = commit.stdout.decode("utf-8", "replace")
        err = commit.stderr.decode("utf-8", "replace")
        combined = out + err
        if "nothing to commit" in combined or "no changes added to commit" in combined:
            # 缓存已在上一次 commit 中提交（并发或重试）：确认 HEAD 里的
            # 内容与本地一致后当作已同步，避免误判失败。
            head = run_git(repo, ["show", f"HEAD:{rel}"], env)
            if head.returncode == 0 and hashlib.sha256(head.stdout).hexdigest() == local_sha:
                # 本地 HEAD 已含该内容：先 fetch 看远端是否也有。
                fr = run_git(repo, ["fetch", "origin", branch], env)
                if fr.returncode == 0:
                    rr = run_git(repo, ["show", f"origin/{branch}:{rel}"], env)
                    if rr.returncode == 0 and hashlib.sha256(rr.stdout).hexdigest() == local_sha:
                        return {"ok": True, "action": "push", "state": "skipped",
                                "rel": rel, "sha256": local_sha}
                # 远端还没有：把本地 HEAD 推上去。
                pr = run_git(repo, ["push", "origin", f"HEAD:{branch}"], env)
                if pr.returncode != 0:
                    return {"ok": False, "action": "push", "state": "git_push_failed",
                            "error": pr.stderr.decode("utf-8", "replace")[-500:], "rel": rel}
                return {"ok": True, "action": "push", "state": "uploaded",
                        "rel": rel, "sha256": local_sha}
            else:
                return {"ok": True, "action": "push", "state": "skipped", "rel": rel, "sha256": local_sha}
        else:
            return {"ok": False, "action": "push", "state": "git_commit_failed",
                    "error": combined[-500:], "rel": rel}

    fetch = run_git(repo, ["fetch", "origin", branch], env)
    if fetch.returncode != 0:
        return {"ok": False, "action": "push", "state": "git_fetch_failed",
                "error": fetch.stderr.decode("utf-8", "replace")[-500:], "rel": rel}

    push = run_git(repo, ["push", "origin", f"HEAD:{branch}"], env)
    if push.returncode != 0:
        # commit 已在本地成功；push 失败留待下次重试（本地 commit 可复用）。
        return {"ok": False, "action": "push", "state": "git_push_failed",
                "error": push.stderr.decode("utf-8", "replace")[-500:], "rel": rel,
                "sha256": local_sha}

    return {"ok": True, "action": "push", "state": "uploaded", "rel": rel, "sha256": local_sha}


def do_pull(repo: Path, path: Path, env: dict, rel: str, branch: str) -> dict:
    if not rel:
        return {"ok": False, "action": "pull", "state": "outside_repo", "rel": rel}

    fetch = run_git(repo, ["fetch", "origin", branch], env)
    if fetch.returncode != 0:
        return {"ok": False, "action": "pull", "state": "git_fetch_failed",
                "error": fetch.stderr.decode("utf-8", "replace")[-500:], "rel": rel}

    blob = remote_blob(repo, env, rel, branch)
    if blob is None:
        return {"ok": True, "action": "pull", "state": "absent", "rel": rel}

    digest = hashlib.sha256(blob).hexdigest()
    if path.is_file() and sha256_file(path) == digest:
        return {"ok": True, "action": "pull", "state": "already_current", "rel": rel, "sha256": digest}

    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".cloudtmp")
    tmp.write_bytes(blob)
    os.replace(str(tmp), str(path))
    return {"ok": True, "action": "pull", "state": "downloaded", "rel": rel, "sha256": digest}


def do_has(repo: Path, env: dict, rel: str, branch: str) -> dict:
    fetch = run_git(repo, ["fetch", "origin", branch], env)
    if fetch.returncode != 0:
        return {"ok": False, "action": "has", "state": "git_fetch_failed",
                "error": fetch.stderr.decode("utf-8", "replace")[-500:], "rel": rel}
    blob = remote_blob(repo, env, rel, branch)
    if blob is None:
        return {"ok": True, "action": "has", "state": "absent", "rel": rel}
    return {"ok": True, "action": "has", "state": "present", "rel": rel,
            "sha256": hashlib.sha256(blob).hexdigest(), "bytes": len(blob)}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("action", choices=["push", "pull", "has"])
    ap.add_argument("--repo", required=True)
    ap.add_argument("--file", required=True)
    ap.add_argument("--proxy", default="")
    args = ap.parse_args()

    repo = Path(args.repo).resolve()
    path = Path(args.file).resolve()
    rel = rel_path(repo, path)
    env = git_env(args.proxy)
    branch = current_branch(repo, env) or "ANDROID_RUST"

    try:
        if args.action == "push":
            local_sha = sha256_file(path) if path.is_file() else ""
            emit(do_push(repo, path, env, rel, branch, local_sha))
        elif args.action == "pull":
            emit(do_pull(repo, path, env, rel, branch))
        else:
            emit(do_has(repo, env, rel, branch))
    except Exception as exc:
        emit({"ok": False, "action": args.action, "state": "exception", "rel": rel,
              "error": str(exc)[-500:]})
    return 0


if __name__ == "__main__":
    main()
