#!/usr/bin/env python3
"""官方完整镜像、更新评审与选择性移植。默认只获取和预览。"""
import argparse
from collections import Counter
from dataclasses import dataclass
import datetime
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

UPSTREAM = "https://github.com/chenmozhe008/shandian-download.git"
# 本地分支与官方远端同名，用完整引用区分 upstream 和 upstream/HEAD。
TIP = "refs/remotes/upstream/master"
MIRROR = "refs/heads/upstream"
MAIN = "refs/heads/main"
BUILD = "script/build_app.sh"
LOGS = ("CHANGELOG.md", "CHANGELOG.en.md")
VERSION = re.compile(r'APP_VERSION="(\d+\.\d+\.\d+)"')
HISTORY = "docs/upstream-history.jsonl"
MANIFEST = "browser-extension/manifest.json"
PORT_STATE = "idm-port.json"
DECISIONS = {"ported": "已移植", "partial": "部分移植", "ignored": "已忽略", "kept": "保留定制",
             "covered": "本地已覆盖", "deferred": "暂缓评估", "reverted": "已回退"}
BACKLOG = {"partial", "deferred", "reverted"}


def git(*args, **kwargs):
    return subprocess.check_output(["git", *args], text=True, **kwargs)


def run(*args):
    subprocess.run(args, check=True)


def ancestor(ref, tip):
    return subprocess.run(["git", "merge-base", "--is-ancestor", ref, tip]).returncode == 0


def version(text):
    matches = VERSION.findall(text)
    if len(matches) != 1:
        sys.exit("无法识别构建版本，请人工检查构建脚本。")
    return matches[0]


def with_version(text, number):
    version(text)
    return VERSION.sub('APP_VERSION="' + number + '"', text)


def merge_metadata(base):
    # 只去掉三方版本号差异，构建脚本其他改动仍由 Git 三方合并。
    def snapshots(path):
        return [git("show", ref + ":" + path) for ref in ("HEAD", base, TIP)]

    ours, old, new = snapshots(BUILD)
    if new != old:
        with tempfile.TemporaryDirectory() as folder:
            files = [Path(folder) / name for name in ("ours", "old", "new")]
            for f, text in zip(files, (ours, old, new)):
                f.write_text(with_version(text, version(ours)))
            result = subprocess.run(["git", "merge-file", "-p", *files], text=True, capture_output=True)
            if result.returncode == 0:
                Path(BUILD).write_text(result.stdout)
                run("git", "add", BUILD)

    # 仅当本地变更全是前置开发记录时，拼接完整的新版官方日志。
    for path in LOGS:
        ours, old, new = snapshots(path)
        if old == new:
            continue
        header, sep, body = old.partition("\n## ")
        if not sep or not ours.startswith(header + sep) or not ours.endswith(sep + body):
            continue
        prefix = ours[len(header):-len(sep + body)]
        headings = re.findall(r"^## .*$", prefix, re.M)
        if not all(title.endswith("（开发版）") for title in headings):
            continue
        new_header, sep, new_body = new.partition("\n## ")
        if sep:
            Path(path).write_text(new_header + prefix + sep + new_body)
            run("git", "add", path)


def prepare_install(notes):
    # 合并源码本身不算安装。实际安装时才递增版本并写入本次用户可见的变化。
    build = Path(BUILD).read_text()
    numbers = [version(build), version(git("show", TIP + ":" + BUILD))]
    for app, identifier in (("IDM", "io.github.git-qiaozq.idm"), ("闪电全能下载", "io.github.chenmozhe008.shandian")):
        installed = Path(f"/Applications/{app}.app/Contents/Info.plist")
        if installed.exists():
            info = plistlib.loads(installed.read_bytes())
            if info.get("CFBundleIdentifier") == identifier:
                numbers.append(info["CFBundleShortVersionString"])
                break
    major, minor, patch = max(tuple(map(int, n.split("."))) for n in numbers)
    number = f"{major}.{minor}.{patch + 1}"
    title = f"## {number} · {datetime.date.today()}（开发版）"
    for path, note in zip(LOGS, notes):
        log = Path(path).read_text()
        first = log.index("## ")
        Path(path).write_text(log[:first] + title + "\n\n- " + note.strip() + "\n\n" + log[first:])
    Path(BUILD).write_text(with_version(build, number))
    run("git", "add", BUILD, *LOGS)


# 只按明确的 Windows 路径过滤。Mac 下载器仍要使用某些 Windows 请求头。
def windows_path(path):
    name = path.casefold()
    return (name.startswith(("windows/", "docs/images/windows-", "docs/windows/"))
            or re.fullmatch(r"(?:script|\.github/workflows|\.github/issue_template)/(?:windows[._-].*|.*[_-]windows(?:[._-].*)?)", name) is not None)


