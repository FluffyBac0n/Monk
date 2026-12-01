#!/usr/bin/env python3
"""Preserve real native-asset symbols that Flutter does not copy into the archive.

Never manufacture UUID-only dSYMs for stripped third-party frameworks. A symbol
bundle must match the binary and contain actual DWARF compilation units.
"""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


def xcrun(*args):
    result = subprocess.run(
        ["xcrun", *map(str, args)], capture_output=True, text=True, check=True
    )
    return result.stdout


def uuids(path):
    matches = set(re.findall(
        r"UUID: ([A-Fa-f0-9-]+) \(([^)]+)\)", xcrun("dwarfdump", "--uuid", path)
    ))
    if not matches:
        raise ValueError(f"No Mach-O UUIDs in {path}")
    return matches


def validate_ios_platform(binary):
    """Reject cached simulator native assets in a physical-device archive."""
    platforms = re.findall(r"^\s*platform\s+(\S+)", xcrun("vtool", "-show-build", binary), re.M)
    if not platforms or any(platform != "IOS" for platform in platforms):
        raise ValueError(
            "Native framework must target IOS for a device archive; found "
            f"{platforms or 'no platform'}. Run flutter clean before rebuilding."
        )


def validate(binary, symbols):
    if uuids(binary) != uuids(symbols):
        raise ValueError("dSYM UUIDs/architectures do not match the framework")
    if "DW_TAG_compile_unit" not in xcrun("dwarfdump", "--debug-info", symbols):
        raise ValueError("dSYM has no DWARF compilation units; original debug data is required")
    xcrun("dwarfdump", "--verify", symbols)


def generate(binary, output):
    binary, output = Path(binary), Path(output)
    if not binary.is_file():
        raise ValueError(f"Missing native framework binary: {binary}")
    if output.suffix != ".dSYM" or output.is_symlink():
        raise ValueError("Output must be a non-symlink .dSYM bundle")
    if output.exists():
        try:
            validate(binary, output)
            print(f"Verified existing symbols: {output.name}")
            return
        except (ValueError, subprocess.CalledProcessError):
            # An incremental build may leave symbols for the previous binary.
            # Keep them until the replacement has passed all checks.
            pass
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="native-symbols-", dir=output.parent) as temp:
        candidate = Path(temp) / output.name
        xcrun("dsymutil", binary, "-o", candidate)
        validate(binary, candidate)
        if output.exists():
            shutil.rmtree(output)
        shutil.move(str(candidate), output)
    print(f"Generated and verified symbols: {output.name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        if os.environ.get("PLATFORM_NAME") == "iphoneos":
            validate_ios_platform(args.binary)
        generate(args.binary, args.output)
    except (ValueError, subprocess.CalledProcessError, OSError) as error:
        parser.exit(1, f"error: Native symbol generation failed: {error}\n")
