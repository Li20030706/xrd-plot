# -*- coding: utf-8 -*-
"""核心层回归：Bruker RAW 文本、双层几何、卡片与输出保护。"""
import json
import os
import tempfile
import unittest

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
        self.assertEqual(spec["peak_labels"], [])
        self.assertEqual(spec["style"]["page_in"], [8.43, 7.40])
        json.dumps(spec, ensure_ascii=False)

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