def local_path(path):
    if path == "Sources/Shandian/ShandianApp.swift":
        return "Sources/IDM/IDMApp.swift"
    for old, new in (("Sources/Shandian/", "Sources/IDM/"),
                     ("Sources/ShandianMCP/", "Sources/IDMMCP/"),
                     ("Tests/ShandianTests/", "Tests/IDMTests/")):
        if path.startswith(old):
            return new + path[len(old):]
    return path


# 脚本、身份、版本和维护策略不能被补丁自动替换。功能性改动需单独审阅。
LOCAL_ONLY = {BUILD, MANIFEST, HISTORY, "browser-extension-store/manifest.json", "AGENTS.md", "CLAUDE.md",
              "CUSTOM.md", "script/sync_upstream.py", "script/test_custom.sh", "script/mac_toolchain.sh",
              "script/install_dev_local.sh", "script/migrate_dock.py"}
PROTECTED = {
    "代理与分流": {"ProxyRoute.swift", "ProxySettings.swift", "LocalProxy.swift"},
    "应用身份、迁移与更新": {"IDMApp.swift", "LoginLaunch.swift", "LegacyMigration.swift", "UpdateChecker.swift",
                          "ReleaseHistory.swift", "Package.swift", "InfoPlist.strings", "install.sh"},
    "界面与定制设置": {"SettingsView.swift", "MainView.swift", "BrowserSetupView.swift",
                     "AdvancedSettingsView.swift", "CustomVideoSites.swift"},
    "下载与扩展交接": {"DownloadStore.swift", "Gateway.swift", "VideoSite.swift", "Links.swift", "Engine.swift"},
}
PRIORITIES = (
    ("P0", "优先评估", r"漏洞|安全修复|数据丢失|崩溃|闪退|损坏|误删|cve-\d|security|vulnerab|crash|data loss|corrupt"),
    ("P1", "建议修复", r"修复|修正|解决|失败|失效|异常|断点续传|\b(?:fix(?:es|ed)?|bug|regression|broken|failure)\b"),
    ("P2", "建议优化", r"优化|性能|稳定|兼容|内存|提速|performance|compatib|stabil|optimi"),
    ("P4", "保留定制", r"界面|布局|样式|文案|窗口|设置页|layout|\bui\b|style"),
)


def excluded(path):
    if windows_path(path):
        return "Windows 专属"
    if path in LOGS or path in LOCAL_ONLY:
        return "本地维护"
    return ""


def version_only(sha, path):
    """发布提交往往顺手改版本号。只有功能性差异才需要后续手工移植。"""
    if path not in (BUILD, MANIFEST, "browser-extension-store/manifest.json"):
        return False
    def normalized(rev):
        text = git("show", rev + ":" + path)
        if path == BUILD:
            return VERSION.sub("APP_VERSION", text)
        obj = json.loads(text)
        obj.pop("version", None)
        return obj
    if not all(git("ls-tree", ref, "--", path) for ref in (sha + "^1", sha)):
        return False
    try:
        return normalized(sha + "^1") == normalized(sha)
    except (ValueError, AttributeError):
        return False


def protections(paths):
    labels = {label for label, names in PROTECTED.items() if any(Path(p).name in names for p in paths)}
    if any(p.startswith(("browser-extension/", "browser-extension-store/")) for p in paths):
        labels.add("浏览器扩展")
    if any(p.startswith(("script/", ".github/")) or p in LOCAL_ONLY for p in paths):
        labels.add("构建与维护")
    if any(p.endswith(".md") for p in paths):
        labels.add("文档需检查平台差异")
    return labels


def resolve_sha(value, ref):
    if not re.fullmatch(r"[0-9a-fA-F]{7,64}", value):
        sys.exit(f"请使用至少 7 位的提交编号：{value}")
    sha = git("rev-parse", "--verify", "--end-of-options", value + "^{commit}").strip()
    if not sha.startswith(value.lower()) or not ancestor(sha, ref):
        sys.exit(f"{value} 不属于 {ref} 的历史。")
    return sha


