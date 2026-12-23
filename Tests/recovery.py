"""Kill only the isolated UI fixture and check durable recovery in a new process."""
import subprocess
import time
from pathlib import Path

root = Path(".build/test")
program = str(root / "SheetLiteTest")
draft = root / "recovery/draft"
draft.unlink(missing_ok=True)
with subprocess.Popen([program, "--draft"]) as child:
    try:
        for _ in range(150):
            if draft.is_file():
                break
            time.sleep(.1)
        assert draft.is_file() and child.poll() is None
    finally:
        child.kill()
subprocess.run([program, "--resume"], check=True, timeout=15)
assert not draft.exists()
