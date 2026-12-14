import csv
import hashlib
import json
import tempfile
import unittest
from datetime import date, timedelta
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.exceptions import NotFittedError
from sklearn.impute import SimpleImputer
from sklearn.preprocessing import StandardScaler
from sklearn.utils.validation import check_is_fitted

from Backend.ml.evaluation import evaluate_regression
from Backend.ml.dataset_validation import inspect_dataset, render_markdown
from Backend.ml.features import (
    BASELINE_FEATURE_COLUMNS,
    MODEL_FEATURE_COLUMNS,
    build_feature_frame,
)
from Backend.ml.models import (
    HistoricalClimatologyRegressor,
    build_estimators,
    build_preprocessor,
)
from Backend.ml.runner import fit_predict_candidates, run_experiment
from Backend.ml.splits import (
    make_chronological_holdout,
    make_spatial_block_holdout,
    make_spatial_holdout,
    spatial_block_ids,
    validate_unique_observations,
)


class SplitUtilityTests(unittest.TestCase):
    def setUp(self):
        self.frame = pd.DataFrame(
            [
                (point, f"2026-01-{day:02d}", float(point), float(point + 10))
                for point in range(1, 6)
                for day in range(1, 6)
            ],
            columns=("point_id", "observation_date", "latitude", "longitude"),
        )

    def test_spatial_holdout_keeps_each_location_on_one_side(self):
        split = make_spatial_holdout(self.frame, test_size=0.4, random_state=5)
        train = self.frame.iloc[list(split.train_indices)]
        test = self.frame.iloc[list(split.test_indices)]
        self.assertTrue(
            set(zip(train.latitude, train.longitude)).isdisjoint(
                set(zip(test.latitude, test.longitude))
            )
        )
        self.assertEqual(len(train) + len(test), len(self.frame))

    def test_spatial_block_holdout_is_deterministic_and_keeps_blocks_disjoint(self):
        rows = []
        for point in range(16):
            latitude = -8.0 + (point % 4) * 0.025
            longitude = 112.6 + (point // 4) * 0.025
            for day in range(1, 4):
                rows.append(
                    (
                        point,
                        f"2026-01-{day:02d}",
                        latitude,
                        longitude,
                    )
                )
        observations = pd.DataFrame(
            rows,
            columns=("point_id", "observation_date", "latitude", "longitude"),
        )
        first = make_spatial_block_holdout(
            observations,
            test_size=0.25,
            random_state=17,
            block_size_degrees=0.02,
        )
        second = make_spatial_block_holdout(
            observations,
            test_size=0.25,
            random_state=17,
            block_size_degrees=0.02,
        )
        self.assertEqual(first, second)
        blocks = spatial_block_ids(observations, block_size_degrees=0.02)
        train_blocks = {blocks[index] for index in first.train_indices}
        test_blocks = {blocks[index] for index in first.test_indices}
        self.assertTrue(train_blocks.isdisjoint(test_blocks))
        self.assertEqual(
            set(first.train_indices) | set(first.test_indices),
            set(range(len(observations))),
        )

    def test_chronological_holdout_keeps_each_date_on_one_side(self):
        split = make_chronological_holdout(self.frame, test_size=0.4)
        train = self.frame.iloc[list(split.train_indices)]
        test = self.frame.iloc[list(split.test_indices)]
        self.assertLess(train.observation_date.max(), test.observation_date.min())
        self.assertTrue(set(train.observation_date).isdisjoint(test.observation_date))

    def test_splits_reject_duplicate_point_date_observations(self):
        duplicate = pd.concat([self.frame, self.frame.iloc[[0]]], ignore_index=True)
        with self.assertRaisesRegex(ValueError, "Duplicate observation keys"):
            validate_unique_observations(duplicate)
        with self.assertRaisesRegex(ValueError, "Duplicate observation keys"):
            make_spatial_holdout(duplicate)
        with self.assertRaisesRegex(ValueError, "Duplicate observation keys"):
            make_chronological_holdout(duplicate)

    def test_duplicate_keys_normalize_iso_date_formats(self):
        duplicate = pd.DataFrame(
            [
                (1, "2026-01-01", -8.0, 112.6),
                (1, "2026-01-01T12:00:00Z", -8.0, 112.6),
            ],
            columns=("point_id", "observation_date", "latitude", "longitude"),
        )
        with self.assertRaisesRegex(ValueError, "Duplicate observation keys"):
            validate_unique_observations(duplicate)


class FeatureAndPreprocessingTests(unittest.TestCase):
    def test_calendar_features_are_derived_from_date(self):
        source = pd.DataFrame(
            {
                "observation_date": ["2024-01-01", "2024-07-02"],
                "latitude": [-8.0, -8.1],
                "longitude": [112.6, 112.7],
            }
        )
        features = build_feature_frame(source)
        self.assertEqual(tuple(c for c in features if c in MODEL_FEATURE_COLUMNS), MODEL_FEATURE_COLUMNS)
        self.assertEqual(tuple(c for c in BASELINE_FEATURE_COLUMNS if c in features), BASELINE_FEATURE_COLUMNS)
        self.assertAlmostEqual(features.loc[0, "day_of_year_sin"], 0.0)
        self.assertAlmostEqual(features.loc[0, "day_of_year_cos"], 1.0)

    def test_imputer_and_scaler_fit_training_rows_only(self):
        training = pd.DataFrame({"first": [0.0, 2.0], "second": [10.0, 14.0]})
        held_out = pd.DataFrame({"first": [1000.0], "second": [2000.0]})
        preprocessor = build_preprocessor(scale=True)
        preprocessor.fit(training)

        imputer = preprocessor.named_steps["imputer"]
        scaler = preprocessor.named_steps["scaler"]
        self.assertIsInstance(imputer, SimpleImputer)
        self.assertIsInstance(scaler, StandardScaler)
        np.testing.assert_allclose(imputer.statistics_, [1.0, 12.0])
        np.testing.assert_allclose(scaler.mean_, [1.0, 12.0])
        self.assertEqual(preprocessor.transform(held_out).shape, (1, 2))

    def test_estimator_factory_returns_unfitted_candidates(self):
        candidates = build_estimators(random_state=7)
        self.assertEqual(
            set(candidates),
            {"historical_climatology", "linear_regression", "random_forest"},
        )
        for estimator in candidates.values():
            with self.assertRaises(NotFittedError):
                check_is_fitted(estimator)


class BaselineAndEvaluationTests(unittest.TestCase):
    def test_baseline_uses_training_targets_and_falls_back_for_unseen_location(self):
        training_features = pd.DataFrame(
            {
                "latitude": [-8.0, -8.0, -8.1],
                "longitude": [112.6, 112.6, 112.7],
                "month": [1.0, 1.0, 1.0],
            }
        )
        training_target = np.array([10.0, 20.0, 30.0])
        baseline = HistoricalClimatologyRegressor().fit(
            training_features, training_target
        )
        held_out = pd.DataFrame(
            {
                "latitude": [-8.0, -8.2],
                "longitude": [112.6, 112.8],
                "month": [1.0, 1.0],
            }
        )
        prediction_before, levels = baseline.predict_with_fallback(held_out)
        prediction_after, _ = baseline.predict_with_fallback(held_out)
        np.testing.assert_allclose(prediction_before, [15.0, 20.0])
        np.testing.assert_array_equal(prediction_before, prediction_after)
        self.assertEqual(levels, ("location_month", "month"))

    def test_metrics_include_signed_prediction_bias(self):
        positive = evaluate_regression([1.0, 3.0], [3.0, 5.0])
        negative = evaluate_regression([3.0, 5.0], [1.0, 3.0])
        self.assertEqual(positive["mae"], 2.0)
        self.assertEqual(positive["rmse"], 2.0)
        self.assertEqual(positive["prediction_bias"], 2.0)
        self.assertEqual(negative["prediction_bias"], -2.0)

    def test_metrics_reject_non_finite_or_mismatched_values(self):
        with self.assertRaisesRegex(ValueError, "equal-length vectors"):
            evaluate_regression([1.0], [1.0, 2.0])
        with self.assertRaisesRegex(ValueError, "finite"):
            evaluate_regression([1.0, np.nan], [1.0, 2.0])

    def test_dataset_report_preserves_and_lists_suspicious_rows(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "candidate.csv"
            with path.open("w", encoding="utf-8", newline="") as stream:
                writer = csv.DictWriter(
                    stream,
                    fieldnames=[
                        "point_id",
                        "observation_date",
                        "latitude",
                        "longitude",
                        "lst_celsius",
                    ],
                )
                writer.writeheader()
                writer.writerow(
                    {
                        "point_id": "site-a",
                        "observation_date": "2026-01-01",
                        "latitude": "-8.0",
                        "longitude": "112.6",
                        "lst_celsius": "5.0",
                    }
                )
                writer.writerow(
                    {
                        "point_id": "site-b",
                        "observation_date": "2026-01-01",
                        "latitude": "-8.1",
                        "longitude": "112.7",
                        "lst_celsius": "30.0",
                    }
                )

            original_hash = hashlib.sha256(path.read_bytes()).hexdigest()
            report = inspect_dataset(path)
            markdown = render_markdown(report)

            self.assertEqual(report.row_count, 2)
            self.assertEqual(report.sha256, original_hash)
            self.assertEqual(len(report.suspicious_observations), 1)
            self.assertEqual(report.suspicious_observations[0].point_id, "site-a")
            self.assertIn("no records were changed or filtered", markdown)
            self.assertIn("Target unit:** UNKNOWN", markdown)

    def test_dataset_report_normalizes_dates_and_counts_invalid_keys_and_coordinates(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "malformed.csv"
            rows = [
                ("site-a", "2026-01-01", "-8.0", "112.6", "5.0"),
                ("site-a", "2026-01-01T10:00:00Z", "-8.0", "112.6", "30.0"),
                ("", "", "", "nan", "31.0"),
                ("site-d", "not-a-date", "91", "112.8", "32.0"),
                ("site-e", "2026-01-02", "invalid", "112.9", "33.0"),
            ]
            with path.open("w", encoding="utf-8", newline="") as stream:
                writer = csv.writer(stream)
                writer.writerow(
                    (
                        "point_id",
                        "observation_date",
                        "latitude",
                        "longitude",
                        "lst_celsius",
                    )
                )
                writer.writerows(rows)

            report = inspect_dataset(path)
            markdown = render_markdown(report)

            self.assertEqual(report.row_count, 5)
            self.assertEqual(report.duplicate_key_count, 1)
            self.assertEqual(report.duplicate_examples, (("site-a", "2026-01-01"),))
            self.assertEqual(report.missing_point_id_count, 1)
            self.assertEqual(report.missing_observation_date_count, 1)
            self.assertEqual(report.invalid_date_count, 1)
            self.assertEqual(
                report.invalid_date_examples,
                ((5, "site-d", "not-a-date"),),
            )
            self.assertEqual(report.missing_coordinate_count, 1)
            self.assertEqual(report.invalid_coordinate_count, 3)
            self.assertEqual(report.distinct_locations, 1)
            self.assertIn("Invalid observation dates: 1", markdown)
            self.assertIn("not-a-date", markdown)
            self.assertIn("Rows with invalid/non-finite/out-of-range coordinates: 3", markdown)
            self.assertIn("no records were changed or filtered", markdown)


class ExperimentRunnerTests(unittest.TestCase):
    def setUp(self):
        start = date(2026, 1, 1)
        rows = []
        for location in range(8):
            for day in range(6):
                rows.append(
                    {
                        "point_id": f"site-{location}",
                        "observation_date": (start + timedelta(days=day)).isoformat(),
                        "latitude": -8.0 + location * 0.025,
                        "longitude": 112.6,
                        "lst_celsius": 25.0 + location * 0.2 + day * 0.1,
                    }
                )
        self.observations = pd.DataFrame(rows)

    def test_candidates_use_identical_rows_and_ignore_held_out_targets(self):
        features = build_feature_frame(self.observations)
        target = self.observations["lst_celsius"].to_numpy()
        split = make_chronological_holdout(self.observations, test_size=0.34)
        changed_target = target.copy()
        changed_target[list(split.test_indices)] += 5000.0

        first_predictions, first_fallbacks = fit_predict_candidates(
            features, target, split, random_state=3
        )
        changed_predictions, changed_fallbacks = fit_predict_candidates(
            features, changed_target, split, random_state=3
        )

        self.assertEqual(
            set(first_predictions),
            {"historical_climatology", "linear_regression", "random_forest"},
        )
        for name in first_predictions:
            self.assertEqual(len(first_predictions[name]), len(split.test_indices))
            np.testing.assert_allclose(
                first_predictions[name],
                changed_predictions[name],
                rtol=0.0,
                atol=1e-12,
            )
        self.assertEqual(first_fallbacks, changed_fallbacks)

    def test_runner_writes_exploratory_metrics_and_shared_predictions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            dataset_path = root / "candidate.csv"
            output_path = root / "run"
            self.observations.to_csv(dataset_path, index=False)
            result = run_experiment(
                dataset_path,
                split_strategy="chronological",
                output_directory=output_path,
                test_size=0.34,
                random_state=3,
            )

            self.assertEqual(result.output_directory, output_path.resolve())
            self.assertEqual(
                {path.name for path in output_path.iterdir()},
                {"predictions.csv", "metrics.json", "metadata.json"},
            )
            predictions = pd.read_csv(output_path / "predictions.csv")
            metrics = json.loads((output_path / "metrics.json").read_text())
            metadata = json.loads((output_path / "metadata.json").read_text())
            self.assertEqual(len(predictions), result.test_rows)
            self.assertEqual(len(predictions), metrics["test_rows"])
            self.assertEqual(
                predictions["row_index"].tolist(),
                metadata["evaluation"]["test_row_indices"],
            )
            self.assertEqual(
                len(metadata["evaluation"]["train_row_indices"]),
                result.train_rows,
            )
            self.assertEqual(
                set(metrics["models"]),
                {"historical_climatology", "linear_regression", "random_forest"},
            )
            self.assertTrue(predictions["target_unit"].eq("UNKNOWN").all())
            self.assertTrue(
                predictions["source_provenance"].eq("UNKNOWN").all()
            )
            self.assertTrue(
                predictions["result_status"]
                .eq("EXPLORATORY_NUMERIC_LABEL_ONLY")
                .all()
            )
            self.assertEqual(metrics["target_unit"], "UNKNOWN")
            self.assertEqual(metadata["dataset"]["target_unit"], "UNKNOWN")
            self.assertEqual(metadata["dataset"]["source_provenance"], "UNKNOWN")
            self.assertTrue(metadata["evaluation"]["shared_split_for_all_candidates"])
            self.assertFalse(metadata["physical_calibration_performed"])
            self.assertFalse(metadata["model_artifacts_saved"])

    def test_runner_refuses_to_overwrite_an_existing_output_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            dataset_path = root / "candidate.csv"
            output_path = root / "existing"
            output_path.mkdir()
            (output_path / "marker.txt").write_text("keep", encoding="utf-8")
            self.observations.to_csv(dataset_path, index=False)
            with self.assertRaises(FileExistsError):
                run_experiment(
                    dataset_path,
                    split_strategy="chronological",
                    output_directory=output_path,
                    test_size=0.34,
                )
            self.assertEqual(
                (output_path / "marker.txt").read_text(encoding="utf-8"),
                "keep",
            )


if __name__ == "__main__":
    unittest.main()
