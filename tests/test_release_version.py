"""Exercise the linked version receipt and production packaging guards."""
from pathlib import Path
import hashlib
import re
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
plugin = Path(sys.argv[1])
version = (root / "VERSION").read_text(encoding="ascii").strip()
if not re.fullmatch(r"[1-9][0-9]*\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", version) or sys.argv[2] != version:
    raise SystemExit("CMake and the stable release version must agree")
receipt = plugin.with_name(plugin.name + ".version")
if receipt.read_text(encoding="ascii").split() != [version, hashlib.sha256(plugin.read_bytes()).hexdigest()]:
    raise SystemExit("Link receipt does not match the built plugin")
with tempfile.TemporaryDirectory() as directory:
    stage = Path(directory)
    (stage / "tools").mkdir()
    (stage / "tools" / "make_addon.py").write_text("raise SystemExit('unexpected package')\n")
    (stage / "bastion.dll").write_bytes(b"stale")
    (stage / "bastion.dll.version").write_bytes(receipt.read_bytes())
    cmd = [sys.executable, "-B", str(root / "tools" / "package.py"), "--client", str(stage),
           "--build", str(stage), "--platform", "windows-x64", "--out", str(stage / "out")]
    for options, error in [(["--version", "0.1.0-preview.29"], "--version must match"),
                           (["--version", version], "Linked plugin or version mismatch")]:
        check = subprocess.run(cmd + options, capture_output=True, text=True)
        if check.returncode != 2 or error not in check.stderr:
            raise SystemExit("Unexpected packaging result: " + check.stderr)
