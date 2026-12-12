#!/usr/bin/env python3
"""默认预览官方更新。upstream 只快进，只有显式指定 --merge 才合入 main。"""
import argparse
import datetime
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


def git(*args):
    return subprocess.check_output(["git", *args], text=True)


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


def preview():
    base = git("merge-base", MAIN, TIP).strip()
    print("尚未合入 main 的官方提交", flush=True)
    run("git", "log", "--oneline", MAIN + ".." + TIP)
    print("main 相对共同祖先的改动", flush=True)
    run("git", "diff", "--stat", base, MAIN)
    pending = not ancestor(TIP, MAIN)
    if not pending:
        print("main 已包含官方最新提交。")
    elif re.search(r"(?im)^\+[^+].*(代理|proxy)", git("diff", "-U0", base, TIP, "--", "Sources/Shandian", "Sources/IDM")):
        print("官方也有代理改动，请比较功能和测试结果，确认覆盖后再移除重复实现。", flush=True)
    return base, pending


def check_branches(args):
    if args.merge and (git("branch", "--show-current").strip() != "main" or git("status", "--porcelain")):
        sys.exit("请先保存本地改动并切到干净的 main 分支。")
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
        merge_metadata(base)
        if git("ls-files", "-u"):
            sys.exit("有需要人工处理的冲突，已保留合并现场。用 git status 查看，或用 git merge --abort 撤回。")
    if args.install:
        prepare_install(args.install)
    if pending or args.install or args.push:
        run("git", "diff", "--cached", "--check")
        run("./script/test_custom.sh")
        if pending or args.install:
            run("git", "commit", "-m", "合并官方更新并保留定制功能" if pending else "更新定制开发版及中英文更新记录")


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--mirror", action="store_true", help="只快进 upstream，不合并或推送 main")
    action.add_argument("--merge", action="store_true", help="合并到 main，测试并快进 upstream")
    parser.add_argument("--push", action="store_true", help="将所选操作涉及的分支推送到 origin")
    parser.add_argument("--install", nargs=2, metavar=("中文更新说明", "英文更新说明"),
                        help="合并时递增版本并在测试后安装开发版")
    args = parser.parse_args()
    if args.push and not (args.mirror or args.merge):
        parser.error("推送时请指定 --mirror 或 --merge")
    if args.install and not args.merge:
        parser.error("安装时请同时指定 --merge")
    if args.install and any(not n.strip() or '\n' in n or '`' in n or '**' in n for n in args.install):
        parser.error("请分别提供一句中文和英文更新说明，不使用标记。")

    os.chdir(Path(__file__).resolve().parents[1])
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
