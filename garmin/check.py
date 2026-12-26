#!/usr/bin/env python3
"""Check resources and optionally compile and test every declared Connect IQ product."""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import uuid
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent


def check():
    manifest = ET.parse(ROOT / "manifest.xml")
    targets = [node.attrib["id"] for node in manifest.findall(".//{*}product")]
    if not targets or len(set(targets)) != len(targets):
        raise SystemExit("Missing or repeated Connect IQ product")
    if [node.text for node in manifest.findall(".//{*}language")] != ["eng"]:
        raise SystemExit("The watch interface is English only")
    for path in [*(ROOT / "resources").glob("*.xml"), *ROOT.glob("icon-*/*.xml")]:
        for bitmap in ET.parse(path).iter("bitmap"):
            asset = path.parent / bitmap.attrib["filename"]
            if not asset.is_file():
                raise SystemExit(f"Missing asset {asset}")
    return targets


def test(target, directory, source):
    program = directory / f"{target}.prg"
    subprocess.run(["monkeyc", "-f", "monkey.jungle;simulator.jungle", "-d", target,
                    "-y", os.environ["CIQ_KEY"], "-o", program, "-t", "-w"], cwd=source, check=True)
    run = subprocess.run(["monkeydo", program, target, "-t"], text=True, timeout=90,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(run.stdout, flush=True)
    # SDK 9.3.1 on macOS returns 1 for an explicitly passing test suite.
    passed = re.search(r"Ran (\d+) tests\s+PASSED \(passed=(\d+), failed=0, errors=0\)\s*$", run.stdout)
    if run.returncode not in (0, 1) or not passed or int(passed[1]) == 0 or passed[1] != passed[2]:
        raise SystemExit(f"Tests failed for {target} (monkeydo exit {run.returncode})")
    print(f"{target}: {passed[1]} passed, monkeydo exit {run.returncode}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator", action="store_true", help="requires the running Garmin simulator and CIQ_KEY")
    parser.add_argument("--compile", action="store_true", help="build release programs into a temporary directory")
    parser.add_argument("--device", help="limit compilation or simulation to one product")
    args = parser.parse_args()
    products = check()
    if args.device:
        if args.device not in products:
            parser.error(f"Unknown product {args.device}")
        products = [args.device]
    if args.simulator or args.compile:
        with tempfile.TemporaryDirectory() as output:
            directory = Path(output)
            if args.simulator:
                # The tests clear Storage. Use a disposable app ID even when testing a single device.
                source = directory / "garmin"
                shutil.copytree(ROOT, source)
                (directory / "iphone").symlink_to(ROOT.parent / "iphone", target_is_directory=True)
                manifest = ET.parse(source / "manifest.xml")
                manifest.find(".//{*}application").set("id", uuid.uuid4().hex)
                ET.register_namespace("iq", "http://www.garmin.com/xml/connectiq")
                manifest.write(source / "manifest.xml", encoding="utf-8")
            for product in products:
                if args.compile:
                    subprocess.run(["monkeyc", "-f", "monkey.jungle", "-d", product, "-r", "-w",
                                    "-y", os.environ["CIQ_KEY"], "-o", directory / f"{product}-release.prg"],
                                   cwd=ROOT, check=True)
                if args.simulator:
                    test(product, directory, source)
