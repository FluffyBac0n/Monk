"""Integration checks using real Mach-O binaries and Apple's symbol tools."""

import hashlib
from pathlib import Path
import subprocess
import tempfile
import unittest

from generate_native_dsym import generate, validate, uuids, validate_ios_platform


class NativeSymbolsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def binary(self, name, debug=True):
        source = self.root / f"{name}.c"
        source.write_text(f"int {name}(int value) {{ return value + 1; }}\n")
        binary = self.root / f"{name}.dylib"
        object_file = self.root / f"{name}.o"
        subprocess.run(
            ["xcrun", "clang", "-c", *(["-g"] if debug else []),
             str(source), "-o", str(object_file)], check=True, capture_output=True
        )
        subprocess.run(
            ["xcrun", "clang", "-dynamiclib", str(object_file), "-o", str(binary)],
            check=True, capture_output=True
        )
        return binary

    def test_real_symbols_preserve_binary_and_support_repeat_runs(self):
        binary = self.binary("native_asset")
        before = hashlib.sha256(binary.read_bytes()).hexdigest()
        output = self.root / "native_asset.framework.dSYM"
        generate(binary, output)
        validate(binary, output)
        timestamp = output.stat().st_mtime_ns
        generate(binary, output)
        self.assertEqual(timestamp, output.stat().st_mtime_ns)
        self.assertEqual(before, hashlib.sha256(binary.read_bytes()).hexdigest())

    def test_replaces_stale_symbols_with_matching_symbols(self):
        first, second = self.binary("first"), self.binary("second")
        output = self.root / "native_asset.framework.dSYM"
        generate(first, output)
        with self.assertRaisesRegex(ValueError, "do not match"):
            validate(second, output)
        generate(second, output)
        self.assertEqual(uuids(second), uuids(output))

    def test_missing_debug_data_does_not_replace_valid_symbols(self):
        first, stripped = self.binary("first"), self.binary("stripped", debug=False)
        output = self.root / "native_asset.framework.dSYM"
        generate(first, output)
        with self.assertRaisesRegex(ValueError, "no DWARF"):
            generate(stripped, output)
        validate(first, output)

    def test_device_platform_accepts_ios_and_rejects_arm64_simulator(self):
        source = self.root / "platform.c"
        source.write_text("int platform_test(void) { return 1; }\n")
        for sdk, target, valid in [
            ("iphoneos", "arm64-apple-ios15.0", True),
            ("iphonesimulator", "arm64-apple-ios15.0-simulator", False),
        ]:
            binary = self.root / f"{sdk}.dylib"
            subprocess.run(
                ["xcrun", "--sdk", sdk, "clang", "-target", target,
                 "-dynamiclib", str(source), "-o", str(binary)],
                check=True, capture_output=True,
            )
            if valid:
                validate_ios_platform(binary)
            else:
                with self.assertRaisesRegex(ValueError, "must target IOS"):
                    validate_ios_platform(binary)


if __name__ == "__main__":
    unittest.main()
