"""Run after the native CLI is installed. Writes only new offline renders."""
import argparse
import json
from pathlib import Path
import subprocess
from reference import analyze, root

parser = argparse.ArgumentParser()
parser.add_argument("directory", type=Path)
parser.add_argument("--engine", default=str(Path.home()/".local/bin/claura-engine"))
args = parser.parse_args()
args.directory.mkdir(parents=True, exist_ok=False)
results = {}
for element in ("earth", "water", "air", "fire", "space"):
    path = args.directory/(element+".wav")
    preset = json.loads((root/"Sources/ClauraKit/Presets"/(element+".json")).read_text())
    result = subprocess.check_output([
        args.engine, "benchmark", "--preset", element, "--seed", "13610",
        "--duration", "120", "--output", str(path)
    ], text=True)
    report = json.loads(result)
    report.update(analyze(path, preset["frequency"], 120))
    report["withinOfflineTargets"] = report["offlineCorePercent"] < 3 and report["maxRSSBytes"] < 50_000_000
    results[element] = report
    print(element, report, flush=True)
    (args.directory/"native.json").write_text(json.dumps(results, indent=2)+"\n")
if not all(row["withinOfflineTargets"] for row in results.values()):
    raise SystemExit("Review offline CPU and memory targets in native.json")
