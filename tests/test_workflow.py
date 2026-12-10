"""Checks that scripts/build_workflow.sh makes a valid Quick Action bundle."""

import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = "$HOME/Library/Application Support/FileConverter/convert.sh"


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.bundle = Path(self._tmp.name) / "Convert File.workflow"
        subprocess.run(
            ["bash", str(ROOT / "scripts" / "build_workflow.sh"), str(self.bundle), SCRIPT],
            check=True, capture_output=True,
        )

    def tearDown(self):
        self._tmp.cleanup()

    def load(self, name):
        with open(self.bundle / "Contents" / name, "rb") as f:
            return plistlib.load(f)

    def test_info_plist_registers_finder_service(self):
        (service,) = self.load("Info.plist")["NSServices"]
        self.assertEqual(service["NSMenuItem"]["default"], "Convert File")
        self.assertEqual(service["NSMessage"], "runWorkflowAsService")
        self.assertEqual(service["NSRequiredContext"]["NSApplicationIdentifier"], "com.apple.finder")
        self.assertIn("public.item", service["NSSendFileTypes"])

    def test_run_shell_script_action(self):
        doc = self.load("document.wflow")
        (entry,) = doc["actions"]
        params = entry["action"]["ActionParameters"]
        self.assertEqual(params["shell"], "/bin/zsh")
        self.assertEqual(params["inputMethod"], 1)  # pass input as arguments
        self.assertEqual(params["COMMAND_STRING"], f'exec "{SCRIPT}" "$@"')
        meta = doc["workflowMetaData"]
        self.assertEqual(meta["workflowTypeIdentifier"], "com.apple.Automator.servicesMenu")
        self.assertEqual(meta["serviceInputTypeIdentifier"], "com.apple.Automator.fileSystemObject")

    def test_command_runs_the_script_with_quotes_intact(self):
        # The command must survive the path's space when zsh runs it.
        params = self.load("document.wflow")["actions"][0]["action"]["ActionParameters"]
        cmd = params["COMMAND_STRING"].replace("exec ", "print -rl -- ", 1)
        out = subprocess.run(
            ["zsh", "-c", cmd, "zsh", "/tmp/a b.png", "/tmp/c.pdf"],
            check=True, capture_output=True, text=True,
            env={"HOME": "/Users/test", "PATH": "/usr/bin:/bin"},
        ).stdout.splitlines()
        self.assertEqual(out, [
            "/Users/test/Library/Application Support/FileConverter/convert.sh",
            "/tmp/a b.png", "/tmp/c.pdf",
        ])


if __name__ == "__main__":
    unittest.main()
