# -*- coding: utf-8 -*-
"""核心层回归：Bruker RAW 文本、双层几何、卡片与输出保护。"""
import json
import os
import tempfile
import unittest
from unittest.mock import patch

import numpy as np

import xrd_core as core


BRUKER = """;RAW4.00
[RawHeader]
Date=01/01/2000
[VarInfo]
Type=SAMPLEID
Value=synthetic
[Data]
Angle, PSD,
  20.0000,        10,
  20.0205,        20,
  20.0410,        40,
"""


class CoreTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.tmp.name, "raw.txt")
        with open(self.path, "w", encoding="utf-8", newline="\n") as f:
            f.write(BRUKER)

    def tearDown(self):
        self.tmp.cleanup()

    def test_bruker_header_and_comma_rows(self):
        x, y = core.load_xy(self.path)
        np.testing.assert_allclose(x, [20.0, 20.0205, 20.0410])
        np.testing.assert_allclose(y, [10, 20, 40])

    def test_sample_geometry(self):
        rows, ylim = core.build_sample(np.array([10., 20., 30.]),
                                       np.array([0., 50., 100.]), (10., 30.))
        self.assertEqual(ylim, (0.0, 140.0))
        np.testing.assert_allclose(rows[:, 1], [28., 78., 128.])

    def test_card_sticks_are_closed_triples(self):
        cards = [{"peaks": [[15., 100., "111"], [25., 40., "200"]]}]
        rows = core.build_cards(cards, (10., 30.), base=-2.)
        self.assertEqual([r[0] for r in rows], [15., 15., 15., 25., 25., 25.])
        np.testing.assert_allclose([r[1] for r in rows],
                                   [-2., 100., -2., -2., 40., -2.])

    def test_spec_without_cards_has_no_phase_labels(self):
        spec = core.make_spec(self.path, xlim=(19.9, 20.2), stem="sample")
        self.assertEqual(spec["cards"], [])
        self.assertTrue(all(label["text"].endswith("°") for label in spec["peak_labels"]))
        self.assertEqual(spec["style"]["page_in"], [8.43, 7.40])
        json.dumps(spec, ensure_ascii=False)

    def test_peak_labels_skip_direct_beam_and_name_no_phase(self):
        rows = [[5., 28.], [6., 100.], [7., 28.], [20., 28.], [25., 80.], [30., 28.]]
        labels = core.peak_label_specs(rows, [], n=3)
        self.assertEqual([item["text"] for item in labels], ["25.00°"])
        self.assertEqual(labels[0]["color"], core.SAMPLE_COLOR)

    def test_peak_label_matches_synthetic_card(self):
        rows = [[20., 28.], [25., 80.], [30., 28.]]
        cards = [{"formula": "X", "peaks": [[25., 100., "111"]]}]
        labels = core.peak_label_specs(rows, cards, n=1)
        self.assertEqual(labels[0]["text"], "X (111)")

    def test_candidate_pool_extends_beyond_requested_labels(self):
        rows = [[11., 28.], [12., 60.], [13., 28.], [20., 28.],
                [25., 90.], [30., 28.], [35., 40.], [40., 28.]]
        candidates = core.peak_label_candidates(rows, [], limit=4)
        self.assertGreaterEqual(len(candidates), 3)
        self.assertEqual(core.peak_label_specs(rows, [], n=1), candidates[:1])

    def test_close_peaks_merge_into_one_cluster(self):
        rows = [[20., 28.], [35., 28.], [36.40, 80.], [36.41, 60.],
                [36.47, 79.], [36.48, 60.], [37., 28.], [40., 28.]]
        clusters = core.find_peak_clusters(rows)
        self.assertEqual(len(clusters), 1)
        self.assertLessEqual(clusters[0]["cluster"][0], 36.40)
        self.assertGreaterEqual(clusters[0]["cluster"][1], 36.47)

    def test_low_prominence_noise_peak_is_not_a_candidate(self):
        rows = [[20., 28.], [24., 28.], [25., 128.], [26., 28.],
                [35., 28.], [36., 31.], [37., 28.], [40., 28.]]
        clusters = core.find_peak_clusters(rows)
        self.assertEqual(len(clusters), 1)
        self.assertEqual(clusters[0]["x"], 25.0)

    def test_candidate_pool_deduplicates_card_lines(self):
        rows = [[20., 28.], [24.9, 70.], [25., 29.], [25.1, 60.],
                [26., 28.], [30., 50.], [31., 28.]]
        cards = [{"formula": "X", "peaks": [[25., 100., "111"],
                                              [30., 80., "200"]]}]
        candidates = core.peak_label_candidates(rows, cards, limit=3)
        self.assertEqual([item["text"] for item in candidates],
                         ["X (111)", "X (200)"])

    def test_card_database_path_priority(self):
        local = os.path.join(self.tmp.name, "cards.json")
        with open(local, "w", encoding="utf-8") as f:
            json.dump({"Synthetic": {"formula": "X", "peaks": []}}, f)
        with patch.dict(os.environ, {"XRD_CARDS_JSON": local}):
            self.assertEqual(core.cards_json_path(), local)
            self.assertEqual(core.load_card("Synthetic")["formula"], "X")
            self.assertEqual(core.cards_json_path(core.CARDS_JSON), core.CARDS_JSON)

    def test_output_guard(self):
        target = os.path.join(self.tmp.name, "sample.tif")
        with open(target, "w", encoding="utf-8") as f:
            f.write("keep")
        with self.assertRaises(FileExistsError):
            core.ensure_output_allowed([target])
        core.ensure_output_allowed([target], force=True)
        with open(target, encoding="utf-8") as f:
            self.assertEqual(f.read(), "keep")


if __name__ == "__main__":
    unittest.main()
