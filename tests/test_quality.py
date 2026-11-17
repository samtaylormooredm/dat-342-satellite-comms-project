"""Tests for Silver validation using small, in-memory DataFrames."""

from pathlib import Path
import sys
import tempfile
import unittest

from pyspark.sql import SparkSession

# Support unittest discovery and execution from a Databricks notebook.
REPO_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO_ROOT))
from silver.quality import (
    apply_quality_rules,
    check_quarantine_rate,
    load_rules,
    split_quarantine,
)


class QualityTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Reuse Databricks compute; local runs use Spark's local master.
        cls.spark = getattr(cls, "spark", None)
        if cls.spark is None:
            cls.spark = SparkSession.getActiveSession()
        cls.owns_session = cls.spark is None
        if cls.owns_session:
            cls.spark = (
                SparkSession.builder.master("local[2]")
                .appName("satellite-quality-tests")
                .config("spark.sql.shuffle.partitions", "2")
                .getOrCreate()
            )

    @classmethod
    def tearDownClass(cls):
        if cls.owns_session:
            cls.spark.stop()

    def sample(self):
        return self.spark.createDataFrame(
            [(1, 45.0), (2, None), (3, -1.0), (4, 91.0)],
            "id long, max_altitude double",
        )

    def flagged(self):
        return apply_quality_rules(self.sample(), [
            ("missing_altitude", "max_altitude IS NULL"),
            ("invalid_altitude", "max_altitude < 0 OR max_altitude > 90"),
        ])

    def test_valid_missing_and_out_of_range_records(self):
        flags = {r.id: r.quality_flag for r in self.flagged().collect()}
        self.assertEqual(flags, {
            1: None, 2: "missing_altitude",
            3: "invalid_altitude", 4: "invalid_altitude",
        })

    def test_first_matching_rule_wins(self):
        df = self.spark.createDataFrame([(-1,)], "id long")
        result = apply_quality_rules(df, [
            ("nonpositive_id", "id <= 0"),
            ("negative_id", "id < 0"),
        ])
        self.assertEqual(result.first().quality_flag, "nonpositive_id")

    def test_split_preserves_rows_and_failure_labels(self):
        valid, quarantine = split_quarantine(self.flagged())
        self.assertEqual({r.id for r in valid.collect()}, {1})
        self.assertNotIn("quality_flag", valid.columns)
        self.assertEqual(
            {r.id: r.quality_flag for r in quarantine.collect()},
            {2: "missing_altitude", 3: "invalid_altitude", 4: "invalid_altitude"},
        )

    def test_rate_above_threshold_raises(self):
        with self.assertRaisesRegex(ValueError, "exceeds threshold"):
            check_quarantine_rate(self.flagged(), 74.0)

    def test_rate_at_threshold_passes(self):
        self.assertEqual(check_quarantine_rate(self.flagged(), 75.0), 75.0)

    def test_empty_input_has_zero_quarantine_rate(self):
        self.assertEqual(
            check_quarantine_rate(self.flagged().limit(0), 5.0), 0.0
        )

    def test_unknown_column_identifies_bad_rule(self):
        with self.assertRaisesRegex(ValueError, "bad_column"):
            apply_quality_rules(self.sample(), [
                ("bad_column", "nonexistent_column IS NULL"),
            ])

    def test_nonboolean_condition_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "not a true/false condition"):
            apply_quality_rules(self.sample(), [("numeric_rule", "id + 1")])

    def test_project_rules_load_for_all_three_sources(self):
        for table in ("observations", "satcat", "transmitters"):
            with self.subTest(table=table):
                rules, threshold = load_rules(table)
                self.assertGreater(len(rules), 0)
                self.assertTrue(all(label and condition for label, condition in rules))
                self.assertEqual(len({label for label, _ in rules}), len(rules))
                self.assertGreaterEqual(threshold, 0.0)
                self.assertLessEqual(threshold, 100.0)

    def test_duplicate_rule_labels_are_rejected(self):
        config = """tables:
  example:
    max_quarantine_pct: 5.0
    rules:
      - label: duplicate
        condition: id IS NULL
      - label: duplicate
        condition: id < 0
"""
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "rules.yml"
            path.write_text(config)
            with self.assertRaisesRegex(ValueError, "duplicate label"):
                load_rules("example", path=path)


if __name__ == "__main__":
    unittest.main()
