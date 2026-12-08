# -*- coding: utf-8 -*-
"""默认 smooth=0 + 空卡片的密集峰回归：必须降级出图而不能失败。"""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

import numpy as np
from PIL import Image


class DefaultRenderTests(unittest.TestCase):
    def test_dense_uncarded_default_path_renders_with_skips(self):
        matlab_bin = os.environ.get("MATLAB_BIN") or shutil.which("matlab")
        if not matlab_bin:
            self.skipTest("MATLAB_BIN 未设置，PATH 中也没有 matlab")
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            tmp_path = Path(tmp)
            data = tmp_path / "dense.txt"
            out = tmp_path / "out"
            x = np.arange(5.0, 70.0, 0.02)
            y = 20.0 + 0.05 * x
            for center, height, width in [(5.1, 900.0, 0.08),
                                          (11.34, 120.0, 0.06),
                                          (11.53, 110.0, 0.06),
                                          (11.92, 100.0, 0.06),
                                          (25.81, 260.0, 0.12)]:
                y = y + height * np.exp(-0.5 * ((x - center) / width) ** 2)
            np.savetxt(data, np.column_stack((x, y)), fmt="%.4f")
            proc = subprocess.run(
                [sys.executable, str(root / "xrd_plot.py"), str(data),
                 "--backend", "matlab", "--cards", "--outdir", str(out),
                 "--matlab-bin", matlab_bin],
                cwd=root, capture_output=True, text=True, encoding="utf-8",
                errors="replace", timeout=120)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            match = re.search(r"标注完成: 成功 (\d+), 跳过 (\d+)", proc.stdout)
            self.assertIsNotNone(match, proc.stdout)
            self.assertGreaterEqual(int(match.group(1)), 1)
            with Image.open(out / "dense.tif") as image:
                self.assertEqual(image.size, (2529, 2220))
                self.assertEqual(image.info["dpi"], (300.0, 300.0))
            print("默认密集峰回归: 成功 %s, 跳过 %s" % match.groups())


if __name__ == "__main__":
    unittest.main()
