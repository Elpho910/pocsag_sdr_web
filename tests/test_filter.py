from pathlib import Path
import subprocess
import sys
import unittest


class FilterTests(unittest.TestCase):
    def test_dedup_and_payload_end(self):
        script = Path(__file__).resolve().parents[1] / 'scripts/pager-clean-filter.py'
        payload = 'A' * 2400 + ' FINAL marker.'
        lines = ['ignore', 'Alpha: ONE // Test.@@', 'Alpha: TWO // test',
                 'Alpha: <NUL>', 'Alpha: Second<DEL>', 'Alpha: Second',
                 'Alpha: ' + payload]
        result = subprocess.check_output([sys.executable, script],
                                         input='\n'.join(lines) + '\n', text=True,
                                         env={'DEDUP_WINDOW': '60'})
        self.assertEqual([row.split('Alpha: ')[1] for row in result.splitlines()],
                         ['ONE // Test.', 'Second', payload])
