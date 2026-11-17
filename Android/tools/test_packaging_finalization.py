"""Host-only regressions: source verification failure must still reach cleanup."""
import unittest
from build_android import final_sources_and_cleanup


class FinalizationTests(unittest.TestCase):
    def test_source_read_failure_records_error_and_runs_cleanup(self):
        events = []; report = {"status": "packaged-unsigned-runtime-unverified"}
        def read():
            events.append("read")
            raise FileNotFoundError("candidate source disappeared")
        final_sources_and_cleanup(report, {"source": "before"}, read, lambda: events.append("cleanup"))
        self.assertEqual(events, ["read", "cleanup"])
        self.assertEqual(report["status"], "source-unverified")
        self.assertFalse(report["source_unchanged"])
        self.assertIn("candidate source disappeared", report["final_source_error"])

    def test_source_mismatch_fails_but_runs_cleanup(self):
        events = []; report = {"status": "packaged-unsigned-runtime-unverified"}
        final_sources_and_cleanup(report, {"source": "before"}, lambda: {"source": "after"}, lambda: events.append("cleanup"))
        self.assertEqual(events, ["cleanup"])
        self.assertEqual(report["status"], "source-changed")

    def test_unchanged_source_retains_prior_status_and_runs_cleanup(self):
        events = []; report = {"status": "packaged-unsigned-runtime-unverified"}
        final_sources_and_cleanup(report, {"source": "before"}, lambda: {"source": "before"}, lambda: events.append("cleanup"))
        self.assertEqual(events, ["cleanup"])
        self.assertTrue(report["source_unchanged"])
        self.assertEqual(report["status"], "packaged-unsigned-runtime-unverified")

    def test_interruption_during_source_read_still_runs_cleanup(self):
        events = []; report = {"status": "failed"}
        def read(): raise KeyboardInterrupt("interrupted source read")
        final_sources_and_cleanup(report, {}, read, lambda: events.append("cleanup"))
        self.assertEqual(events, ["cleanup"])
        self.assertEqual(report["status"], "source-unverified")
        self.assertIn("KeyboardInterrupt", report["final_source_error"])

    def test_cleanup_can_record_retained_lock_without_losing_source_error(self):
        report = {"status": "failed"}
        def read(): raise OSError("read failed")
        def cleanup():
            report["status"] = "cleanup-unresolved"
            report["cleanup_error"] = "owner identity changed; retained"
        final_sources_and_cleanup(report, {}, read, cleanup)
        self.assertEqual(report["status"], "cleanup-unresolved")
        self.assertIn("read failed", report["final_source_error"])
        self.assertIn("retained", report["cleanup_error"])


if __name__ == "__main__":
    unittest.main()
