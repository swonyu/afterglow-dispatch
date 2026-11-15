"""Host-only terminal receipt regressions. No native runner is started."""
import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("afterglow_native_qa", Path(__file__).with_name("run-native-qa.py"))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class TerminalResultTests(unittest.TestCase):
    def record(self):
        return {"status": "selected-native-checks-passed-review-pending",
                "phase_status": {name: "passed" if name == "core" else "unrun" for name in runner.PHASES}}

    def test_unchanged_source_keeps_selected_success(self):
        result = self.record()
        self.assertIsNone(runner.finalize_result(result, {"file": "before"}, lambda: {"file": "before"}))
        self.assertTrue(result["source_unchanged"])
        self.assertNotIn("core", result["unrun_phases"])

    def test_final_source_drift_invalidates_success(self):
        result = self.record()
        self.assertIsNotNone(runner.finalize_result(result, {"file": "before"}, lambda: {"file": "after"}))
        self.assertEqual(result["status"], "failed")
        self.assertFalse(result["source_unchanged"])

    def test_final_source_read_error_is_recorded(self):
        result = self.record()
        def unavailable():
            raise OSError("file disappeared")
        self.assertIsNotNone(runner.finalize_result(result, {"file": "before"}, unavailable))
        self.assertEqual(result["status"], "failed")
        self.assertEqual(result["final_source_error"], "file disappeared")

    def test_attempted_failure_is_not_reported_unrun(self):
        result = self.record(); result["phase_status"]["compact"] = "running"
        runner.finalize_result(result, None, lambda: {}, "assertion failed")
        self.assertEqual(result["phase_status"]["compact"], "failed")
        self.assertNotIn("compact", result["unrun_phases"])
        self.assertIn("campaign", result["unrun_phases"])

    def test_interrupted_phase_and_cleanup_failure_are_preserved(self):
        result = self.record(); result["status"] = "cleanup-incomplete"
        result["phase_status"]["compact"] = "running"
        runner.finalize_result(result, {"file": "before"}, lambda: {}, "interrupted", True)
        self.assertEqual(result["phase_status"]["compact"], "interrupted")
        self.assertEqual(result["status"], "cleanup-incomplete")


if __name__ == "__main__":
    unittest.main()
