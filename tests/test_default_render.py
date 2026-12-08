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


def measure_legend(path):
    """从 300 dpi TIF 的右上区域量图例黑字与右边框/上边框的距离。"""
    rgb = np.array(Image.open(path).convert("RGB"))
    gray = np.array(Image.open(path).convert("L"))
    dark = gray < 100
    columns = np.where(dark.sum(0) > 0.6 * dark.shape[0])[0]
    rows = np.where(dark.sum(1) > 0.6 * dark.shape[1])[0]
    column_groups = np.split(columns, np.where(np.diff(columns) > 1)[0] + 1)
    row_groups = np.split(rows, np.where(np.diff(rows) > 1)[0] + 1)
    right = column_groups[-1][-1]
    top = row_groups[0][0]
    roi = dark[top + 5:top + 350, right - 800:right - 5]
    ys, xs = np.where(roi)
    if not len(xs):
        raise AssertionError("右上区域未找到图例文字")
    text_right = right - 800 + xs.max()
    text_top = top + 5 + ys.min()
    right_gap = right - 5 - text_right
    top_gap = text_top - (top + 5)
    overflow = int(np.any(rgb[top + 5:top + 350, right + 3:] != 255))
    return right_gap, top_gap, overflow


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
                dark = np.array(image.convert("L")) < 100
            columns = np.where(dark.sum(0) > 0.7 * dark.shape[0])[0]
            rows = np.where(dark.sum(1) > 0.7 * dark.shape[1])[0]
            column_groups = np.split(columns, np.where(np.diff(columns) > 1)[0] + 1)
            row_groups = np.split(rows, np.where(np.diff(rows) > 1)[0] + 1)
            left, right = column_groups[0][0], column_groups[-1][-1]
            top, bottom = row_groups[0][0], row_groups[-1][-1]
            major = np.arange(10, 71, 10)
            minor = np.arange(15, 66, 5)
            tick_x = np.round(left + (major - 5) / 65 * (right - left)).astype(int)
            minor_x = np.round(left + (minor - 5) / 65 * (right - left)).astype(int)
            interior_x = tick_x[(tick_x > left + 10) & (tick_x < right - 10)]
            top_stroke = dark[top + 6:top + 20, :].sum(0) >= 10
            top_ticks = sum(int(top_stroke[x - 3:x + 4].sum()) for x in interior_x)

            def tick_length(x):
                rows = np.where(dark[bottom + 2:bottom + 35, x])[0]
                return int(rows.max() + 1) if len(rows) else 0

            major_lengths = [tick_length(x) for x in interior_x]
            minor_lengths = [tick_length(x) for x in minor_x]
            interior_minor_x = minor_x[(minor_x > left + 10) & (minor_x < right - 10)]
            above_axis = sum(int(dark[bottom - 25:bottom - 5, x - 3:x + 4].sum())
                             for x in np.r_[interior_x, interior_minor_x])
            self.assertEqual(top_ticks, 0)
            self.assertEqual(above_axis, 0)
            self.assertTrue(all(length > 0 for length in major_lengths), major_lengths)
            self.assertTrue(all(length > 0 for length in minor_lengths), minor_lengths)
            major_median = float(np.median(major_lengths))
            minor_median = float(np.median(minor_lengths))
            self.assertTrue(28 <= major_median <= 34, major_lengths)
            self.assertTrue(10 <= minor_median <= 16, minor_lengths)
            self.assertTrue(1.7 <= major_median / minor_median <= 2.5)
            self.assertTrue(np.allclose(np.diff(minor_x), (right - left) / 65 * 5, atol=2))
            box_proc = subprocess.run(
                [matlab_bin, "-wait", "-nosplash", "-nodesktop", "-batch",
                 "h=openfig('%s','invisible'); s=findall(h,'Type','line','Tag','sample'); "
                 "ax=s.Parent; ax.XLim=[20 40]; drawnow; "
                 "fprintf('BOX=%%s\\nXTICK=%%s\\n',ax.Box,mat2str(ax.XTick)); close(h);"
                 % str(out / "dense.fig").replace("\\", "/")],
                capture_output=True, text=True, encoding="utf-8", errors="replace",
                timeout=60)
            self.assertEqual(box_proc.returncode, 0, box_proc.stdout + box_proc.stderr)
            self.assertIn("BOX=off", box_proc.stdout)
            self.assertIn("XTICK=[20 30 40]", box_proc.stdout)
            print("默认密集峰回归: 成功 %s, 跳过 %s, 顶部刻度=%d, 主/次刻度=%d/%d px, Box=off"
                  % (match.groups() + (top_ticks, major_median, minor_median)))

    def test_legend_is_anchored_to_axes_with_maximum_card_labels(self):
        matlab_bin = os.environ.get("MATLAB_BIN") or shutil.which("matlab")
        if not matlab_bin:
            self.skipTest("MATLAB_BIN 未设置，PATH 中也没有 matlab")
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            out = Path(tmp) / "out"
            proc = subprocess.run(
                [sys.executable, str(root / "xrd_plot.py"),
                 str(root / "examples" / "demo.txt"), "--backend", "matlab",
                 "--cards", "Demo", "--smooth", "15", "--legend-cards",
                 "--outdir", str(out), "--matlab-bin", matlab_bin],
                cwd=root, capture_output=True, text=True, encoding="utf-8",
                errors="replace", timeout=120)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            right_gap, top_gap, overflow = measure_legend(out / "demo.tif")
            self.assertTrue(70 <= right_gap <= 110, right_gap)
            self.assertTrue(140 <= top_gap <= 180, top_gap)
            self.assertEqual(overflow, 0)
            print("图例像素回归: 右距=%d px, 上距=%d px, 越框=%d"
                  % (right_gap, top_gap, overflow))

    def test_demo_card_sticks_have_no_internal_black_gaps(self):
        matlab_bin = os.environ.get("MATLAB_BIN") or shutil.which("matlab")
        if not matlab_bin:
            self.skipTest("MATLAB_BIN 未设置，PATH 中也没有 matlab")
        root = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
            out = Path(tmp) / "out"
            proc = subprocess.run(
                [sys.executable, str(root / "xrd_plot.py"),
                 str(root / "examples" / "demo.txt"), "--backend", "matlab",
                 "--cards", "Demo", "--outdir", str(out),
                 "--matlab-bin", matlab_bin],
                cwd=root, capture_output=True, text=True, encoding="utf-8",
                errors="replace", timeout=120)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            with Image.open(out / "demo.tif") as image:
                pixels = np.array(image.convert("RGB"))
            dark = np.array(Image.open(out / "demo.tif").convert("L")) < 100
            rows = np.where(dark.sum(1) > 0.7 * dark.shape[1])[0]
            row_groups = np.split(rows, np.where(np.diff(rows) > 1)[0] + 1)
            bottom = row_groups[-1][-1]
            stick = np.all(pixels == (253, 193, 193), axis=2)
            baseline = stick[bottom - 8:bottom - 1, :].any(0)
            columns = np.where(baseline)[0]
            groups = np.split(columns, np.where(np.diff(columns) > 1)[0] + 1)
            self.assertEqual(len(groups), 4, [len(group) for group in groups])
            self.assertTrue(all(len(group) >= 8 for group in groups))
            print("卡片棒连续性回归: 4 根粉棒，贴边框窄带无内部黑缝")


if __name__ == "__main__":
    unittest.main()
