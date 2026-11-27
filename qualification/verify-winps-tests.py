import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

root = Path(sys.argv[1])
results = {}
for arm in ("baseline", "candidate"):
    document = ET.parse(root / f"{arm}-winps-tests.xml").getroot()
    cases = document.findall(".//test-case")
    failures = {case.attrib["name"]: case.findtext("failure/message")
                for case in cases if case.attrib.get("result") == "Failure"}
    results[arm] = {"total": len(cases), "failures": failures,
                    "passed": sum(c.attrib.get("result") == "Success" for c in cases),
                    "not_run": sum(c.attrib.get("executed") == "False" for c in cases)}
    if arm == "candidate":
        added = [c for c in cases if "Preserves all bytes when copying" in c.attrib["name"]]
        assert len(added) == 3 and all(c.attrib["result"] == "Success" for c in added)
(root / "winps-comparison.json").write_text(json.dumps(results, indent=2))
assert results["baseline"]["failures"] == results["candidate"]["failures"], results
assert len(results["baseline"]["failures"]) <= 1, results
assert all("Validate error from Expand-Archive when invalid path" in name
           for name in results["baseline"]["failures"]), results
print(json.dumps(results, indent=2))
print("No Windows PowerShell regression; existing Expand-Archive failure retained, not counted as passing.")
