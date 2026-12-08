# -*- coding: utf-8 -*-
"""XRD 绘图核心：版式、读谱、样品/卡片几何与标注匹配。

核心层不认识 Origin 或 MATLAB；两个渲染后端接收同一个 PlotSpec。
页面几何来自仓库既有的 Origin 定稿样式。
"""
import json
import os
import re

import numpy as np

from xrd_peaks import load_xy

HERE = os.path.dirname(os.path.abspath(__file__))
KEEP_PAGE = "Book1"
MARGIN = 150
DPI = 300
CARDS_JSON = os.path.join(HERE, "xrd_cards.json")

PAGE_W, PAGE_H = 8.43, 7.40       # 英寸
LAYER = (8.39, 3.49, 86.73, 79.62)  # 左/上/宽/高（%）
CARD_Y_MAX = 1000.0
PAD_BOTTOM = 28.0
PAD_TOP = 12.0
LEGEND_PAD_R = 177
LEGEND_PAD_T = 318
YTITLE_GAP = 98
SAMPLE_COLOR = "142,156,255"
CARD_COLORS = ["253,193,193", "206,242,151", "180,180,180", "255,200,120"]
SAMPLE_W = 1000                    # Origin 单位：1000 = 2.0 pt
STICK_W = 1500                     # Origin 单位：1500 = 3.0 pt
FONT = "Arial"
FONT_SIZE = 22
CARD_FONT_SIZE = 20


def cards_json_path(path=None):
    """卡片库优先级：显式参数 > XRD_CARDS_JSON > 仓库内的 Demo 库。"""
    return os.path.abspath(path or os.environ.get("XRD_CARDS_JSON") or CARDS_JSON)


def load_card_db(path=None, create=False):
    """读本地卡片库；导入时可创建空库，普通读取给出可读错误。"""
    target = cards_json_path(path)
    if not os.path.exists(target):
        if create:
            save_card_db({}, target)
            return {}
        raise FileNotFoundError(
            "卡片库不存在: %s\n请先用 --import 创建，或检查 --cards-json / XRD_CARDS_JSON"
            % target)
    with open(target, encoding="utf-8") as f:
        return json.load(f)


def save_card_db(db, path=None):
    target = cards_json_path(path)
    parent = os.path.dirname(target)
    if parent:
        os.makedirs(parent, exist_ok=True)
    with open(target, "w", encoding="utf-8") as f:
        json.dump(db, f, ensure_ascii=False, indent=2)
        f.write("\n")
    return target


def load_card(name, path=None):
    """从本地卡片库读一张卡；不访问网络，也不生成真实卡片。"""
    db = load_card_db(path)
    if name not in db:
        raise ValueError("卡片库里没有 %s，可选: %s"
                         % (name, ", ".join(k for k in db if not k.startswith("_"))))
    return db[name]


def build_sample(x, y, xlim):
    """归一化到 28–128，保留固定 Y 轴 0–140。"""
    m = (x >= xlim[0]) & (x <= xlim[1])
    xs, ys = x[m], y[m]
    if not len(xs):
        raise ValueError("X 范围内没有数据: %g - %g" % xlim)
    ymin, ymax = float(ys.min()), float(ys.max())
    ynorm = (ys - ymin) / max(ymax - ymin, 1e-9) * 100.0 + PAD_BOTTOM
    return np.column_stack((xs, ynorm)), (0.0, PAD_BOTTOM + 100.0 + PAD_TOP)


def build_cards(cards, xlim, base=-2.0):
    """每根棒写成「基线→顶→回基线」三个点，按 X 排序。

    基线位于卡片 Y 轴下限之外，由图层裁掉；这样各后端都不会把相邻棒子连成斜线。
    """
    rows = []
    for k, card in enumerate(cards):
        for t2, rel, _hkl in card["peaks"]:
            if not (xlim[0] <= t2 <= xlim[1]):
                continue
            for v in (base, float(rel), base):
                row = [float(t2)] + [float("nan")] * len(cards)
                row[1 + k] = v
                rows.append(row)
    rows.sort(key=lambda r: r[0])
    return rows


def find_top_peaks(rows, n=3, min_prom=0.08):
    """从画图用的 (x, y) 里找最强的 n 个峰。"""
    from scipy.signal import find_peaks
    arr = np.asarray(rows, dtype=float)
    xs, ys = arr[:, 0], arr[:, 1]
    rng = float(ys.max() - ys.min()) or 1.0
    idx, _props = find_peaks(ys, prominence=min_prom * rng)
    order = np.argsort(ys[idx])[::-1][:n]
    return [(float(xs[idx[i]]), float(ys[idx[i]])) for i in order]


def match_card(two_theta, cards, tol=0.6):
    """给一个样品峰位找最近卡片线，返回 (物相文字, hkl, 卡片序号)。"""
    best = None
    for k, card in enumerate(cards):
        for t2, _rel, hkl in card["peaks"]:
            d = abs(t2 - two_theta)
            if d <= tol and (best is None or d < best[0]):
                best = (d, k, hkl)
    if best is None:
        return None
    _d, k, hkl = best
    return cards[k].get("label", cards[k]["formula"]), hkl, k


