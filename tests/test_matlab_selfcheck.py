# -*- coding: utf-8 -*-
"""MATLAB 像素自检负向回归：彩色曲线必须被计数，白底必须为 0。"""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from PIL import Image, ImageDraw


def _matlab_literal(text):
    return "'" + str(text).replace("\\", "/").replace("'", "''") + "'"


class MatlabSelfcheckTests(unittest.TestCase):
    def test_renderer_clamps_horizontal_shift_to_150_pixels(self):
        source = (Path(__file__).resolve().parents[1] / "xrd_matlab_draw.m").read_text(
            encoding="utf-8")
        self.assertIn("max(-150, min(150, shift_used))", source)

    def test_colored_curve_is_counted_and_white_box_is_clean(self):
        matlab_bin = os.environ.get("MATLAB_BIN") or shutil.which("matlab")
        if not matlab_bin:
            self.skipTest("MATLAB_BIN 未设置，PATH 中也没有 matlab")
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as tmp:
            image_path = Path(tmp) / "curve.png"
            image = Image.new("RGB", (120, 120), "white")
            ImageDraw.Draw(image).line((20, 60, 100, 60),
                                       fill=(142, 156, 255), width=6)
            image.save(image_path)
            command = (
                "addpath(%s); "
                "[blue,blue_clean]=xrd_count_dark_pixels(%s,[20 20 100 100]); "
                "[white,white_clean]=xrd_count_dark_pixels(%s,[1 1 10 10]); "
                "fprintf('DARK_BLUE=%%d\\nBLUE_CLEAN=%%d\\nDARK_WHITE=%%d\\nWHITE_CLEAN=%%d\\n',"
                "blue,blue_clean,white,white_clean);"
                % (_matlab_literal(root), _matlab_literal(image_path),
                   _matlab_literal(image_path))
            )
            proc = subprocess.run(
                [matlab_bin, "-wait", "-nosplash", "-nodesktop", "-batch", command],
                capture_output=True, text=True, encoding="utf-8", errors="replace",
                timeout=60)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            blue = int(re.search(r"DARK_BLUE=(\d+)", proc.stdout).group(1))
            white = int(re.search(r"DARK_WHITE=(\d+)", proc.stdout).group(1))
            blue_clean = int(re.search(r"BLUE_CLEAN=(\d+)", proc.stdout).group(1))
            white_clean = int(re.search(r"WHITE_CLEAN=(\d+)", proc.stdout).group(1))
            print("MATLAB 像素负向测试: DARK_BLUE=%d, BLUE_CLEAN=%d, "
                  "DARK_WHITE=%d, WHITE_CLEAN=%d"
                  % (blue, blue_clean, white, white_clean))
            self.assertGreater(blue, 0)
            self.assertEqual(blue_clean, 0)
            self.assertEqual(white, 0)
            self.assertEqual(white_clean, 1)


if __name__ == "__main__":
    unittest.main()
