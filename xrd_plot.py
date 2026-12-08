# -*- coding: utf-8 -*-
"""XRD 堆叠图 CLI：共享核心 + Origin COM / MATLAB 双后端。

    python xrd_plot.py data.txt --backend matlab --outdir figures
    python xrd_plot.py data.txt --cards Demo --backend origin

默认后端仍为 origin；默认不挂卡片，避免把演示相误标到真实谱上。
输出同名 .tif 与后端工程；已有文件默认拒绝覆盖，显式 --force 才覆盖。
"""
import argparse
import os
import sys

import xrd_core as core
from xrd_core import (CARD_Y_MAX, CARDS_JSON, DPI, HERE, KEEP_PAGE, LAYER,
                      MARGIN, PAGE_H, PAGE_W, PAD_BOTTOM, PAD_TOP,
                      build_cards, build_sample, find_top_peaks, load_card,
                      load_xy, match_card)

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass


def main(argv=None):
    ap = argparse.ArgumentParser(description="出版级双层 XRD 堆叠图（Origin / MATLAB）")
    ap.add_argument("data")
    ap.add_argument("--backend", choices=("origin", "matlab"), default="origin",
                    help="渲染后端（默认 origin，保持原路线）")
    ap.add_argument("--cards", nargs="*", default=[], metavar="NAME",
                    help="卡片库键名；可显式空写 --cards，默认不挂卡片")
    ap.add_argument("--cards-json", default=None,
                    help="本地卡片库路径；也可设置 XRD_CARDS_JSON")
    ap.add_argument("--x", nargs=2, type=float, default=None,
                    help="X 范围；不给就用数据实测范围")
    ap.add_argument("--name", default=None)
    ap.add_argument("--outdir", default=HERE, help="输出目录（默认脚本目录）")
    ap.add_argument("--smooth", type=int, default=0)
    ap.add_argument("--card-y", type=float, default=CARD_Y_MAX)
    ap.add_argument("--legend-cards", action="store_true")
    ap.add_argument("--no-labels", action="store_true", help="不画卡片说明和晶面标注")
    ap.add_argument("--peaks", type=int, default=3, help="标几个最强峰的晶面（默认 3）")
    ap.add_argument("--force", action="store_true", help="允许覆盖已有输出")
    ap.add_argument("--matlab-bin", default=os.environ.get("MATLAB_BIN", "matlab"),
                    help="MATLAB 可执行文件（服务器可设置 MATLAB_BIN）")
    a = ap.parse_args(argv)
    if a.card_y <= 0:
        ap.error("--card-y 必须大于 0")
    if a.peaks < 0:
        ap.error("--peaks 不能为负数")

    src = os.path.abspath(a.data)
    outdir = os.path.abspath(a.outdir)
    x, _y = load_xy(src)
    xlim = a.x or (round(float(x.min()), 1), round(float(x.max()), 1))
    print("后端:", a.backend)
    print("X 范围: %.1f - %.1f（%s）" % (xlim[0], xlim[1],
                                      "实测范围" if a.x is None else "用户指定"))
    if a.smooth >= 5:
        print("平滑: SG 窗口 %d 点" % (a.smooth | 1))
    print("卡片库:", core.cards_json_path(a.cards_json))
    cards = [load_card(c, a.cards_json) for c in a.cards]
    for c in cards:
        if c.get("source") != "jade":
            print("!! 卡片 %s (%s) 未核对 JADE 导出" % (c["formula"], c["card"]))
    if not cards:
        print("卡片: 无（真实谱不写 Phase 说明；演示链路请显式 --cards Demo）")

    spec = core.make_spec(src, cards=cards, xlim=xlim, stem=a.name, smooth=a.smooth,
                          card_y=a.card_y, legend_cards=a.legend_cards,
                          no_labels=a.no_labels, peaks=a.peaks)
    print("数据:", src, " 样品行:", len(spec["sample_x"]), " 卡片行:", len(spec["card_rows"]))
    paths = core.output_paths(spec, outdir, a.backend)
    core.ensure_output_allowed(paths, a.force)
    os.makedirs(outdir, exist_ok=True)
    if a.backend == "matlab":
        from matlab_backend import render
        paths = render(spec, outdir, force=a.force, matlab_bin=a.matlab_bin)
    else:
        from origin_backend import render
        paths = render(spec, outdir, force=a.force)
    for path in paths:
        print("输出:", path)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (FileExistsError, ValueError, RuntimeError) as err:
        print("错误:", err)
        raise SystemExit(1)
