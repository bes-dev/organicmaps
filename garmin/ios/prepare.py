#!/usr/bin/env python3
"""Build a variant-specific Info.plist without registering Garmin on other installs."""

import plistlib
import subprocess
from pathlib import Path


def main():
    root = Path(__file__).resolve().parents[2]
    base = root / "iphone/Maps/OMaps.plist"
    destination = root / "build-garmin/OMaps.plist"
    info = plistlib.loads(base.read_bytes())
    info["CFBundleURLTypes"].append({
        "CFBundleTypeRole": "Viewer",
        "CFBundleURLSchemes": ["organicmaps-garmin"],
    })
    info["LSApplicationQueriesSchemes"].append("gcm-ciq")
    # Localized usage descriptions are generated from data/strings/strings.txt.
    strings = root / "iphone/Maps/LocalizedStrings/Garmin.strings"
    key = "NSBluetoothAlwaysUsageDescription"
    info[key] = subprocess.check_output(["plutil", "-extract", key, "raw", strings], text=True).strip()
    destination.parent.mkdir(exist_ok=True)
    destination.write_bytes(plistlib.dumps(info, sort_keys=False))


if __name__ == "__main__":
    main()
