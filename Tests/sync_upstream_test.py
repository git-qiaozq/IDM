"""用本地临时仓库演练升级，测试中不访问 GitHub 和本机安装程序。"""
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

    def sync(self, *args, success=True):
        p = subprocess.run(["./script/sync_upstream.py", *args], cwd=self.repo, text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(p.returncode == 0, success, p.stdout)
        return p.stdout

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        self.repo = root / "work"
        self.repo.mkdir()
        self.git("init", "-b", "master")
        self.git("config", "user.name", "测试")
        self.git("config", "user.email", "test@example.org")
        self.git("config", "commit.gpgsign", "false")
        for remote in ("origin", "upstream"):
            self.git("init", "--bare", str(root / remote))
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
        self.git("push", "origin", "master")
        self.git("branch", "official")
        self.git("switch", "-c", "custom")
        self.feature.write_text("定制代理\n")
        self.advance("99.0.1", "定制")
        self.git("push", "origin", "custom")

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
        self.git("switch", "custom")

    def test_repeat_merge_with_version_conflicts(self):
        original = self.git("rev-parse", "custom")
        self.upstream("99.0.2")
        self.sync()
        self.assertEqual(original, self.git("rev-parse", "custom"))
        self.sync("--merge", "--push")
        self.assertEqual(original, self.git("rev-parse", "custom^1"))
        self.assertEqual(self.git("rev-parse", "official"), self.git("rev-parse", "custom^2"))
        self.assertEqual(self.git("rev-parse", "official"), self.git("rev-parse", "origin/master"))
        self.upstream("99.0.3")
        self.sync("--merge", "--push", "--install", "支持独立代理。", "Support a separate proxy.")
        self.assertEqual(self.git("rev-parse", "custom"), self.git("rev-parse", "origin/custom"))
        self.assertEqual(self.git("rev-parse", "master"), self.git("rev-parse", "official"))
        self.assertIn('APP_VERSION="99.0.4"', self.build.read_text())
        for log in self.logs:
            self.assertEqual(log.read_text().count("定制。"), 1)
            self.assertEqual(log.read_text().count("官方更新。"), 2)
        self.assertEqual(self.feature.read_text(), "定制代理\n")
        self.assertFalse(self.git("status", "--porcelain"))

    def test_never_push_back_to_upstream(self):
        self.upstream("99.0.2")
        self.git("remote", "set-url", "--push", "origin", self.git("remote", "get-url", "upstream"))
        self.assertIn("官方仓库", self.sync("--merge", "--push", success=False))
        self.assertEqual(self.git("rev-parse", "custom"), self.git("rev-parse", "origin/custom"))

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
        self.assertEqual(self.git("rev-parse", "custom"), self.git("rev-parse", "origin/custom"))


if __name__ == "__main__":
    unittest.main()