def peak_label_specs(rows, cards, n=3, tol=0.6):
    """计算峰标注：有卡时标 hkl；无卡时只标数值峰位。

    5–11° 的尖峰按直束/样品架伪峰处理，跳过且不赋予物相名称。
    """
    specs = []
    if n <= 0:
        return specs
    for x, y in find_top_peaks(rows, max(n + 3, 64)):
        if x < 11.0:
            continue
        match = match_card(x, cards, tol)
        if match is not None:
            label, hkl, k = match
            text, color = "%s (%s)" % (label, hkl), CARD_COLORS[k]
        elif not cards:
            text, color, k = "%.2f°" % x, SAMPLE_COLOR, -1
        else:
            continue
        specs.append({"x": x, "y": y, "text": text, "card": k, "color": color})
        if len(specs) >= n:
            break
    return specs


def card_label_top(rows, xlim):
    """右侧曲线最低点上移 1 个单位，作为 Phase 说明的顶边。"""
    tail = [r[1] for r in rows if r[0] >= xlim[0] + 0.72 * (xlim[1] - xlim[0])]
    return min(tail) - 1.0 if tail else PAD_BOTTOM - 1.0


def rgb(spec):
    """把 'r,g,b' 转成 0–1 的 RGB 三元组。"""
    r, g, b = [int(v) for v in spec.split(",")[:3]]
    return [r / 255.0, g / 255.0, b / 255.0]


def make_spec(data, cards=None, xlim=None, stem=None, smooth=0, card_y=CARD_Y_MAX,
              legend_cards=False, no_labels=False, peaks=3):
    """构造与后端无关的 PlotSpec；所有数组都转成可 JSON 序列化形式。"""
    x, y = load_xy(data)
    if smooth and smooth >= 5:
        from scipy.signal import savgol_filter
        if smooth >= len(y):
            raise ValueError("平滑窗口不能超过数据点数")
        y = savgol_filter(y, smooth | 1, 3)
    if xlim is None:
        xlim = (round(float(x.min()), 1), round(float(x.max()), 1))
    xlim = (float(xlim[0]), float(xlim[1]))
    cards = cards or []
    if len(cards) > len(CARD_COLORS):
        raise ValueError("最多支持 %d 张卡片" % len(CARD_COLORS))
    s_rows, ylim = build_sample(x, y, xlim)
    c_rows = build_cards(cards, xlim, base=-0.02 * card_y)
    stem = stem or os.path.splitext(os.path.basename(data))[0]
    labels = []
    if not no_labels:
        labels = peak_label_specs(s_rows, cards, n=peaks)
    return {
        "format": 1,
        "stem": stem,
        "xlim": list(xlim),
        "ylim": list(ylim),
        "card_y": float(card_y),
        "sample_x": s_rows[:, 0].tolist(),
        "sample_y": s_rows[:, 1].tolist(),
        "card_rows": c_rows,
        "cards": [{"formula": c["formula"], "card": c.get("card", ""),
                   "label": c.get("label", c["formula"]), "peaks": c["peaks"]}
                  for c in cards],
        "card_label_y": card_label_top(s_rows, xlim),
        "peak_labels": labels,
        "legend_cards": bool(legend_cards),
        "no_labels": bool(no_labels),
        "style": {
            "page_in": [PAGE_W, PAGE_H], "layer_pct": list(LAYER),
            "margin": MARGIN, "pad_bottom": PAD_BOTTOM, "pad_top": PAD_TOP,
            "dpi": DPI, "sample_color": SAMPLE_COLOR,
            "card_colors": CARD_COLORS[:len(cards)], "sample_w": SAMPLE_W,
            "stick_w": STICK_W, "font": FONT, "font_size": FONT_SIZE,
            "card_font_size": CARD_FONT_SIZE, "legend_pad_r": LEGEND_PAD_R,
            "legend_pad_t": LEGEND_PAD_T, "ytitle_gap": YTITLE_GAP,
        },
    }


def runner_name(spec):
    """MATLAB 函数名不能以数字开头；输出文件与可复跑脚本共用该名字。"""
    safe = re.sub(r"[^A-Za-z0-9_]", "_", spec["stem"])
    return "xrd_run_" + safe


def output_paths(spec, outdir, backend):
    """返回后端会写入的文件；调用方在渲染前统一检查覆盖许可。"""
    stem = spec["stem"]
    if backend == "matlab":
        return [os.path.join(outdir, stem + ".tif"),
                os.path.join(outdir, stem + ".fig"),
                os.path.join(outdir, runner_name(spec) + ".m")]
    if backend == "origin":
        return [os.path.join(outdir, stem + ".tif"), os.path.join(outdir, stem + ".opju")]
    raise ValueError("未知后端: " + backend)


def ensure_output_allowed(paths, force=False):
    """默认拒绝覆盖任何输出，避免 MATLAB/Origin 先导出再发现工程已存在。"""
    if not force:
        conflicts = [p for p in paths if os.path.exists(p)]
        if conflicts:
            raise FileExistsError("输出已存在，拒绝覆盖: %s\n（加 --force 或换 --name）"
                                  % ", ".join(conflicts))
