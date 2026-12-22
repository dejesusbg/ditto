#!/usr/bin/env python3
"""Ask Ditto for its first command for every line of evals/requests.txt. Nothing is run.
Usage: scripts/plan.py [--with claude|codex|agy] [file] (build first: swift build)"""
import subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

root = Path(__file__).resolve().parent.parent
cli = subprocess.check_output(["swift", "build", "--show-bin-path"], cwd=root, text=True).strip() + "/ditto-cli"
args = sys.argv[1:]
model = [args.pop(0), args.pop(0)] if args[:1] == ["--with"] else []
requests = [l.strip() for l in (Path(args[0]) if args else root / "evals/requests.txt").read_text().splitlines() if l.strip()]

def plan(request):
    r = subprocess.run([cli, "--plan", "--fresh", *model, request], capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=90)
    return f"## {request}\n{r.stdout.strip()}{r.stderr.strip()}\n"

with ThreadPoolExecutor(6) as pool:
    for text in pool.map(plan, requests):
        print(text)