def read_history(ref, with_local=False):
    if not git("ls-tree", ref, "--", HISTORY):
        return []
    lines = git("show", f"{ref}:{HISTORY}").splitlines()
    if with_local:
        # 一行一条，只追加。由引入该行的提交确定本地编号，避免在提交中引用自身哈希。
        blame = git("blame", "--line-porcelain", ref, "--", HISTORY)
        ids = re.findall(r"^([0-9a-f]{40,64}) \d+ \d+(?: \d+)?$", blame, re.M)
        if len(ids) != len(lines):
            sys.exit("无法确定评审记录的本地提交。")
    rows = []
    for i, line in enumerate(lines):
        try:
            row = json.loads(line)
            if (row["status"] not in DECISIONS or not re.fullmatch(r"[0-9a-f]{40,64}", row["source"])
                    or ("local" in row and not re.fullmatch(r"[0-9a-f]{40,64}", row["local"]))
                    or not isinstance(row["reason"], str) or not isinstance(row["date"], str)):
                raise ValueError
        except (KeyError, TypeError, ValueError):
            sys.exit(f"{HISTORY} 第 {i + 1} 行格式错误，已停止。")
        if with_local:
            row.setdefault("local", ids[i])
        rows.append(row)
    return rows


def append_record(sha, status, reason, local=None):
    row = {"date": datetime.date.today().isoformat(), "source": sha, "status": status, "reason": reason}
    row["title"] = git("show", "-s", "--format=%s", sha).strip()
    if local:
        row["local"] = local
    path = Path(HISTORY)
    if path.is_symlink() or path.parent.is_symlink():
        sys.exit("评审记录路径不能是符号链接。")
    path.parent.mkdir(exist_ok=True)
    with path.open("a", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False) + "\n")
    run("git", "add", "--", HISTORY)


def local_tip():
    for ref in (TIP, MIRROR, "refs/remotes/origin/upstream"):
        if git("for-each-ref", "--format=%(refname)", ref).strip() == ref:
            return git("rev-parse", ref).strip()
    sys.exit("本地还没有官方版本，请先运行 --mirror。")


@dataclass
class Candidate:
    sha: str
    title: str
    paths: list
    priority: str
    action: str
    risks: set
    dependencies: set
    status: str
    manual: set

    def describe(self):
        if self.priority == "跳过":
            return f"{self.sha[:12]} 跳过 {self.action}｜{self.title}" + ("，" + DECISIONS[self.status] if self.status else "")
        risk = "高" if self.risks else ("中" if self.dependencies or self.mixed else "低")
        method = "人工适配" if self.risks else ("部分移植" if self.mixed else "整项移植")
        result = f"{self.sha[:12]} {self.priority} {self.action}｜{self.title}｜{method}，风险{risk}"
        if self.status:
            result += "，" + DECISIONS[self.status]
        if self.risks:
            result += "，复核 " + "、".join(sorted(self.risks))
        if self.dependencies:
            result += "，同文件前置候选 " + "、".join(sorted(s[:12] for s in self.dependencies))
        return result

    @property
    def mixed(self):
        return any(excluded(p) for p in self.paths)


def candidates(tip, ref=MAIN, history=False):
    base = git("merge-base", ref, tip).strip()
    rows = read_history(ref, history)
    decisions = {row["source"]: row["status"] for row in rows}
    # 一次合并按第一父提交的净变化评审，避免把 PR 里的每个提交再移植一遍。
    commits = git("log", "--first-parent", "--reverse", "--format=%H%x09%P%x09%s", f"{ref}..{tip}").splitlines()
    local = set()
    for line in git("-c", "core.quotePath=false", "diff", "--name-status", "-M", base, ref).splitlines():
        fields = line.split("\t")
        if fields[0] != "R100":
            local.add(fields[-1])
    pending, previous = [], {}
    reviewed, gap = base, False
    for line in commits:
        sha, parents, title = line.split("\t", 2)
        status = decisions.get(sha, "")
        gap |= not status
        if not gap:
            reviewed = sha
        paths = git("diff", "--name-only", "--no-renames", "-z", sha + "^1", sha).split("\0")[:-1]
        mac = {local_path(p) for p in paths if not windows_path(p)}
        manual = {p for p in mac & LOCAL_ONLY if not version_only(sha, p)}
        relevant = {p for p in mac if not excluded(p)}
        risks = protections(relevant | manual)
        if len(parents.split()) > 1 and relevant:
            # 合并标题通常只有 PR 编号。纳入该次引入的子提交标题判断优先级。
            subjects = git("log", "--no-merges", "--format=%s", sha + "^1.." + sha).splitlines()
            if subjects:
                title += " / " + " / ".join(subjects)
        if local & relevant:
            risks.add("主线也修改过同一文件")
        if not mac:
            priority, action = "跳过", "Windows 专属" if paths else "空改动"
        elif not relevant and not manual:
            priority, action = "跳过", "仅官方版本或更新记录"
        elif all(p.endswith(".md") for p in relevant | manual):
            priority, action = "P4", "人工复核文档"
        else:
            priority, action = next(((p, a) for p, a, pat in PRIORITIES if re.search(pat, title, re.I)),
                                    ("P3", "可选功能"))
            if not relevant:
                action = "需手工适配"
        dependencies = {previous[p] for p in relevant if p in previous}
        if status in ("ported", "covered"):
            for p in relevant:
                previous.pop(p, None)
        else:
            previous.update(dict.fromkeys(relevant, sha))
        pending.append(Candidate(sha, title, paths, priority, action, risks, dependencies, status, manual))
    return pending, rows, reviewed


