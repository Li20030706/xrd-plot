# -*- coding: utf-8 -*-
"""Origin COM 渲染后端；保留既有的双层图、标注与导出流程。"""
import os
import time

from origin_plot import OriginPlot
import xrd_core as core


def _rgb(spec):
    r, g, b = [int(v) for v in spec.split(",")[:3]]
    return 0x01000000 | (b << 16) | (g << 8) | r


def layer_rect(op, k):
    pg = op.app.ActivePage
    pw, ph = pg.Width, pg.Height
    ly = pg.Layers(k)
    l, t, w, h = [ly.GetNumProp(x) for x in ("Left", "Top", "Width", "Height")]
    return l / 100.0 * pw * 600, t / 100.0 * ph * 600, w / 100.0 * pw * 600, h / 100.0 * ph * 600


def set_rect(op, k, l, t, w, h, pw, ph):
    op.app.Execute('page.active = %d;' % (k + 1))
    op.app.Execute('layer.left=%g; layer.top=%g; layer.width=%g; layer.height=%g;'
                   % (l / pw * 100, t / ph * 100, w / pw * 100, h / ph * 100))


def add_text(op, name, text, size=core.FONT_SIZE, color=None):
    op.app.Execute('page.active = 1;')
    op.app.Execute('label -s -fs %g -fn %s -n %s "%s";'
                   % (size, core.FONT, name, text))
    ly = op.app.ActivePage.Layers(0)
    for i in range(ly.GraphObjects.Count):
        obj = ly.GraphObjects(i)
        if obj.Name == name:
            if color is not None:
                obj.SetNumProp("color", float(color))
            return obj
    return None


def add_card_labels(op, spec):
    """Phase 说明右对齐，放在右侧曲线与棒图之间的空白带。"""
    if not spec["cards"]:
        return
    l, t, w, h = layer_rect(op, 0)
    y1 = spec["ylim"][1]
    top1 = t + (y1 - spec["card_label_y"]) / y1 * h
    for k, card in enumerate(spec["cards"]):
        obj = add_text(op, "cardlab%d" % (k + 1), "%s %s" % (card["label"], card["card"]),
                       size=core.CARD_FONT_SIZE, color=_rgb(core.CARD_COLORS[k]))
        if obj is not None:
            obj.Left = int(l + w - core.LEGEND_PAD_R - obj.Width)
            obj.Top = int(top1 + k * (obj.Height + 2))


def place_legend(op, pad_r=core.LEGEND_PAD_R, pad_t=core.LEGEND_PAD_T):
    """按真实渲染框把图例放到右上，沿用原版三次迭代校正。"""
    lgn = op._find_object("Legend")
    if lgn is None:
        return False
    l, t, w, _h = layer_rect(op, 0)
    for _ in range(3):
        lgn.Left = int(l + w - pad_r - lgn.Width)
        lgn.Top = int(t + pad_t)
        tb = op._true_bbox("Legend")
        if tb is None:
            return True
        dx = (l + w - pad_r) - tb[2]
        dy = (t + pad_t) - tb[1]
        if abs(dx) <= 2 and abs(dy) <= 2:
            return True
        lgn.Left = int(lgn.Left + dx)
        lgn.Top = int(lgn.Top + dy)
    return True


def add_peak_labels(op, spec):
    """最强可匹配峰的 hkl 标注，底边高于峰顶 30 个设备单位。"""
    if not spec["peak_labels"]:
        return
    l, t, w, h = layer_rect(op, 0)
    x0, x1 = spec["xlim"]
    y0, y1 = spec["ylim"]
    for i, label in enumerate(spec["peak_labels"], 1):
        color = _rgb(label.get("color", core.SAMPLE_COLOR))
        obj = add_text(op, "pk%d" % i, label["text"], color=color)
        if obj is not None:
            obj.Left = int(l + (label["x"] - x0) / (x1 - x0) * w - obj.Width / 2.0)
            obj.Top = int(t + (y1 - label["y"]) / (y1 - y0) * h - obj.Height - 30)


def place_ytitle_gap(op, gap=core.YTITLE_GAP):
    """Y 标题右边缘距轴线 gap 个设备单位；沿用原渲染反馈逼近。"""
    op.app.ActivePage.Layers(0).Activate()
    l, _t, _w, _h = layer_rect(op, 0)
    target = l - gap

    def right_at(x):
        op.app.Execute('yl.x = %g;' % x)
        tb = op._left_title_bbox()
        return None if tb is None else tb[2]

    x, r = 0.0, right_at(0.0)
    if r is None:
        for probe in (-2, 2, -5, 5, -10, 10, -16, 16):
            r = right_at(probe)
            if r is not None:
                x = probe
                break
        if r is None:
            return False
    if abs(r - target) <= 2:
        return True
    direction = -1.0 if target < r else 1.0
    step = 1.0
    prev_x, prev_r = x, r
    for _ in range(16):
        x = prev_x + direction * step
        r = right_at(x)
        if r is None:
            step /= 2.0
            if step < 0.05:
                op.app.Execute('yl.x = %g;' % prev_x)
                return True
            continue
        if (r - target) * direction >= 0:
            if abs(r - prev_r) > 1e-6:
                x = prev_x + (target - prev_r) * (x - prev_x) / (r - prev_r)
            op.app.Execute('yl.x = %g;' % x)
            return True
        prev_x, prev_r = x, r
    op.app.Execute('yl.x = %g;' % prev_x)
    return True


def runner_name(spec):
    return spec["stem"] + ".opju"


