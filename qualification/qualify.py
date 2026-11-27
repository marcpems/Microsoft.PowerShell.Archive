import argparse
import hashlib
import json
import os
from pathlib import Path
import random
import statistics
import subprocess
import time
import zipfile

p = argparse.ArgumentParser()
p.add_argument("--baseline", required=True)
p.add_argument("--candidate", required=True)
p.add_argument("--output", required=True)
p.add_argument("--pwsh", default="pwsh")
p.add_argument("--pairs", type=int, default=7)
p.add_argument("--shape", choices=["mixed", "bulk"], default="mixed")
a = p.parse_args()
a.baseline = str(Path(a.baseline).resolve())
a.candidate = str(Path(a.candidate).resolve())
root = Path(a.output).resolve()
root.mkdir(parents=True, exist_ok=True)
fixture = root / "fixture"
fixture.mkdir(exist_ok=True)
rng = random.Random(9162026)
manifest = {}
for i in range(200 if a.shape == "mixed" else 8):
    name = f"group{i % 4}/item[{i:03d}]-é.dat"
    path = fixture / name
    path.parent.mkdir(exist_ok=True)
    size = [0, 4095, 4096, 4097, 65537, 262145, 1048577][i % 7]
    if a.shape == "bulk":
        size = 8 * 1024 * 1024 + 17
    unit = b"Public synthetic archive payload.\n"
    data = rng.randbytes(size) if i % 2 and a.shape == "mixed" else (unit * ((size // len(unit)) + 1))[:size]
    path.write_bytes(data)
    os.utime(path, (1700000000, 1700000000))
    manifest["fixture/" + name] = {"sha256": hashlib.sha256(data).hexdigest(), "size": len(data)}
(fixture / "empty").mkdir(exist_ok=True)
os.utime(fixture / "empty", (1700000000, 1700000000))
(root / "manifest.json").write_text(json.dumps(manifest, indent=2))
samples = []
reference = None
worker = Path(__file__).with_name("archive-worker.ps1")
try:
    for pair in range(-1, a.pairs):
        order = ["baseline", "candidate"] if pair % 2 == 0 else ["candidate", "baseline"]
        for arm in order:
            dest = root / f"{pair}-{arm}.zip"
            dest.unlink(missing_ok=True)
            started = time.perf_counter()
            cp = subprocess.run([a.pwsh, "-NoProfile", "-File", str(worker), "-ModulePath", getattr(a, arm),
                                 "-SourcePath", str(fixture), "-DestinationPath", str(dest)],
                                capture_output=True, text=True, timeout=180, encoding="utf-8")
            wall_ms = (time.perf_counter() - started) * 1000
            (root / f"{pair}-{arm}.stderr.txt").write_text(cp.stderr, encoding="utf-8")
            cp.check_returncode()
            metrics = json.loads(cp.stdout)
            verify_start = time.perf_counter()
            entries = {}
            extracted = root / f"extracted-{pair}-{arm}"
            with zipfile.ZipFile(dest) as z:
                z.extractall(extracted)
                for e in z.infolist():
                    if not e.is_dir():
                        data = (extracted / e.filename).read_bytes()
                        assert {"sha256": hashlib.sha256(data).hexdigest(), "size": len(data)} == manifest[e.filename]
                    entries[e.filename] = [e.file_size, e.compress_size, e.CRC, e.compress_type,
                                           e.date_time, e.external_attr, e.is_dir()]
                assert {e.filename for e in z.infolist() if not e.is_dir()} == set(manifest)
            # Empty-directory timestamps are assigned at creation by upstream, not copied from the source.
            # Compare all file metadata and directory identity/attributes, excluding only that clock field.
            comparable = {k: (v[:4] + [None] + v[5:] if v[-1] else v) for k, v in entries.items()}
            if reference is None:
                reference = comparable
            assert comparable == reference, "Archive metadata differs"
            samples.append(dict(pair=pair, arm=arm, wall_ms=wall_ms, verify_ms=(time.perf_counter()-verify_start)*1000,
                                entries=len(entries), **metrics))
finally:
    (root / "samples.json").write_text(json.dumps(samples, indent=2))
summary = {}
for arm in ["baseline", "candidate"]:
    rows = [s for s in samples if s["arm"] == arm and s["pair"] >= 0]
    summary[arm] = {key: {"median": statistics.median(s[key] for s in rows),
                          "min": min(s[key] for s in rows), "max": max(s[key] for s in rows),
                          "raw": [s[key] for s in rows]}
                    for key in ["create_ms", "import_ms", "wall_ms", "verify_ms"]}
(root / "summary.json").write_text(json.dumps(summary, indent=2))
print(json.dumps(summary, indent=2))