def report(tip, *, recommend=False, history=False):
    pending, rows, reviewed = candidates(tip, history=history)
    mirror = git("for-each-ref", "--format=%(objectname)", MIRROR).strip()
    print(f"本地镜像 {mirror[:12] or '未建立'}，已获取官方版本 {tip[:12]}，连续评审至 {reviewed[:12]}")
    if history:
        for row in rows:
            print(row["date"], row["source"][:12], DECISIONS[row["status"]], "本地", row["local"][:12],
                  row.get("title", ""), "｜", row["reason"])
        if not rows:
            print("尚无独立移植或评审记录。")
    unreviewed = [c for c in pending if not c.status]
    counts = Counter(c.priority for c in unreviewed)
    print(f"未评审 {len(unreviewed)} 项，" + "，".join(f"{p} {counts[p]}" for p in ("P0", "P1", "P2", "P3", "P4", "跳过")))
    if not history:
        for number, c in enumerate(sorted(unreviewed, key=lambda c: c.priority), 1):
            if recommend and c.priority not in ("P0", "P1", "P2"):
                continue
            print(f"{number:02d}", c.describe())
            if c.manual:
                print("   本地维护，需另行评估", "、".join(sorted(c.manual)))
            if not recommend and c.priority != "跳过":
                print("  ", "、".join(local_path(p) for p in c.paths if not excluded(p)) or "需手工评审")
                if c.mixed:
                    print("   自动排除", "、".join(sorted({excluded(p) for p in c.paths if excluded(p)})))
    backlog = [c for c in pending if c.status in BACKLOG]
    if backlog:
        print("待跟进（不重复计入新增）")
        for c in backlog:
            print(c.describe())


