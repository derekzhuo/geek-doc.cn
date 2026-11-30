import json
import unittest
from pathlib import Path

from check_coverage import TARGET, integrity_errors, recompute


class CoverageCheckerTest(unittest.TestCase):
    def test_cross_vector_window_is_not_a_hit(self):
        vectors = [
            {"name": "left", "history": ["IDLE", "FAIL1", "FAIL2"]},
            {"name": "right", "history": ["RECOVER", "DONE", "IDLE"]},
        ]
        _, _, segmented_hits = recompute(vectors)
        flattened = [state for vector in vectors for state in vector["history"]]
        flattened_hits = sum(
            flattened[index:index + 4] == TARGET
            for index in range(len(flattened) - 3)
        )
        self.assertEqual(flattened_hits, 1)
        self.assertEqual(segmented_hits, 0)
        print("SELFTEST cross_vector flattened_hits=1 segmented_hits=0 PASS")

    def test_collector_fields_must_match_history(self):
        path = Path(__file__).resolve().parent / "results" / "baseline.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        states, transitions, hits = recompute(data["vectors"])
        self.assertEqual(integrity_errors(data, states, transitions, hits), [])

        data["scenario_hits"] = 1
        errors = integrity_errors(data, states, transitions, hits)
        self.assertTrue(any("scenario_hits" in error for error in errors))
        print("SELFTEST reported_hit_tamper rejected PASS")

        data["scenario_hits"] = hits
        data["scenario_pattern"] = ["FAIL1", "FAIL2", "RECOVER"]
        errors = integrity_errors(data, states, transitions, hits)
        self.assertIn("scenario_pattern", errors)
        print("SELFTEST pattern_tamper rejected PASS")


if __name__ == "__main__":
    unittest.main(verbosity=2)
