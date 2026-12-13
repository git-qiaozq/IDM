"""用本地临时仓库演练升级，测试中不访问 GitHub 和本机安装程序。"""
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


class SyncTests(unittest.TestCase):
    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, text=True,
                                       stderr=subprocess.STDOUT).strip()

    def sync(self, *args, success=True, folder=None):
        p = subprocess.run(["./script/sync_upstream.py", *args], cwd=folder or self.repo, text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(p.returncode == 0, success, p.stdout)
        return p.stdout

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        self.repo = root / "work"
        self.repo.mkdir()
        self.git("init", "-b", "upstream")
        self.git("config", "user.name", "测试")
        self.git("config", "user.email", "test@example.org")
        self.git("config", "commit.gpgsign", "false")
        for remote in ("origin", "upstream"):
            self.git("init", "--bare", "-b", "main" if remote == "origin" else "master", str(root / remote))
            self.git("remote", "add", remote, str(root / remote))
        scripts = self.repo / "script"
        scripts.mkdir()
        shutil.copy2(Path(__file__).resolve().parents[1] / "script/sync_upstream.py", scripts)
        (scripts / "test_custom.sh").write_text("#!/bin/sh\ngrep -q '定制代理' proxy.txt\n")
        (scripts / "test_custom.sh").chmod(0o755)
        self.build = scripts / "build_app.sh"
        self.build.write_text('#!/bin/sh\nAPP_VERSION="99.0.0"\ntest "$1" = "--install-dev"\n')
        self.build.chmod(0o755)
        self.logs = [self.repo / f for f in ("CHANGELOG.md", "CHANGELOG.en.md")]
        for log in self.logs:
            log.write_text("# 更新\n\n## 99.0.0 · 2026-01-01\n\n- 初版。\n")
        self.feature = self.repo / "proxy.txt"
        self.feature.write_text("默认连接\n")
        self.git("add", ".")
        self.git("commit", "-m", "初版")
        self.git("push", "origin", "refs/heads/upstream")
        self.git("branch", "official")
        self.git("switch", "-c", "main")
        self.feature.write_text("定制代理\n")
        self.advance("99.0.1", "定制")
        self.git("push", "origin", "main")

    def commit_files(self, title, files):
        for name, content in files.items():
            path = self.repo / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if content is None:
                path.unlink()
            elif isinstance(content, bytes):
                path.write_bytes(content)
            else:
                path.write_text(content)
        self.git("add", "--all")
        self.git("commit", "-m", title)
        return self.git("rev-parse", "HEAD")

    def publish(self, *changes):
        self.git("switch", "official")
        ids = [self.commit_files(title, files) for title, files in changes]
        self.git("push", "upstream", "official:master")
        self.git("switch", "main")
        self.sync("--mirror")
        return ids

    def port_dir(self, sha):
        return self.repo.parent / ("work-port-" + sha[:12])

    def test_analysis_priority_history_and_contiguous_review(self):
        first, second, third, fourth, windows = self.publish(
            ("修复崩溃", {"a.txt": "1\n"}),
            ("修复断点续传", {"a.txt": "2\n"}),
            ("性能优化", {"b.txt": "1\n"}),
            ("新增导入功能", {"c.txt": "1\n"}),
            ("修复崩溃", {"windows/client.txt": "Windows\n", "script/package_windows.sh": "win\n"}))
        report = self.sync("--analyze")
        for sha, level in zip([first, second, third, fourth, windows], ["P0", "P1", "P2", "P3", "跳过"]):
            self.assertIn(sha[:12] + " " + level, report)
        self.assertIn("前置候选 " + first[:12], report)
        recommendations = self.sync("--recommend")
        self.assertIn("性能优化", recommendations)
        self.assertNotIn("新增导入功能", recommendations)
        before = self.git("merge-base", "main", "official")
        self.sync("--record", second, "--status", "deferred", "--reason", "等待前置修复")
        self.assertIn("连续评审至 " + before[:12], self.sync("--history"))
        self.sync("--record", first, "--status", "covered", "--reason", "本地有等效实现")
        self.sync("--record", windows, "--status", "ignored", "--reason", "平台专属")
        self.publish(("调整窗口布局", {"view.txt": "布局\n"}))
        report = self.sync("--analyze")
        self.assertIn("连续评审至 " + second[:12], report)
        self.assertIn("未评审 3 项", report)
        self.assertIn("P4", report)
        self.assertIn("暂缓评估", report)
        self.assertNotIn(windows[:12] + " 跳过", report)
        self.assertIn("等待前置修复", self.sync("--history"))
        self.sync("--port", first, success=False)
        self.assertFalse(self.git("status", "--porcelain"))

    def test_preview_does_not_touch_dirty_index_files_or_refs(self):
        fix, = self.publish(("修复下载", {"Sources/Shandian/Helper.swift": "let n = 1\n",
                                      "Sources/ShandianMCP/main.swift": "print(1)\n",
                                      "Tests/ShandianTests/Helper.swift": "@testable import Shandian\n",
                                      "windows/file": "跳过", "CHANGELOG.md": "不覆盖\n"}))
        self.feature.write_text("已暂存\n")
        self.git("add", "proxy.txt")
        self.feature.write_text("未暂存\n")
        old = (self.git("show-ref"), self.git("write-tree"), self.git("worktree", "list"))
        out = self.sync("--preview-port", fix[:9])
        self.assertIn("Sources/IDM/Helper.swift", out)
        self.assertIn("Sources/IDMMCP/main.swift", out)
        self.assertIn("排除 windows/file", out)
        self.assertEqual(old, (self.git("show-ref"), self.git("write-tree"), self.git("worktree", "list")))
        self.assertEqual(self.feature.read_text(), "未暂存\n")
        self.assertFalse((self.repo / "Sources").exists())
        self.sync("--port", fix, success=False)
        self.sync("--record", fix, "--status", "kept", "--reason", "保留定制", success=False)
        self.assertFalse(self.port_dir(fix).exists())

    def test_isolated_mapped_port_then_fast_forward_and_no_repeat(self):
        fix, = self.publish(("修复断点续传", {
            "Sources/Shandian/Helper.swift": 'let browser = "Windows NT"\n',
            "Tests/ShandianTests/Helper.swift": "@testable import Shandian\n",
            "Sources/ShandianMCP/main.swift": "print(1)\n",
            "windows/file": "跳过", "docs/images/windows-sample.png": b"\x00win",
            "script/build_engine_windows.sh": "跳过", "AGENTS.md": "官方规则", "CHANGELOG.md": "官方记录\n"}))
        main = self.git("rev-parse", "main")
        old_log = self.logs[0].read_bytes()
        self.sync("--port", fix)
        port = self.port_dir(fix)
        self.assertEqual(main, self.git("rev-parse", "main"))
        self.assertNotIn("已移植", self.sync("--history"))
        self.assertIn("Windows NT", (port / "Sources/IDM/Helper.swift").read_text())
        self.assertEqual((port / "Tests/IDMTests/Helper.swift").read_text(), "@testable import IDM\n")
        self.assertTrue((port / "Sources/IDMMCP/main.swift").is_file())
        for p in ["windows", "script/build_engine_windows.sh", "docs/images/windows-sample.png", "AGENTS.md"]:
            self.assertFalse((port / p).exists())
        self.assertEqual(old_log, (port / "CHANGELOG.md").read_bytes())
        self.sync("--finish-port", "port/" + fix[:12])
        self.assertFalse(port.exists())
        self.assertFalse(self.git("branch", "--list", "port/*"))
        self.assertEqual(main, self.git("rev-parse", "HEAD^"))
        self.assertIn(fix, self.git("log", "-1", "--format=%B"))
        self.assertIn(self.git("rev-parse", "HEAD")[:12], self.sync("--history"))
        self.assertIn("未评审 0 项", self.sync("--analyze"))
        self.assertEqual(main, self.git("rev-parse", "origin/main"))
        self.assertEqual(fix, self.git("rev-parse", "refs/heads/upstream"))
        self.assertFalse(self.git("status", "--porcelain"))

    def test_conflict_preview_and_manual_resolution_in_linked_worktree(self):
        fix, = self.publish(("修复代理", {"proxy.txt": "官方代理\n"}))
        old = self.git("rev-parse", "main")
        self.assertIn("冲突", self.sync("--preview-port", fix, success=False))
        self.assertFalse(self.git("ls-files", "-u"))
        self.sync("--port", fix, success=False)
        port = self.port_dir(fix)
        self.assertIn("proxy.txt", self.git("-C", str(port), "ls-files", "-u"))
        self.sync("--finish-port", "port/" + fix[:12], success=False)
        self.assertEqual(self.feature.read_text(), "定制代理\n")
        (port / "proxy.txt").write_text("定制代理和官方修复\n")
        self.git("-C", str(port), "add", "proxy.txt")
        self.sync("--continue-port", folder=port)
        self.assertEqual(old, self.git("rev-parse", "main"))
        self.sync("--finish-port", "port/" + fix[:12])
        self.assertIn("官方修复", self.feature.read_text())
        self.sync("--port", fix, success=False)

    def test_ordered_multiple_ports_and_deferred_reopen(self):
        one, two = self.publish(("修复格式", {"a.txt": "before\n"}), ("修复边界", {"a.txt": "after\n"}))
        self.sync("--record", one, "--status", "deferred", "--reason", "稍后处理")
        self.sync("--preview-port", two, one)
        self.sync("--port", two, one, one)
        self.sync("--finish-port", "port/" + one[:12])
        self.assertEqual((self.repo / "a.txt").read_text(), "after\n")
        self.assertIn(one, self.git("show", "-s", "--format=%B", "HEAD^"))
        self.assertIn(two, self.git("show", "-s", "--format=%B", "HEAD"))
        self.assertNotIn("待跟进", self.sync("--analyze"))
        history = self.sync("--history")
        self.assertIn("稍后处理", history)
        self.assertIn(self.git("rev-parse", "HEAD^")[:12], history)
        self.assertIn(self.git("rev-parse", "HEAD")[:12], history)

    def test_select_paths_stage_only_and_handle_test_failure(self):
        fix, = self.publish(("修复下载并调整界面", {"Sources/Shandian/Core.swift": "let n = 1\n",
                                           "Sources/Shandian/MainView.swift": "UI\n"}))
        main = self.git("rev-parse", "main")
        self.sync("--port", fix, "--paths", "Sources/IDM/Core.swift", "--stage-only")
        port = self.port_dir(fix)
        self.assertTrue((port / "Sources/IDM/Core.swift").exists())
        self.assertFalse((port / "Sources/IDM/MainView.swift").exists())
        (port / "proxy.txt").write_text("测试应失败\n")
        self.git("-C", str(port), "add", "proxy.txt")
        self.sync("--continue-port", folder=port, success=False)
        self.assertEqual(self.git("rev-parse", "port/" + fix[:12]), main)
        self.assertFalse((port / "docs/upstream-history.jsonl").exists())
        self.git("-C", str(port), "restore", "--source=HEAD", "--staged", "--worktree", "proxy.txt")
        self.sync("--continue-port", folder=port)
        self.sync("--finish-port", "port/" + fix[:12])
        self.assertIn("部分移植", self.sync("--history"))
        self.assertFalse((self.repo / "Sources/IDM/MainView.swift").exists())

    def test_reject_invalid_selection_windows_only_and_stale_base(self):
        win, fix = self.publish(("Windows 更新", {"windows/only.cs": "win"}), ("修复下载", {"a.txt": "ok\n"}))
        self.assertIn("Windows 专属", self.sync("--preview-port", win))
        for args in [("--port", win), ("--port", fix, "--paths", "windows/only.cs"),
                     ("--port", "HEAD"), ("--port", self.git("rev-parse", "main")),
                     ("--port", fix, "--push"), ("--port", fix, "--install", "中文", "English"),
                     ("--record", fix, "--status", "ported", "--reason", "缺少本地编号")]:
            self.sync(*args, success=False)
        self.assertFalse(self.git("branch", "--list", "port/*"))
        self.sync("--port", fix)
        advanced = self.commit_files("独立更新", {"local.txt": "本地更新\n"})
        self.sync("--finish-port", "port/" + fix[:12], success=False)
        self.assertEqual(advanced, self.git("rev-parse", "main"))
        self.assertFalse((self.repo / "a.txt").exists())
        self.assertTrue(self.port_dir(fix).exists())

    def test_extension_version_and_manual_record(self):
        manifest = "browser-extension/manifest.json"
        self.commit_files("保留扩展版本", {manifest: '{"version":"1.12.27","key":"fixture"}\n'})
        fix, = self.publish(("修复扩展", {manifest: '{"version":"0.0.3","key":"unrelated"}\n',
                                         "browser-extension/fix.js": "const n = 1;\n"}))
        self.sync("--port", fix)
        self.sync("--finish-port", "port/" + fix[:12])
        self.assertEqual(json.loads((self.repo / manifest).read_text()), {"version": "1.12.28", "key": "fixture"})
        local = self.git("rev-parse", "main")
        self.sync("--record", fix, "--status", "ported", "--local-commit", local, "--reason", "复核完成")
        self.assertIn("已移植 本地 " + local[:12], self.sync("--history"))
        self.assertNotIn("待跟进", self.sync("--analyze"))

    def test_full_merge_omits_windows_while_mirroring_everything(self):
        fix, = self.publish(("跨平台变更", {"windows/client.txt": "win\n", "script/package_windows.sh": "win\n",
                                         "mac.txt": "保留 Windows 请求头\n"}))
        self.sync("--merge", "--push")
        self.assertEqual(self.git("rev-parse", "main^2"), fix)
        self.assertFalse((self.repo / "windows").exists())
        self.assertFalse((self.repo / "script/package_windows.sh").exists())
        self.assertIn("Windows 请求头", (self.repo / "mac.txt").read_text())
        self.assertEqual(self.git("show", "origin/upstream:windows/client.txt"), "win")

    def test_first_parent_review_includes_fix_from_side_branch_only_once(self):
        self.git("switch", "-c", "fix", "official")
        child = self.commit_files("修复任务崩溃", {"core.txt": "fix\n"})
        self.git("switch", "official")
        self.git("merge", "--no-ff", "fix", "-m", "合并功能分支")
        merge = self.git("rev-parse", "HEAD")
        self.git("switch", "main")
        self.publish()
        out = self.sync("--recommend")
        self.assertIn("未评审 1 项", out)
        self.assertIn(merge[:12] + " P0", out)
        self.assertNotIn(child[:12], out)
        self.sync("--port", child, success=False)
        self.sync("--port", merge)
        self.sync("--finish-port", "port/" + merge[:12])
        self.assertEqual((self.repo / "core.txt").read_text(), "fix\n")

    def test_mac_only_patch_does_not_take_release_version_or_mislabel_metadata(self):
        self.git("switch", "official")
        self.advance("99.0.2", "只更新版本")
        version = self.git("rev-parse", "HEAD")
        self.git("switch", "main")
        change, = self.publish(("修复路径", {"script/build_app.sh": self.build.read_text().replace("99.0.1", "99.0.3"),
                                        "测试 目录/数据.bin": b"\x00\x01binary"}))
        self.assertIn(version[:12] + " 跳过", self.sync("--analyze"))
        self.sync("--preview-port", change)
        self.sync("--port", change)
        self.sync("--finish-port", "port/" + change[:12])
        self.assertIn('APP_VERSION="99.0.1"', self.build.read_text())
        self.assertIn("已移植", self.sync("--history"))
        self.assertEqual((self.repo / "测试 目录/数据.bin").read_bytes(), b"\x00\x01binary")

    def test_mixed_document_stops_for_review_without_deleting_mac_compatibility(self):
        change, = self.publish(("使用说明", {"README.md": "macOS 可用\nWindows 安装步骤\n",
                                      "mac.txt": "Windows NT 10.0\n"}))
        self.assertIn("人工核对", self.sync("--port", change))
        port = self.port_dir(change)
        self.assertFalse((self.repo / "README.md").exists())
        self.assertIn("Windows 安装步骤", (port / "README.md").read_text())
        (port / "README.md").write_text("macOS 可用\n")
        self.git("-C", str(port), "add", "README.md")
        self.sync("--continue-port", folder=port)
        self.sync("--finish-port", "port/" + change[:12])
        self.assertEqual((self.repo / "README.md").read_text(), "macOS 可用\n")
        self.assertEqual((self.repo / "mac.txt").read_text(), "Windows NT 10.0\n")

    def test_remapped_edit_preserves_local_changes_and_deletes_only_selected_file(self):
        self.git("switch", "official")
        base_text = "a\nb\nc\nd\ne\nf\ng\nh\n"
        self.commit_files("准备基线", {"Sources/Shandian/Core.swift": base_text, "old.txt": "旧\n"})
        self.git("switch", "main")
        self.git("merge", "--no-edit", "official")
        self.commit_files("更名和定制", {"Sources/Shandian/Core.swift": None,
                                    "Sources/IDM/Core.swift": "本地\n" + base_text})
        change, = self.publish(("修复逻辑", {"Sources/Shandian/Core.swift": base_text + "官方\n", "old.txt": None}))
        self.sync("--preview-port", change)
        self.sync("--port", change)
        self.sync("--finish-port", "port/" + change[:12])
        self.assertEqual((self.repo / "Sources/IDM/Core.swift").read_text(), "本地\n" + base_text + "官方\n")
        self.assertFalse((self.repo / "old.txt").exists())

    def test_windows_modify_delete_conflict_and_new_file_only_reach_mirror(self):
        self.git("switch", "official")
        self.commit_files("旧版包含两端", {"windows/only.txt": "旧\n"})
        self.git("switch", "main")
        self.git("merge", "--no-edit", "official")
        self.commit_files("移除另一平台", {"windows/only.txt": None})
        self.publish(("平台更新", {"windows/only.txt": "新\n", "windows/new.txt": "新增\n"}))
        self.sync("--merge")
        self.assertFalse(self.git("ls-tree", "main", "--", "windows"))
        self.assertEqual(self.git("show", "refs/heads/upstream:windows/only.txt"), "新")
        self.assertFalse(self.git("status", "--porcelain"))

    def test_identity_change_pauses_and_only_reviewed_tree_can_finish(self):
        change, = self.publish(("修复更新检查", {"Sources/Shandian/UpdateChecker.swift": "官方地址\n"}))
        main = self.git("rev-parse", "main")
        self.assertIn("人工核对", self.sync("--port", change))
        port = self.port_dir(change)
        target = "Sources/IDM/UpdateChecker.swift"
        (port / target).write_text("保留本地更新地址\n")
        self.sync("--continue-port", folder=port, success=False)
        self.git("-C", str(port), "add", target)
        self.sync("--continue-port", folder=port)
        (port / "untracked.txt").write_text("保留工作\n")
        self.sync("--finish-port", "port/" + change[:12], success=False)
        self.assertEqual(self.git("rev-parse", "main"), main)
        self.assertEqual((port / "untracked.txt").read_text(), "保留工作\n")
        (port / "untracked.txt").unlink()
        self.sync("--finish-port", "port/" + change[:12])
        self.assertEqual((self.repo / target).read_text(), "保留本地更新地址\n")

    def test_history_is_shared_and_can_reopen_an_ignored_commit(self):
        change, = self.publish(("新增特性", {"feature.txt": "ok\n"}))
        self.sync("--record", change, "--status", "ignored", "--reason", "暂不使用")
        self.sync("--port", change, success=False)
        self.git("push", "origin", "main", "refs/heads/upstream")
        clone = self.repo.parent / "fresh"
        self.git("clone", self.git("remote", "get-url", "origin"), str(clone))
        self.assertIn("暂不使用", self.sync("--history", folder=clone))
        self.assertIn("未评审 0 项", self.sync("--analyze", folder=clone))
        self.sync("--record", change, "--status", "deferred", "--reason", "需要重新评估")
        self.assertIn("待跟进", self.sync("--analyze"))
        self.sync("--preview-port", change)

    def advance(self, number, note):
        self.build.write_text(re.sub(r'APP_VERSION="[^"]+"', f'APP_VERSION="{number}"', self.build.read_text()))
        for log in self.logs:
            log.write_text(log.read_text().replace("## ", f"## {number} · 2026-01-02（开发版）\n\n- {note}。\n\n## ", 1))
        self.git("commit", "-am", note)

    def upstream(self, number, conflict=False):
        self.git("switch", "official")
        if conflict:
            self.feature.write_text("官方代理\n")
        self.advance(number, "官方更新")
        self.git("push", "upstream", "official:master")
        self.git("remote", "set-head", "upstream", "master")
        self.git("switch", "main")

    def test_mirror_preserves_unpublished_main_and_worktree(self):
        self.upstream("99.0.2", conflict=True)
        old = self.git("rev-parse", "refs/heads/upstream")
        latest = self.git("rev-parse", "official")
        published = self.git("rev-parse", "origin/main")
        self.advance("99.0.3", "本地开发")
        local = self.git("rev-parse", "HEAD")
        self.feature.write_text("已暂存\n")
        self.git("add", "proxy.txt")
        self.feature.write_text("继续编辑\n")

        self.sync()
        self.assertEqual(self.git("rev-parse", "refs/heads/upstream"), old)
        self.sync("--mirror")
        self.assertEqual(self.git("rev-parse", "refs/heads/upstream"), latest)
        self.assertEqual(self.git("rev-parse", "origin/upstream"), old)
        self.sync("--mirror", "--push")
        self.assertEqual(self.git("rev-parse", "origin/upstream"), latest)
        self.assertEqual(self.git("branch", "--show-current"), "main")
        self.assertEqual(self.git("rev-parse", "HEAD"), local)
        self.assertEqual(self.git("rev-parse", "origin/main"), published)
        self.assertEqual(self.git("show", ":proxy.txt"), "已暂存")
        self.assertEqual(self.feature.read_text(), "继续编辑\n")
        self.assertEqual(self.git("ls-remote", "--heads", "origin").splitlines(),
                         [published + "\trefs/heads/main", latest + "\trefs/heads/upstream"])

    def test_mirror_from_fresh_clone(self):
        self.upstream("99.0.2")
        latest = self.git("rev-parse", "official")
        clone = self.repo.parent / "clone"
        self.git("clone", self.git("remote", "get-url", "origin"), str(clone))
        self.repo = clone
        self.git("remote", "add", "upstream", str(clone.parent / "upstream"))
        self.assertEqual(self.git("branch", "--show-current"), "main")
        self.sync("--mirror", "--push")
        self.sync("--mirror", "--push")
        self.assertEqual(self.git("rev-parse", "refs/heads/upstream"), latest)
        self.assertEqual(self.git("rev-parse", "origin/upstream"), latest)
        self.assertEqual(self.git("rev-parse", "main"), self.git("rev-parse", "origin/main"))
        self.assertFalse(self.git("status", "--porcelain"))

    def test_mirror_stops_on_divergence(self):
        self.upstream("99.0.2")
        old = self.git("rev-parse", "refs/heads/upstream")
        self.git("push", "origin", "main:refs/heads/upstream")
        self.assertIn("独立提交", self.sync("--mirror", "--push", success=False))
        self.assertEqual(self.git("rev-parse", "refs/heads/upstream"), old)
        self.assertEqual(self.git("rev-parse", "origin/upstream"), self.git("rev-parse", "main"))

    def test_mirror_rejects_merge_and_install(self):
        self.sync("--mirror", "--merge", success=False)
        self.sync("--mirror", "--install", "中文", "English", success=False)
        self.sync("--push", success=False)

    def test_repeat_merge_with_version_conflicts(self):
        original = self.git("rev-parse", "main")
        self.upstream("99.0.2")
        self.sync()
        self.assertEqual(original, self.git("rev-parse", "main"))
        self.sync("--merge", "--push")
        self.assertEqual(original, self.git("rev-parse", "main^1"))
        self.assertEqual(self.git("rev-parse", "official"), self.git("rev-parse", "main^2"))
        self.assertEqual(self.git("rev-parse", "official"), self.git("rev-parse", "origin/upstream"))
        self.upstream("99.0.3")
        self.sync("--merge", "--push", "--install", "支持独立代理。", "Support a separate proxy.")
        self.assertEqual(self.git("rev-parse", "main"), self.git("rev-parse", "origin/main"))
        self.assertEqual(self.git("rev-parse", "refs/heads/upstream"), self.git("rev-parse", "official"))
        self.assertIn('APP_VERSION="99.0.4"', self.build.read_text())
        for log in self.logs:
            self.assertEqual(log.read_text().count("定制。"), 1)
            self.assertEqual(log.read_text().count("官方更新。"), 2)
        self.assertEqual(self.feature.read_text(), "定制代理\n")
        self.assertFalse(self.git("status", "--porcelain"))

    def test_never_push_back_to_upstream(self):
        self.upstream("99.0.2")
        for remote in ("origin", "upstream"):
            self.git("remote", "set-url", "--add", "--push", "origin", self.git("remote", "get-url", remote))
        self.assertIn("官方仓库", self.sync("--mirror", "--push", success=False))
        self.assertIn("官方仓库", self.sync("--merge", "--push", success=False))
        self.assertEqual(self.git("rev-parse", "main"), self.git("rev-parse", "origin/main"))

    def test_conflict_and_uncommitted_work_are_never_overwritten(self):
        self.upstream("99.0.2", conflict=True)
        self.feature.write_text("未提交\n")
        self.sync("--merge", success=False)
        self.assertEqual(self.feature.read_text(), "未提交\n")
        self.feature.write_text("定制代理\n")
        self.sync("--merge", "--push", success=False)
        self.assertIn("proxy.txt", self.git("ls-files", "-u"))
        self.git("merge", "--abort")
        self.assertEqual(self.feature.read_text(), "定制代理\n")
        self.assertEqual(self.git("rev-parse", "main"), self.git("rev-parse", "origin/main"))


if __name__ == "__main__":
    unittest.main()