def clean_main():
    in_progress = any(Path(git("rev-parse", "--git-path", name).strip()).exists()
                      for name in ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply", "sequencer"))
    if in_progress or git("branch", "--show-current").strip() != "main" or git("status", "--porcelain", "-unormal"):
        sys.exit("请先保存本地改动并切到干净的 main 分支。")
    if git("for-each-ref", "refs/remotes/origin/main") and not ancestor("refs/remotes/origin/main", MAIN):
        sys.exit("origin/main 有本地尚未包含的提交，请先核对主线。")


def selected(values, tip, *, record=False):
    for ref in (MIRROR, "refs/remotes/origin/upstream"):
        if git("for-each-ref", ref) and not ancestor(ref, tip):
            sys.exit(f"{ref} 与已获取的官方历史不一致，请先核对镜像。")
    requested = {resolve_sha(s, tip) for s in values}
    pending, _, _ = candidates(tip)
    items = [c for c in pending if c.sha in requested]
    if len(items) != len(requested):
        sys.exit("只能选择未整体合入 main 的官方第一父链提交。请核对 --analyze 列出的合并编号。")
    for c in items:
        if not record and c.status and c.status not in BACKLOG:
            sys.exit(f"{c.sha[:12]} {DECISIONS[c.status]}。如需重新评估，请先记录为 deferred。")
    return items


def record_decision(args, tip):
    clean_main()
    items = selected(args.record, tip, record=True)
    local = resolve_sha(args.local_commit, MAIN) if args.local_commit else None
    for c in items:
        append_record(c.sha, args.status, args.reason, local)
    run("git", "diff", "--cached", "--check")
    run("git", "commit", "-m", f"记录官方更新评审结果：{DECISIONS[args.status]}",
        "-m", "官方提交：" + "、".join(c.sha for c in items), "--", HISTORY)


def choose_paths(item, paths):
    choices = {p for p in item.paths if not excluded(p)}
    if paths:
        selected_paths = {p for p in choices if p in paths or local_path(p) in paths}
        unknown = set(paths) - selected_paths - {local_path(p) for p in selected_paths}
        if unknown:
            sys.exit("找不到或禁止自动移植的文件：" + "、".join(sorted(unknown)))
        choices = selected_paths
    if len({local_path(p) for p in choices}) != len(choices):
        sys.exit("多个官方路径映射到同一文件，请分开处理。")
    return sorted(choices)


def mapped_tree(revision, paths, env):
    # 对补丁的两端做同样的映射，再由 Git 生成带基线对象的补丁。保留二进制、文件模式与删除语义。
    entries = []
    for line in git("ls-tree", "-r", "-z", revision, env=env).split("\0")[:-1]:
        info, path = line.split("\t", 1)
        if path not in paths:
            continue
        mode, _, oid = info.split()
        if mode not in ("100644", "100755"):
            sys.exit(f"符号链接或子模块需要手工处理：{path}")
        target = local_path(path)
        if path.startswith("Tests/ShandianTests/") and path.endswith(".swift"):
            data = subprocess.check_output(["git", "cat-file", "blob", oid], env=env)
            mapped = re.sub(rb"(?m)^([ \t]*(?:@testable[ \t]+)?import[ \t]+)Shandian\b", rb"\1IDM", data)
            if data != mapped:
                oid = subprocess.check_output(["git", "hash-object", "-w", "--stdin"], input=mapped, env=env).decode().strip()
        entries.append(f"{mode} {oid}\t{target}\0")
    with tempfile.TemporaryDirectory() as folder:
        index_env = dict(env, GIT_INDEX_FILE=str(Path(folder) / "index"))
        git("update-index", "-z", "--index-info", input="".join(entries), env=index_env)
        return git("write-tree", env=index_env).strip()


def apply_delta(sha, paths, env, preview_only):
    before = mapped_tree(sha + "^1", set(paths), env)
    after = mapped_tree(sha, set(paths), env)
    patch = subprocess.check_output(["git", "diff", "--binary", "--full-index", "--no-renames",
                                     "--no-ext-diff", "--no-textconv", before, after], env=env)
    if not patch:
        sys.exit(f"{sha[:12]} 没有可自动移植的改动。")
    mode = "--cached" if preview_only else "--index"
    result = subprocess.run(["git", "apply", "--3way", mode, "-"], input=patch, env=env)
    if result.returncode:
        conflicts = git("diff", "--cached", "--name-only", "--diff-filter=U", env=env).strip()
        sys.exit(f"{sha[:12]} 补丁冲突或缺少前置改动，请人工核对。\n{conflicts}")
    print(f"{sha[:12]} 补丁应用成功。", flush=True)


def preview_port(items, paths):
    # 预演不检出代码、不执行官方脚本。临时索引和对象库也不会污染当前仓库。
    objects = Path(git("rev-parse", "--git-path", "objects").strip()).resolve()
    with tempfile.TemporaryDirectory() as folder:
        alternates = [str(objects)]
        if os.environ.get("GIT_ALTERNATE_OBJECT_DIRECTORIES"):
            alternates.append(os.environ["GIT_ALTERNATE_OBJECT_DIRECTORIES"])
        env = dict(os.environ, GIT_INDEX_FILE=str(Path(folder) / "index"),
                   GIT_OBJECT_DIRECTORY=folder, GIT_ALTERNATE_OBJECT_DIRECTORIES=os.pathsep.join(alternates))
        git("read-tree", MAIN, env=env)
        for item in items:
            print(item.describe(), flush=True)
            chosen = choose_paths(item, paths)
            for p in item.paths:
                if p not in chosen:
                    print(f"  排除 {p}（{excluded(p) or '未选中'}）")
                elif p != local_path(p):
                    print(f"  {p} → {local_path(p)}")
            if chosen:
                apply_delta(item.sha, chosen, env, True)
            else:
                print("无自动移植内容。")
        print(git("diff", "--cached", "--stat", MAIN, env=env), end="")
        git("diff", "--cached", "--check", MAIN, env=env)
        print("预演结束。未改动分支、工作区或暂存区，尚未运行测试。")


def changed_paths(*args):
    return git("diff", "--name-only", "-z", "--no-renames", *args).split("\0")[:-1]


def check_mac(paths):
    invalid = [p for p in paths if windows_path(p) or p.startswith(
        ("Sources/Shandian/", "Sources/ShandianMCP/", "Tests/ShandianTests/"))]
    if invalid:
        sys.exit("主线不能引入 Windows 专属文件或原工程目录：" + "、".join(invalid))


def manual_review(paths):
    """混合文档只提示拆分，不按关键字删行。身份、更新源等变动需核对后再继续。"""
    review = []
    for path in paths:
        if path.endswith(".md"):
            patch = git("--literal-pathspecs", "diff", "--cached", "-U0", "--", path)
            if re.search(r"(?im)^\+(?!\+\+).*windows(?![a-z0-9])", patch):
                review.append(path)
        elif Path(path).name in PROTECTED["应用身份、迁移与更新"]:
            review.append(path)
    return review


def verify_port():
    staged = git("write-tree").strip()
    run("./script/test_custom.sh")
    tests = sorted(str(p) for pattern in ("Tests/BrowserExtensionTests/*.test.js", "Tests/browser/*.test.cjs",
                                         "Tests/store_*_test.js") for p in Path(".").glob(pattern))
    if tests:
        run("node", "--test", *tests)
    if (git("write-tree").strip() != staged or git("diff", "--name-only")
            or git("ls-files", "--others", "--exclude-standard")):
        sys.exit("测试期间发生额外变动，请检查工作树和暂存区。")


def bump_extension(paths):
    if not any(p.startswith("browser-extension/") for p in paths):
        return
    manifest = Path(MANIFEST)
    old = git("show", "HEAD:" + MANIFEST)
    if manifest.read_text() != old:
        sys.exit("移植时请保留本地扩展清单。扩展版本由脚本递增。")
    number = json.loads(old)["version"]
    fields = number.split(".")
    fields[-1] = str(int(fields[-1]) + 1)
    new, count = re.subn(r'("version"\s*:\s*")' + re.escape(number) + '"',
                         lambda m: m[1] + ".".join(fields) + '"', old)
    if count != 1:
        sys.exit("无法确定完整版扩展版本。")
    manifest.write_text(new)
    run("git", "add", "--", MANIFEST)


def state_path():
    return Path(git("rev-parse", "--git-path", PORT_STATE).strip())


def load_port():
    path = state_path()
    if not path.exists():
        sys.exit("请在 --port 创建的工作树内执行。")
    state = json.loads(path.read_text())
    if git("branch", "--show-current").strip() != state["branch"] or git("rev-parse", "HEAD").strip() != state["head"]:
        sys.exit("移植分支或提交已变动，请先人工核对。")
    return state


def process_port(state, *, resume=False, stage_only=False):
    path = state_path()
    if not state["queue"]:
        sys.exit("此移植分支已经完成。")
    while state["queue"]:
        item = state["queue"][0]
        sha = item["source"]
        if not resume:
            path.write_text(json.dumps(state))
            apply_delta(sha, item["paths"], os.environ, False)
            review = manual_review(changed_paths("--cached"))
            if review or stage_only:
                print("补丁已暂存，请人工核对后运行 --continue-port。", "、".join(review))
                return
        resume = False
        if git("ls-files", "-u") or git("diff", "--name-only") or git("ls-files", "--others", "--exclude-standard"):
            sys.exit("请先解决冲突并仅暂存需要的文件。")
        paths = changed_paths("--cached")
        if not paths:
            sys.exit("补丁没有净改动，请核对是否已由本地实现覆盖。")
        check_mac(paths)
        if any(excluded(p) for p in paths):
            sys.exit("移植不能覆盖本地维护的脚本、版本号或更新记录。")
        # 测试失败后继续时，不重复递增扩展版本或写入移植记录。
        run("git", "diff", "--cached", "--check")
        verify_port()
        if load_port() != state:
            sys.exit("测试期间移植分支有变动，已停止。")
        bump_extension(paths)
        append_record(sha, item["status"], item["reason"])
        run("git", "diff", "--cached", "--check")
        run("git", "commit", "-m", "移植官方更新 " + sha[:12], "-m", f"官方来源：{sha}\n处理结果：{DECISIONS[item['status']]}")
        state["head"] = git("rev-parse", "HEAD").strip()
        state["queue"].pop(0)
        path.write_text(json.dumps(state))
    print(f"移植测试通过，main 未改变。审查后在原工作区执行 ./script/sync_upstream.py --finish-port {state['branch']}")


def create_port(items, args):
    clean_main()
    jobs = []
    for item in items:
        print(item.describe(), flush=True)
        paths = choose_paths(item, args.paths)
        if not paths:
            sys.exit(f"{item.sha[:12]} 没有可移植文件，未创建分支。请使用 --record 记录决定。")
        partial = bool(args.paths or args.stage_only or item.status == "partial" or item.manual)
        jobs.append({"source": item.sha, "paths": paths, "status": "partial" if partial else "ported",
                     "reason": args.reason or ("选取部分改动" if partial else "移植适用的官方改动")})
    name = items[0].sha[:12]
    branch = "port/" + name
    folder = Path.cwd().parent / (Path.cwd().name + "-port-" + name)
    if folder.exists() or folder.is_symlink():
        sys.exit(f"保留已有目录 {folder}，请先核对上次移植状态。")
    base = git("rev-parse", MAIN).strip()
    run("git", "worktree", "add", "-b", branch, str(folder), base)
    os.chdir(folder)
    print(f"独立工作树：{folder}\n如需人工处理，请在这里完成修改和 git add 后运行 ./script/sync_upstream.py --continue-port", flush=True)
    process_port({"branch": branch, "base": base, "head": base, "queue": jobs}, stage_only=args.stage_only)


def finish_port(branch):
    clean_main()
    if not re.fullmatch(r"port/[a-f0-9]{12}", branch):
        sys.exit("请指定脚本创建的 port/ 分支。")
    root = Path.cwd()
    folder = root.parent / (root.name + "-port-" + branch.split("/")[1])
    if not (folder / ".git").is_file():
        sys.exit("未找到对应移植工作树。")
    common = Path(git("rev-parse", "--git-common-dir").strip()).resolve()
    os.chdir(folder)
    state = load_port()
    if (Path(git("rev-parse", "--git-common-dir").strip()).resolve() != common or state["branch"] != branch
            or state["queue"] or git("status", "--porcelain") or state["base"] != git("rev-parse", MAIN).strip()):
        sys.exit("移植尚未完成、工作树不干净或 main 已前进，请重新核对，未修改主线。")
    check_mac(changed_paths(MAIN, "HEAD"))
    run("git", "diff", "--check", MAIN, "HEAD")
    verify_port()
    if git("status", "--porcelain") or load_port() != state:
        sys.exit("测试期间移植分支有变动，已停止。")
    os.chdir(root)
    clean_main()
    if git("rev-parse", MAIN).strip() != state["base"]:
        sys.exit("测试期间 main 已变动，已停止。")
    run("git", "merge", "--ff-only", state["head"])
    run("git", "worktree", "remove", str(folder))
    run("git", "branch", "-d", branch)


def preview():
    base = git("merge-base", MAIN, TIP).strip()
    report(git("rev-parse", TIP).strip())
    print("main 相对共同祖先的改动（排除 Windows 工程）", flush=True)
    run("git", "diff", "-M", "--shortstat", base, MAIN, "--", ".", ":(exclude)windows/**")
    pending = not ancestor(TIP, MAIN)
    if not pending:
        print("main 已包含官方最新提交。")
    elif re.search(r"(?im)^\+[^+].*(代理|proxy)", git("diff", "-U0", base, TIP, "--", "Sources/Shandian", "Sources/IDM")):
        print("官方也有代理改动，请比较功能和测试结果，确认覆盖后再移除重复实现。", flush=True)
    return base, pending


def check_branches(args):
    if args.merge:
        clean_main()
    if args.push:
        official = git("remote", "get-url", "upstream").strip()
        for destination in git("remote", "get-url", "--push", "--all", "origin").splitlines():
            if destination == official or re.search(
                    r"[:/]chenmozhe008/shandian-download(?:\.git)?/?$", destination, re.I):
                sys.exit("origin 指向官方仓库，请将它改成自己的复刻仓库后再推送。")
    if args.merge or args.push:
        run("git", "fetch", "--no-tags", "origin")
    refs = git("for-each-ref", "--format=%(refname)", "refs/heads", "refs/remotes/origin").splitlines()
    if args.merge and "refs/remotes/origin/main" in refs and not ancestor("refs/remotes/origin/main", MAIN):
        sys.exit("远端 main 有本地尚未包含的提交，请先同步该分支。")
    for ref in (MIRROR, "refs/remotes/origin/upstream"):
        if ref in refs and not ancestor(ref, TIP):
            sys.exit(ref + " 有独立提交，已停止以保留历史。")


def merge_main(args):
    base, pending = preview()
    if pending:
        result = subprocess.run(["git", "merge", "--no-ff", "--no-commit", TIP])
        if result.returncode and not git("ls-files", "-u"):
            sys.exit("合并未启动，请检查 Git 提示。")
        # 全量合并也不恢复 Windows 工程，官方镜像仍保留所有文件。
        unwanted = {p for p in changed_paths("HEAD") if windows_path(p)}
        if unwanted:
            # 上游修改、本地已删除的文件处于未合并状态，restore 无法从不存在的 HEAD 条目恢复。
            tracked = set(git("ls-tree", "-r", "--name-only", "-z", "HEAD").split("\0"))
            if unwanted - tracked:
                run("git", "--literal-pathspecs", "rm", "-q", "-f", "--", *sorted(unwanted - tracked))
            if unwanted & tracked:
                run("git", "--literal-pathspecs", "restore", "--source=HEAD", "--staged", "--worktree", "--",
                    *sorted(unwanted & tracked))
        merge_metadata(base)
        if git("ls-files", "-u"):
            sys.exit("有需要人工处理的冲突，已保留合并现场。用 git status 查看，或用 git merge --abort 撤回。")
        paths = changed_paths("--cached")
        review = set(manual_review(paths)) | (set(paths) & (LOCAL_ONLY - {BUILD}))
        if review:
            sys.exit("全量合并触及本地维护项或跨平台文档，已保留现场。请人工核对：" + "、".join(sorted(review)))
    if args.install:
        prepare_install(args.install)
    if pending or args.install or args.push:
        check_mac(changed_paths("--cached"))
        run("git", "diff", "--cached", "--check")
        verify_port()
        if pending or args.install:
            run("git", "commit", "-m", "合并官方更新并保留定制功能" if pending else "更新定制开发版及中英文更新记录")


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--mirror", action="store_true", help="只快进 upstream，不合并或推送 main")
    action.add_argument("--merge", action="store_true", help="显式全量合并到 main，测试并快进 upstream")
    action.add_argument("--analyze", action="store_true", help="分析本地已获取的官方更新与风险")
    action.add_argument("--recommend", action="store_true", help="优先列出 P0 至 P2 的候选修复和优化")
    action.add_argument("--history", action="store_true", help="查看评审进度、来源与本地提交")
    action.add_argument("--preview-port", nargs="+", metavar="SHA", help="用临时索引预演选定补丁")
    action.add_argument("--port", nargs="+", metavar="SHA", help="在独立工作树按官方顺序移植并测试，不修改 main")
    action.add_argument("--continue-port", action="store_true", help="在移植工作树中验证已暂存的改动并继续")
    action.add_argument("--finish-port", metavar="port/编号", help="复测已审查的移植分支，快进 main 并清理临时分支")
    action.add_argument("--record", nargs="+", metavar="SHA", help="在当前干净主线提交评审结果")
    parser.add_argument("--paths", nargs="+", help="单项移植时只选列出的文件，可用官方或本地路径")
    parser.add_argument("--stage-only", action="store_true", help="单项移植先停在暂存区，方便拆分补丁")
    parser.add_argument("--status", choices=DECISIONS, help="指定评审结果")
    parser.add_argument("--reason", help="记录评审或移植原因")
    parser.add_argument("--local-commit", metavar="SHA", help="手工移植、回退等对应的主线提交")
    parser.add_argument("--push", action="store_true", help="将所选操作涉及的分支推送到 origin")
    parser.add_argument("--install", nargs=2, metavar=("中文更新说明", "英文更新说明"),
                        help="合并时递增版本并在测试后安装开发版")
    args = parser.parse_args()
    if args.paths and len(args.preview_port or args.port or []) != 1:
        parser.error("--paths 只用于预演或移植单个提交")
    if args.stage_only and len(args.port or []) != 1:
        parser.error("--stage-only 只用于移植单个提交")
    if args.record and (not args.status or not args.reason):
        parser.error("--record 需要 --status 和 --reason")
    if args.status in ("ported", "partial", "reverted") and not args.local_commit:
        parser.error("记录手工移植或回退时须用 --local-commit 指明本地提交")
    if not args.record and (args.status or args.local_commit):
        parser.error("--status 和 --local-commit 仅用于 --record")
    if args.reason is not None and (not (args.record or args.port) or not args.reason.strip() or "\n" in args.reason):
        parser.error("--reason 只能为 --record 或 --port 提供一行说明")
    if args.push and not (args.mirror or args.merge):
        parser.error("推送时请指定 --mirror 或 --merge")
    if args.install and not args.merge:
        parser.error("安装时请同时指定 --merge")
    if args.install and any(not n.strip() or '\n' in n or '`' in n or '**' in n for n in args.install):
        parser.error("请分别提供一句中文和英文更新说明，不使用标记。")

    os.chdir(Path(__file__).resolve().parents[1])
    # 分析、历史和移植只使用本地快照，用户确认的 SHA 不随网络更新漂移。
    if args.analyze or args.recommend or args.history:
        report(local_tip(), recommend=args.recommend, history=args.history)
        return
    if args.preview_port or args.port:
        items = selected(args.preview_port or args.port, local_tip())
        if args.preview_port:
            preview_port(items, args.paths)
        else:
            create_port(items, args)
        return
    if args.record:
        record_decision(args, local_tip())
        return
    if args.continue_port:
        process_port(load_port(), resume=True)
        return
    if args.finish_port:
        finish_port(args.finish_port)
        return
    if "upstream" not in git("remote").splitlines():
        run("git", "remote", "add", "upstream", UPSTREAM)
    run("git", "fetch", "--no-tags", "upstream", "refs/heads/master:" + TIP)
    if not (args.mirror or args.merge):
        preview()
        return

    check_branches(args)
    if args.merge:
        merge_main(args)
    # 本地 fetch 只允许快进，并拒绝改写其他工作树中检出的分支。
    run("git", "fetch", "--no-tags", ".", TIP + ":" + MIRROR)
    if args.install:
        run("./script/build_app.sh", "--install-dev")
    if args.push:
        branches = [MIRROR, MAIN] if args.merge else [MIRROR]
        run("git", "push", "--atomic", "--no-follow-tags", "origin", *(f"{ref}:{ref}" for ref in branches))


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
