"""Exercise the trusted wakeup shell without network access or real secrets."""
import os
from pathlib import Path
import subprocess
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = (ROOT / '.github/workflows/signal-shadowops-infra.yml').read_text()
SCRIPT = textwrap.dedent(WORKFLOW.split('        run: |\n', 1)[1])
SHA = 'a' * 40


class SignalTests(unittest.TestCase):
    def run_signal(self, *, current=SHA, secret='fixture'):
        with tempfile.TemporaryDirectory() as name:
            path = Path(name)
            gh = path / 'gh'
            gh.write_text('''#!/usr/bin/env python3
import os, pathlib, sys
if sys.argv[1] == "api":
    assert os.environ["GH_TOKEN"] == "reader"
    print(os.environ["CURRENT"])
elif sys.argv[1:] == ["workflow", "run", "pawn-action-private-release.yml", "--repo", "evilsysadmin/shadowops-infra", "--ref", "main", "-f", "operation=release", "-f", "source_sha=" + os.environ["SOURCE_SHA"]]:
    assert os.environ["GH_TOKEN"] == "fixture"
    pathlib.Path(os.environ["MARKER"]).write_text("sent")
else:
    raise SystemExit(2)
''')
            gh.chmod(0o755)
            env = {**os.environ, 'PATH': name + os.pathsep + os.environ['PATH'],
                   'SOURCE_SHA': SHA, 'CURRENT': current, 'SOURCE_READ_TOKEN': 'reader',
                   'INFRA_ACTIONS_TOKEN': secret, 'MARKER': str(path / 'sent')}
            result = subprocess.run(['bash', '-c', SCRIPT], env=env, text=True, capture_output=True)
            return result, (path / 'sent').exists()

    def test_only_current_sha_is_dispatched(self):
        result, sent = self.run_signal()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(sent)
        result, sent = self.run_signal(current='b' * 40)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(sent)

    def test_missing_secret_fails_closed(self):
        result, sent = self.run_signal(secret='')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(sent)


if __name__ == '__main__':
    unittest.main()
