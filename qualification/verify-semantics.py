import hashlib
import json
from pathlib import Path
import sys
import zipfile

root = Path(sys.argv[1])
rows = json.loads((root / "semantics.json").read_text(encoding="utf-8-sig"))
for scenario in sorted({r["Scenario"] for r in rows}):
    pair = [r["Result"] for r in rows if r["Scenario"] == scenario]
    assert len(pair) == 2 and pair[0] == pair[1], scenario
    result = pair[0]
    if scenario == "normal":
        assert result["Output"] and result["Verbose"] and result["Warning"] and result["Progress"]
    if scenario in ("existing", "missing", "locked"):
        assert result["Error"] or result["Caught"], scenario
    if scenario == "whatif":
        assert not result["ArchiveExists"] and not result["Output"]
    if scenario in ("normal", "update"):
        archives = []
        for arm in ("baseline", "candidate"):
            metadata = {}
            with zipfile.ZipFile(root / f"{scenario}-{arm}.zip") as z:
                z.extractall(root / f"extracted-{scenario}-{arm}")
                for entry in z.infolist():
                    data = z.read(entry)
                    if not entry.is_dir():
                        source = root / entry.filename
                        if entry.filename.startswith("input/junction/"):
                            source = root / "junction-target" / entry.filename.removeprefix("input/junction/")
                        assert hashlib.sha256(data).digest() == hashlib.sha256(source.read_bytes()).digest()
                    metadata[entry.filename] = [entry.file_size, entry.compress_size, entry.CRC,
                        entry.external_attr, entry.compress_type, None if entry.is_dir() else entry.date_time]
            archives.append(metadata)
        assert archives[0] == archives[1], scenario
        assert "input/hidden.txt" not in archives[0]
print(f"{len(rows)//2} scenarios: identical output, errors, warnings, verbose and progress; ZIP extraction/hash/metadata passed")