def render(spec, outdir, force=False):
    paths = core.output_paths(spec, outdir, "origin")
    core.ensure_output_allowed(paths, force)
    op = OriginPlot()
    for page in list(op.app.Pages):
        if page.Name != core.KEEP_PAGE:
            try:
                op.delete_page(page.Name)
            except Exception:
                pass

    sample = [[float(x), float(y)] for x, y in zip(spec["sample_x"], spec["sample_y"])]
    cards = spec["cards"]
    book_s = op.new_book(sample, long_names=["2Theta", spec["stem"]])
    graph = op.line_plot(book_s, ncols=1, colors=[core.SAMPLE_COLOR], widths=[core.SAMPLE_W])
    op.app.Execute('win -a "%s"; page.active = 1;' % graph)
    op.app.Execute('layer.x.from=%g; layer.x.to=%g; layer.y.from=%g; layer.y.to=%g;'
                   % (*spec["xlim"], *spec["ylim"]))
    op.app.Execute('layer.x.inc=10; layer.x.minorTicks=1;')
    op.app.Execute('layer.x.showAxes=3; layer.y.showAxes=3;')
    op.app.Execute('layer.y.tickLength=0; layer.y2.tickLength=0; layer.x2.tickLength=0;')
    op.app.Execute('layer.y.showLabels=0; layer.y2.showLabels=0;')
    op.app.Execute('layer.x.label.pt=%g; layer.y.label.pt=%g;'
                   % (core.FONT_SIZE, core.FONT_SIZE))
    op.app.Execute('layer.x.label.font=1; layer.y.label.font=1;')
    op.app.Execute('xb.text$ = "2\u03b8 (degree)"; xb.fsize = %g;' % core.FONT_SIZE)
    op.app.Execute('yl.text$ = "Intensity (a.u.)"; yl.fsize = %g;' % core.FONT_SIZE)
    op.app.Execute('xt.text$=""; yr.text$="";')

    # 有卡片时再建立子图层；无真实卡片时只画样品谱。
    if cards:
        op.app.Execute('win -a "%s"; layadd type:=1;' % graph)
        book_c = op.new_book(spec["card_rows"],
                             long_names=["2Theta"] + [c["formula"] for c in cards])
        op.app.Execute('win -a "%s";' % graph)
        for j in range(2, len(cards) + 2):
            op.app.Execute('plotxy iy:=[%s]1!(1,%d) plot:=200 ogl:=[%s]2!;'
                           % (book_c, j, graph))
        op.app.Execute('page.active = 2; legend.show = 0;')
        op.app.Execute('xb.text$=""; yl.text$=""; xt.text$=""; yr.text$="";')
        op.app.Execute('layer.x.showLabels=0; layer.x2.showLabels=0;')
        op.app.Execute('layer.left=0; layer.top=0; layer.width=100; layer.height=100;')
        op.app.Execute('layer.x.link = 1; layer.y.link = 0;')
        op.app.Execute('layer.x.from=%g; layer.x.to=%g; layer.x.inc=10;' % tuple(spec["xlim"]))
        op.app.Execute('layer.y.from=0; layer.y.to=%g;' % spec["card_y"])
        op.app.Execute('layer.x.showAxes=0; layer.y.showAxes=0;')
        for k in range(len(cards)):
            op.app.Execute('layer.plot%d.color = %d;' % (k + 1, _rgb(core.CARD_COLORS[k])))
            op.app.Execute('layer.plot%d.line.width = %g;'
                           % (k + 1, core.STICK_W / 500.0))
        op.app.Execute('doc -u;')

    lines = [r"\l(1) " + spec["stem"]]
    if spec["legend_cards"]:
        lines += [r"\l(%d) %s" % (i + 2, c["label"]) for i, c in enumerate(cards)]
    op.app.Execute('page.active = 1;')
    op.set_legend("\r\n".join(lines), size=core.FONT_SIZE)
    op.app.Execute('legend.symbolwidth = 300;')
    op.app.Execute('page.width=%g; page.height=%g;'
                   % (core.PAGE_W * 600, core.PAGE_H * 600))
    set_rect(op, 0, core.LAYER[0] / 100 * core.PAGE_W * 600,
             core.LAYER[1] / 100 * core.PAGE_H * 600,
             core.LAYER[2] / 100 * core.PAGE_W * 600,
             core.LAYER[3] / 100 * core.PAGE_H * 600, core.PAGE_W * 600, core.PAGE_H * 600)
    op.app.ActivePage.Layers(0).Activate()
    place_legend(op)
    place_ytitle_gap(op)

    if not spec["no_labels"]:
        add_card_labels(op, spec)
        add_peak_labels(op, spec)
    names = ["Legend"] + ["cardlab%d" % (i + 1) for i in range(len(cards))]
    names += ["pk%d" % (i + 1) for i in range(len(spec["peak_labels"]))]
    ok, report = op.check_overlap(names=tuple(names))
    for name, count, verdict in report:
        print("  自检 %-10s 深色像素 %5d  %s" % (name, count, verdict))
    if not ok:
        print("!! 有元素压线：请调整标注或输出名")

    files, cm, px = op.export_dpi(outdir, name=spec["stem"], dpi=core.DPI, types=("tif",))
    print("导出: %.2f x %.2f cm -> %d x %d px" % (cm[0], cm[1], px[0], px[1]))
    for f, ok2, sz in files:
        print("  ", f, ok2, sz)
    proj = paths[1]
    ok3 = False
    for _ in range(3):
        ok3, _e = op.save_project(proj, overwrite=True)
        if ok3:
            break
        time.sleep(0.8)
    print("工程:", proj, ok3)
    if not ok3 or not all(item[1] for item in files):
        raise RuntimeError("Origin 导出失败")
    return paths
