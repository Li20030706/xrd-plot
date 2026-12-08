# -*- coding: utf-8 -*-
"""MATLAB 入口回归：不依赖 MATLAB 安装也能检查复跑脚本与安全命名。"""
import os
import tempfile
import unittest

from PIL import Image, ImageDraw

import matlab_backend as backend
import xrd_core as core


class MatlabBackendTests(unittest.TestCase):
    def test_runner_name_is_valid_for_measured_stem(self):
        self.assertEqual(core.runner_name({"stem": "20261023-1"}),
                         "xrd_run_20261023_1")

    def test_runner_embeds_spec_and_defaults_to_no_overwrite(self):
        spec = {"stem": "sample", "sample_x": [1, 2], "cards": []}
        source = backend.runner_source(spec, "figures", force=False)
        self.assertIn("if nargin < 1\n    force = false;", source)
        self.assertIn("jsondecode('", source)
        self.assertIn('"sample_x":[1,2]', source)
        self.assertIn("xrd_matlab_draw(spec, force)", source)

    def test_runner_escapes_single_quotes(self):
        source = backend.runner_source({"stem": "a'b"}, "figures")
        self.assertIn("a''b", source)

    def _spec(self, with_card=True):
        return {
            "xlim": [10.0, 50.0], "card_y": 1000.0,
            "cards": ([{"formula": "X", "peaks": [[20.0, 100.0, "111"],
                                                    [40.0, 50.0, "200"]]}]
                      if with_card else []),
            "style": {"page_in": [core.PAGE_W, core.PAGE_H],
                      "layer_pct": list(core.LAYER),
                      "card_colors": [core.CARD_COLORS[0]] if with_card else []},
        }

    def _draw_stick(self, draw, spec, two_theta, rel, color):
        width = round(core.PAGE_W * core.DPI)
        height = round(core.PAGE_H * core.DPI)
        left_pct, top_pct, layer_w_pct, layer_h_pct = spec["style"]["layer_pct"]
        left = round(left_pct / 100.0 * width)
        top = round(top_pct / 100.0 * height)
        layer_w = round(layer_w_pct / 100.0 * width)
        layer_h = round(layer_h_pct / 100.0 * height)
        x0, x1 = spec["xlim"]
        x = round(left + (two_theta - x0) / (x1 - x0) * layer_w)
        bottom = top + layer_h
        stick_h = round(rel / spec["card_y"] * layer_h)
        draw.line((x, bottom - stick_h, x, bottom - 2), fill=color, width=12)

    def test_pixel_check_detects_synthetic_sticks(self):
        spec = self._spec()
        color = (253, 193, 193)
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "synthetic.png")
            image = Image.new("RGB", (2529, 2220), "white")
            draw = ImageDraw.Draw(image)
            for t2, rel, _hkl in spec["cards"][0]["peaks"]:
                self._draw_stick(draw, spec, t2, rel, color)
            image.save(path)
            report = backend.verify_card_pixels(spec, path)
            self.assertEqual(report[0][1], 2)
            self.assertLess(report[0][2], 0.1)
            self.assertAlmostEqual(report[0][3], report[0][4], delta=4)

    def test_pixel_check_rejects_missing_stick(self):
        spec = self._spec()
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "missing.png")
            image = Image.new("RGB", (2529, 2220), "white")
            self._draw_stick(ImageDraw.Draw(image), spec, 20.0, 100.0, (253, 193, 193))
            image.save(path)
            with self.assertRaises(RuntimeError):
                backend.verify_card_pixels(spec, path)

    def test_pixel_check_accepts_clean_uncarded_band(self):
        spec = self._spec(with_card=False)
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "uncarded.png")
            Image.new("RGB", (2529, 2220), "white").save(path)
            self.assertEqual(backend.verify_card_pixels(spec, path), [])


if __name__ == "__main__":
    unittest.main()
