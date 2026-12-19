"""为本机安装版固定字幕钥匙串组件与主程序签名。签名证书不加入系统信任列表。"""
import hashlib
import os
import plistlib
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

NAME = "idm-subtitle-keychain"
SOURCE = Path(__file__).with_name("subtitle_keychain.swift")
DIRECTORY = Path.home() / "Library/Application Support/IDM-Development"
LOGIN = Path.home() / "Library/Keychains/login.keychain-db"


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def create_identity(directory, keychain):
    config = directory / "signing.cnf"
    config.write_text("""[req]
prompt=no
distinguished_name=subject
x509_extensions=extensions
[subject]
CN=IDM Local Development
[extensions]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
""")
    key, cert = directory / "key.pem", directory / "cert.pem"
    run("/usr/bin/openssl", "req", "-config", config, "-x509", "-newkey", "rsa:3072",
        "-nodes", "-keyout", key, "-out", cert, "-days", "3650")
    fingerprint = run("/usr/bin/openssl", "x509", "-in", cert, "-noout", "-fingerprint", "-sha1")
    with key.open("ab") as f:
        f.write(cert.read_bytes())
    # 私钥导入后不可导出，只允许系统 codesign 使用。临时文件在私有目录中。
    run("/usr/bin/security", "import", key, "-f", "pemseq", "-k", keychain, "-x", "-T", "/usr/bin/codesign")
    key.unlink()
    return fingerprint.split("=")[-1].replace(":", "").upper()


def prepare(app, directory, keychain):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    channel = str(info.get("SDDevBuild"))
    if channel not in ("0", "1"):
        sys.exit("无法识别安装包的发布渠道，已停止。")
    release = channel == "0"
    if release and not all((directory / name).is_file() for name in ("identity", NAME, "digest")):
        sys.exit("正式版只能沿用本机已有签名身份和字幕组件，缺少文件，请先恢复。")
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    if directory.is_symlink() or directory.stat().st_uid != os.getuid() or directory.stat().st_mode & 0o077:
        sys.exit("本机开发签名目录必须归当前用户独占。")
    pin = directory / "identity"
    helper = directory / NAME
    if any(file.is_symlink() for file in (pin, helper, directory / "digest")):
        sys.exit("签名目录中的文件不能是符号链接。")
    if not pin.exists():
        if release or helper.exists() or (directory / "digest").exists():
            sys.exit("本机开发签名记录不完整，已停止。请恢复原签名目录。")
        with tempfile.TemporaryDirectory(dir=directory) as tmp:
            pin.write_text(create_identity(Path(tmp), keychain))
    signer = pin.read_text().strip()
    if not re.fullmatch("[A-F0-9]{40}", signer) or signer not in run(
            "/usr/bin/security", "find-identity", "-p", "codesigning", keychain):
        sys.exit("找不到 IDM 本机签名身份，请检查登录钥匙串。不会回退到临时签名。")

    source = SOURCE.read_bytes().replace(b"__IDM_SIGNER__", signer.encode())
    digest = directory / "digest"
    source_hash = hashlib.sha256(source).hexdigest()
    if not release and not helper.exists() and not digest.exists():
        with tempfile.TemporaryDirectory(dir=directory) as tmp:
            swift = Path(tmp) / "main.swift"
            swift.write_bytes(source)
            binary = Path(tmp) / NAME
            run("/usr/bin/swiftc", "-O", swift, "-o", binary)
            run("/usr/bin/codesign", "--force", "-s", "-", "--identifier",
                "io.github.git-qiaozq.idm.subtitle-keychain", "-o", "runtime", binary)
            digest.write_text(source_hash + " " + hashlib.sha256(binary.read_bytes()).hexdigest())
            binary.rename(helper)
    if not helper.is_file() or not digest.is_file() or helper.is_symlink():
        sys.exit("本机字幕钥匙串组件不完整，已停止打包。")
    binary_hash = hashlib.sha256(helper.read_bytes()).hexdigest()
    if digest.read_text() != source_hash + " " + binary_hash:
        sys.exit("字幕钥匙串组件或源码已变化，需要单独核对迁移，已停止打包。")
    run("/usr/bin/codesign", "--verify", "--strict", helper)
    target = app / "Contents/MacOS" / NAME
    shutil.copy2(helper, target)
    run("/usr/bin/plutil", "-insert", "IDMSubtitleHelperSHA256", "-string", binary_hash,
        app / "Contents/Info.plist")
    return signer


if __name__ == "__main__":
    os.umask(0o077)
    app = Path(sys.argv[1])
    installed = Path("/Applications/IDM.app/Contents/Info.plist")
    if installed.is_file():
        digest = plistlib.loads(installed.read_bytes()).get("IDMSubtitleHelperSHA256")
        cached = DIRECTORY / NAME
        if digest and (not cached.is_file() or digest != hashlib.sha256(cached.read_bytes()).hexdigest()):
            sys.exit("本机字幕钥匙串组件与已安装版本不一致，请先恢复原组件。")
    print(prepare(app, DIRECTORY, LOGIN))
