import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/run-pager-decode.sh"


class DecoderCommandTests(unittest.TestCase):
    def run_decoder(self, settings=None, fail_rtl=False):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            # Substitute only filesystem endpoints; exercise the actual command builder.
            script = SCRIPT.read_text().replace('/var/lib/pager', tmp)
            script = script.replace('/usr/local/bin/pager-clean-filter.py', 'fake_filter')
            harness = r'''
rtl_fm() { printf '%s\n' "$@" > "$CAPTURE/rtl"; return "$RTL_STATUS"; }
multimon-ng() { printf '%s\n' "$@" > "$CAPTURE/mm"; cat; }
fake_filter() { cat; }
'''
            env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"),
                   "CAPTURE": tmp, "RTL_STATUS": "7" if fail_rtl else "0"}
            env.update(settings or {})
            result = subprocess.run(["bash", "-c", harness + script], env=env,
                                    capture_output=True, text=True, timeout=5)
            rtl = (directory / "rtl").read_text().splitlines()
            mm = (directory / "mm").read_text().splitlines()
            return result, rtl, mm

    def test_reference_profile(self):
        profile = {}
        for line in (ROOT / "config/pi-reference.env").read_text().splitlines():
            if line and not line.startswith("#"):
                key, value = line.split("=", 1)
                profile[key] = shlex.split(value)[0]
        result, rtl, mm = self.run_decoder(profile)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(rtl, ['-d', '0', '-E', 'dc', '-F', '9', '-A', 'std',
                               '-g', '24', '-p', '1', '-f', '148.7125M',
                               '-s', '22050', '-'])
        self.assertEqual(mm, ['-q', '-b', '1', '-c', '-a', 'POCSAG512',
                              '-a', 'POCSAG1200', '-a', 'POCSAG2400',
                              '-f', 'alpha', '-t', 'raw', '/dev/stdin'])

    def test_defaults_and_alias_precedence(self):
        _, rtl, mm = self.run_decoder()
        self.assertEqual(rtl[rtl.index('-F') + 1], '0')
        self.assertEqual(rtl[rtl.index('-A') + 1], 'fast')
        self.assertNotIn('-g', rtl)
        self.assertNotIn('-p', rtl)
        self.assertEqual(mm[mm.index('-b') + 1], '1')
        _, rtl, mm = self.run_decoder({'RTL_AGC_MODE': 'std', 'MULTIMON_BATCH': '2'})
        self.assertEqual(rtl[rtl.index('-A') + 1], 'std')
        self.assertEqual(mm[mm.index('-b') + 1], '2')
        _, rtl, mm = self.run_decoder({'RTL_AGC_MODE': 'fast', 'RTL_ATAN_MODE': 'std',
                                       'MULTIMON_BATCH': '2', 'BCH_LEVEL': '1'})
        self.assertEqual(rtl[rtl.index('-A') + 1], 'std')
        self.assertEqual(mm[mm.index('-b') + 1], '1')

    def test_failure_propagates_without_retry_or_sourcing(self):
        with tempfile.TemporaryDirectory() as tmp:
            config = Path(tmp) / 'malicious.env'
            marker = Path(tmp) / 'sourced'
            config.write_text('touch ' + shlex.quote(str(marker)) + '\n')
            result, _, _ = self.run_decoder({'CONFIG_FILE': str(config)}, fail_rtl=True)
            self.assertEqual(result.returncode, 7)
            self.assertFalse(marker.exists())


if __name__ == '__main__':
    unittest.main()
