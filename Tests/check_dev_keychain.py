"""macOS 手工集成测试：python3 -B Tests/check_dev_keychain.py。仅使用随机测试条目。"""
import hashlib
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "script"))
import dev_signing


def run(*args):
    subprocess.run(args, check=True, timeout=60)


def verify(folder, keychain):
    account = "fixture." + str(uuid.uuid4())
    service = "io.github.git-qiaozq.idm.test." + str(uuid.uuid4())
    app = folder / "IDM.app"
    mac = app / "Contents/MacOS"
    mac.mkdir(parents=True)
    pin = folder / "signing"
    helper = mac / dev_signing.NAME

    # 测试包自带独立证书和服务名，不能访问真实字幕条目。
    source = dev_signing.SOURCE.read_text().replace('"io.github.git-qiaozq.idm.subtitles.dev"', f'"{service}.new"')
    source = source.replace('"/Applications/IDM.app", NSHomeDirectory() + "/Applications/IDM.app"',
                            '"' + app.as_posix() + '"')
    assert f'"{service}.new"' in source and app.as_posix() in source
    dev_signing.SOURCE = folder / "test-helper.swift"
    dev_signing.SOURCE.write_text(source)
    main = folder / "main.swift"
    vault = ROOT / "Sources/IDM/SubtitleCredentialStore.swift"
    code = vault.read_text().split("final class SubtitleCredentialStore:")[0]
    code = code.replace("private struct DeviceSubtitleVault", "struct DeviceSubtitleVault")
    code = code.replace('"io.github.git-qiaozq.idm.subtitles"', f'"{service}.old"')
    assert f'"{service}.old"' in code
    code += """
let bundle = Bundle.main
let original = DeviceSubtitleVault()
let vault = DevelopmentSubtitleVault(
    helper: bundle.bundleURL.appendingPathComponent("Contents/MacOS/idm-subtitle-keychain"),
    digest: bundle.object(forInfoDictionaryKey:"IDMSubtitleHelperSHA256") as! String,
    original: original)
let account = CommandLine.arguments[1]
do {
    let version = Int("VERSION")!
    if version == 1 && CommandLine.arguments.count == 2 { try original.put("sample", account: account) }
    let access: SubtitleKeyAccess = version == 1 ? .userInitiated : .launch
    guard try vault.read(account, access: access) == "sample" else { exit(2) }
    if version == 1 {
        guard try original.read(account, access: .userInitiated) == "sample" else { exit(6) }
    } else {
        try vault.remove(account)
        guard (try? vault.read(account, access: .launch)) == nil else { exit(7) }
    }
} catch { exit(3) }
"""
    ident = "io.github.git-qiaozq.idm"
    hashes = []
    for version in ("1", "2"):
        info = dict(CFBundleIdentifier=ident, CFBundleExecutable="IDM",
                    CFBundlePackageType="APPL", CFBundleVersion=version, SDDevBuild="1" if version == "1" else "0")
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
        main.write_text(code.replace("VERSION", version))
        run("swiftc", main, ROOT / "Sources/IDM/DevelopmentSubtitleVault.swift", "-o", mac / "IDM")
        signer = dev_signing.prepare(app, pin, keychain)
        run("codesign", "-f", "-s", signer, "--keychain", keychain, "-i", ident,
            "--options", "runtime", "--timestamp=none", app)
        run("codesign", "--verify", "--strict", "--deep", app)
        hashes.append(tuple(hashlib.sha256(path.read_bytes()).digest() for path in (mac / "IDM", helper)))
        if version == "2":
            assert hashes[0][0] != hashes[1][0] and hashes[0][1] == hashes[1][1]
        run(mac / "IDM", account)
        if version == "1":
            # 直接调用不得读取，主程序身份或签名不匹配时也必须拒绝。
            request = ('{"operation":"read","account":"' + account + '"}').encode()
            direct = subprocess.run([helper], input=request, capture_output=True, timeout=5)
            assert direct.returncode == 1 and not direct.stdout
            run("codesign", "-f", "-s", "-", "-i", ident, app)
            assert subprocess.run([mac / "IDM", account, "denied"], timeout=5).returncode == 3
    print("两个版本主程序不同，组件一致；旧条目迁移、跨版本读取、删除和拒绝未授权调用均通过。")


if __name__ == "__main__":
    os.umask(0o077)
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        chain = work / "test.keychain-db"
        run("security", "create-keychain", "-p", "", chain)
        try:
            run("security", "unlock-keychain", "-p", "", chain)
            verify(work, chain)
        finally:
            run("security", "delete-keychain", chain)
