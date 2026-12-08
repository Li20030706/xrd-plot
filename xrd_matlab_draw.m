function result = xrd_matlab_draw(spec, force)
%XRD_MATLAB_DRAW 无界面双层 XRD 图：样品层 + X 联动、Y 独立的卡片层。
%   spec 由 Python 核心层生成；.m 中嵌入同一份 spec 后可独立复跑。
%   页面 8.43 x 7.40 in；导出 300 dpi TIF 与可编辑 FIG。
    if nargin < 2
        force = false;
    end
    outdir = spec.outdir;
    stem = spec.stem;
    tif_path = fullfile(outdir, [stem '.tif']);
    fig_path = fullfile(outdir, [stem '.fig']);
    targets = {tif_path, fig_path};
    if ~force
        for i = 1:numel(targets)
            if exist(targets{i}, 'file')
                error('XRD:OutputExists', '输出已存在，拒绝覆盖: %s', targets{i});
            end
        end
    end

    style = spec.style;
    page_w = style.page_in(1);
    page_h = style.page_in(2);
    layer = style.layer_pct / 100;
    ax_pos = [layer(1), 1 - layer(2) - layer(4), layer(3), layer(4)];
    ax_w_in = ax_pos(3) * page_w;
    ax_h_in = ax_pos(4) * page_h;
    font_name = style.font;
    font_size = style.font_size;
    card_font_size = style.card_font_size;
    sample_color = rgb(style.sample_color);
    card_colors = zeros(numel(spec.cards), 3);
    for k = 1:numel(spec.cards)
        card_colors(k, :) = rgb(style.card_colors{k});
    end

    old_pwd = pwd;
    cd(outdir);
    fig = figure('Visible', 'off', 'Units', 'inches', ...
        'Position', [0 0 page_w page_h], 'Color', 'w', 'Name', stem, ...
        'MenuBar', 'none', 'ToolBar', 'none', 'HandleVisibility', 'on');
    cleanup = onCleanup(@() close_restore(fig, old_pwd));

    % 卡片层先创建，位于底层；Visible off 只隐藏坐标框，曲线照常渲染。
    card_ax = axes(fig, 'Units', 'normalized', 'Position', ax_pos, ...
        'Visible', 'off', 'HandleVisibility', 'on');
    hold(card_ax, 'on');
    box(card_ax, 'off');
    xlim(card_ax, spec.xlim);
    ylim(card_ax, [0 spec.card_y]);
    stick_lines = gobjects(0);
    card_rows = spec.card_rows;
    for k = 1:numel(spec.cards)
        if ~isempty(card_rows)
            stick_lines(end + 1) = plot(card_ax, card_rows(:, 1), card_rows(:, k + 1), ...
                'Color', card_colors(k, :), 'LineWidth', style.stick_w / 500, ...
                'Clipping', 'on', 'Tag', sprintf('card_%d', k)); %#ok<AGROW>
        end
    end

    % 样品层在上层，必须透明才能透出底层卡片棒；方框轴刻度朝内。
    ax = axes(fig, 'Units', 'normalized', 'Position', ax_pos, ...
        'Color', 'none', 'HandleVisibility', 'on');
    hold(ax, 'on');
    set(ax, 'FontName', font_name, 'FontSize', font_size, ...
        'TickLabelInterpreter', 'tex', 'YDir', 'normal', 'YTick', [], ...
        'XMinorTick', 'on', 'TickDir', 'out', 'LineWidth', 1);
    xlim(ax, spec.xlim);
    ylim(ax, spec.ylim);
    sample_line = plot(ax, spec.sample_x, spec.sample_y, ...
        'Color', sample_color, 'LineWidth', style.sample_w / 500, ...
        'Clipping', 'on', 'Tag', 'sample');
    major = ceil(spec.xlim(1) / 10) * 10:10:floor(spec.xlim(2) / 10) * 10;
    ax.XTick = major;
    minor = setdiff(5:5:floor(spec.xlim(2) / 5) * 5, major);
    ax.XAxis.MinorTickValues = minor;
    % 固定 10°/5° 网格；XLim 改变时仍按固定网格重算，不退化成 5° 主刻度。
    addlistener(ax, 'XLim', 'PostSet', @(~, ~) update_fixed_xticks(ax));
    ax.CreateFcn = @(src, ~) addlistener(src, 'XLim', 'PostSet', ...
        @(~, ~) update_fixed_xticks(src));
    ax.TickLength = [0.014 0.030];  % 300 dpi 实测主刻度约 30 px、次刻度约 14 px
    xlabel(ax, '2\theta (degree)', 'FontName', font_name, ...
        'FontSize', font_size, 'Color', '0 0 0');
    % plot/xlabel 可能重置 Box；在所有原生轴对象之后关闭，保留底部刻度、去掉顶部镜像刻度。
    box(ax, 'off');
    frame = annotation(fig, 'rectangle', ax_pos, ...
        'EdgeColor', [0 0 0], 'FaceColor', 'none', 'LineWidth', 1);
    frame.Tag = 'frame_box';
    fprintf('AXES_BOX=%s TICKLEN=%s TICKDIR=%s\n', ...
        ax.Box, mat2str(ax.TickLength), ax.TickDir);

    % linkaxes 只链 X，卡片 Y 保持独立；平移/缩放时两层仍同步。
    linkaxes([ax card_ax], 'x');

    text_handles = gobjects(0);
    text_names = {};
    if true
        ytitle = text(ax, 'String', 'Intensity (a.u.)', 'Units', 'normalized', ...
            'Position', [-style.ytitle_gap / 600 / ax_w_in, 0.5, 0], ...
            'Rotation', 90, 'HorizontalAlignment', 'center', ...
            'VerticalAlignment', 'middle', 'FontName', font_name, ...
            'FontSize', font_size, 'Color', '0 0 0', 'Tag', 'ytitle');
    end

    % 图例只默认保留样品名；可选加入卡片名。
    legend_names = {stem};
    legend_lines = sample_line;
    if spec.legend_cards
        for k = 1:numel(stick_lines)
            legend_names{end + 1} = spec.cards(k).label; %#ok<AGROW>
            legend_lines(end + 1) = stick_lines(k); %#ok<AGROW>
        end
    end
    lgd = legend(ax, legend_lines, legend_names, 'Location', 'northeast', ...
        'Interpreter', 'none', 'FontName', font_name, 'FontSize', font_size, ...
        'Box', 'off', 'EdgeColor', 'none', 'TextColor', '0 0 0');
    lgd.Units = 'normalized';  % legend Position 相对整张 figure
    drawnow;  % 先取得字体渲染后的真实图例宽度
    old_pos = lgd.Position;
    ax_r = ax.Position(1) + ax.Position(3);
    ax_t = ax.Position(2) + ax.Position(4);
    % MATLAB legend 外框还有约 13.5/19 px 内边距；补偿后文字实际距离等于常量值。
    pad_x = (style.legend_pad_r - 27) / 600 / page_w;
    pad_y = (style.legend_pad_t - 38) / 600 / page_h;
    lgd.Position = [ax_r - pad_x - old_pos(3), ax_t - pad_y - old_pos(4), ...
                    old_pos(3), old_pos(4)];

    drawnow;
    align_legend_pixels(fig, lgd, ax_pos, page_w, page_h, style.dpi, ...
        style.legend_pad_r / 600 * style.dpi, ...
        style.legend_pad_t / 600 * style.dpi);
    % 旋转标题按实际渲染宽度校正，使其右边缘距左轴 98 设备单位。
    ytitle.Units = 'normalized';
    ytitle_extent = ytitle.Extent;
    target_right = -style.ytitle_gap / 600 / ax_w_in;
    ytitle.Position(1) = ytitle.Position(1) + target_right - ...
        (ytitle_extent(1) + ytitle_extent(3));
    drawnow;

    if ~spec.no_labels
        right = 1 - style.legend_pad_r / 600 / ax_w_in;
        top_y = spec.card_label_y / spec.ylim(2);
        gap_y = 4 / style.dpi / ax_h_in;  % 300 dpi 下留 4 px，避免文字框相交
        previous_top = top_y;
        previous_height = 0;
        for k = 1:numel(spec.cards)
            if k == 1
                label_y = top_y;
            else
                label_y = previous_top - previous_height - gap_y;
            end
            txt = text(ax, 'String', sprintf('%s %s', ...
                tex_label(spec.cards(k).label), spec.cards(k).card), ...
                'Units', 'normalized', ...
                'Position', [right, label_y, 0], ...
                'HorizontalAlignment', 'right', 'VerticalAlignment', 'top', ...
                'FontName', font_name, 'FontSize', card_font_size, ...
                'Color', card_colors(k, :), 'Tag', sprintf('card_label_%d', k));
            drawnow;
            previous_top = label_y;
            previous_height = txt.Extent(4);
            text_handles(end + 1) = txt; %#ok<AGROW>
            text_names{end + 1} = sprintf('cardlab%d', k);
        end
        % 峰标签底边 = 峰顶 + 30/600 in，换算到父层数据坐标。
        peak_offset = 30 / 600 / ax_h_in * spec.ylim(2);
        for k = 1:numel(spec.peak_labels)
            label = spec.peak_labels(k);
            px = (label.x - spec.xlim(1)) / diff(spec.xlim);
            py = (label.y + peak_offset) / spec.ylim(2);
            txt = text(ax, 'String', tex_label(label.text), 'Units', 'normalized', ...
                'Position', [px, py, 0], 'HorizontalAlignment', 'center', ...
                'VerticalAlignment', 'bottom', 'FontName', font_name, ...
                'FontSize', font_size, 'Color', rgb(label.color), ...
                'Tag', sprintf('peak_label_%d', k));
            text_handles(end + 1) = txt; %#ok<AGROW>
            text_names{end + 1} = sprintf('pk%d', k);
        end
    end

    set(fig, 'PaperUnits', 'inches', 'PaperPosition', [0 0 page_w page_h], ...
        'PaperSize', [page_w page_h]);

    % 视觉自检与导出同为 300 dpi；任何文字框内的曲线/棒/轴线像素都算违规。
    labels = [struct('type', 'text', 'handle', ytitle, 'name', 'ytitle'); ...
              struct('type', 'legend', 'handle', lgd, 'name', 'Legend')];
    for k = 1:numel(text_handles)
        labels(end + 1) = struct('type', 'text', 'handle', text_handles(k), ...
            'name', text_names{k}); %#ok<AGROW>
    end
    skipped = {};
    if ~spec.no_labels
        [labels, text_handles, text_names, skipped] = avoid_peak_overlaps( ...
            fig, labels, ax, text_handles, text_names, ...
            spec.peak_label_candidates, numel(spec.peak_labels), ...
            style.dpi, ax_w_in, ax_h_in);
    end
    self_check = check_labels(fig, labels, ax, style.dpi, true);
    bad = self_check(~[self_check.clean]);
    if ~isempty(bad)
        error('XRD:LabelOverlap', '300 dpi 文字自检未通过: %s', ...
            strjoin({bad.name}, ', '));
    end
    check_text_box_overlaps(text_handles, text_names, ax);

    % 自检通过后才写正式 TIF，保证导出包含避让后的最终标注位置。
    [~, temp_base] = fileparts(tempname);
    temp_tif = ['.' temp_base '.tif'];
    exportgraphics(fig, temp_tif, 'Resolution', style.dpi, ...
        'ContentType', 'auto', 'BackgroundColor', 'white');
    pad_to_page(temp_tif, ax_pos, page_w, page_h, style.dpi);
    if force
        movefile(temp_tif, tif_path, 'f');
    else
        movefile(temp_tif, tif_path);
    end
    savefig(fig, fig_path);
    fprintf('页面: %.2f x %.2f in\n', page_w, page_h);
    fprintf('TIF: %s\n', tif_path);
    fprintf('FIG: %s\n', fig_path);
    fprintf('图层: 2（样品 Y 0-%.0f；卡片 Y 0-%.0f；X 联动）\n', ...
        spec.ylim(2), spec.card_y);
    result = struct('tif', tif_path, 'fig', fig_path, 'self_check', self_check);
    result.skipped_labels = skipped;
end

function report = check_labels(fig, labels, ax, dpi, verbose)
%CHECK_LABELS 在导出分辨率下隐藏文字重绘；文字框内任何深色像素都算违规。
    if nargin < 5
        verbose = true;
    end
    [~, probe_base] = fileparts(tempname);
    probe = ['.' probe_base '.png'];
    visibility = cell(numel(labels), 1);
    for k = 1:numel(labels)
        visibility{k} = labels(k).handle.Visible;
        labels(k).handle.Visible = 'off';
    end
    try
        exportgraphics(fig, probe, 'Resolution', dpi, ...
            'ContentType', 'auto', 'BackgroundColor', 'white');
        pad_to_page(probe, ax.Position, fig.Position(3), fig.Position(4), dpi, false);
        without_labels = imread(probe);
    catch err
        for k = 1:numel(labels)
            labels(k).handle.Visible = visibility{k};
        end
        delete(probe);
        rethrow(err);
    end
    for k = 1:numel(labels)
        labels(k).handle.Visible = visibility{k};
    end
    delete(probe);
    drawnow;

    [h, w, ~] = size(without_labels);
    report = struct('name', {}, 'dark_pixels', {}, 'clean', {}, 'in_bounds', {});
    for k = 1:numel(labels)
        extent = label_extent(labels(k), ax);
        in_bounds = extent(1) >= 0 && extent(2) >= 0 && ...
            extent(1) + extent(3) <= 1 + 1e-6 && ...
            extent(2) + extent(4) <= 1 + 1e-6;
        x0 = max(1, floor(extent(1) * w) + 1);
        x1 = min(w, ceil((extent(1) + extent(3)) * w));
        y0 = max(1, h - ceil((extent(2) + extent(4)) * h));
        y1 = min(h, h - floor(extent(2) * h));
        count = 0;
        if x1 >= x0 && y1 >= y0
            count = xrd_count_dark_pixels(without_labels, [x0 y0 x1 y1]);
        end
        clean = in_bounds && count == 0;
        report(end + 1) = struct('name', labels(k).name, ...
            'dark_pixels', count, 'clean', clean, 'in_bounds', in_bounds); %#ok<AGROW>
        if verbose
            if ~in_bounds
                verdict = '越界！';
            else
                verdict = merge_string(clean, '干净', '压线！');
            end
            fprintf('自检 %-10s 深色像素 %5d  %s\n', labels(k).name, count, verdict);
        end
    end
end

function extent = label_extent(label, ax)
    if strcmp(label.type, 'legend')
        p = label.handle.Position;
        extent = [ax.Position(1) + p(1) * ax.Position(3), ...
                  ax.Position(2) + p(2) * ax.Position(4), ...
                  p(3) * ax.Position(3), p(4) * ax.Position(4)];
    else
        e = label.handle.Extent;
        extent = [ax.Position(1) + e(1) * ax.Position(3), ...
                  ax.Position(2) + e(2) * ax.Position(4), ...
                  e(3) * ax.Position(3), e(4) * ax.Position(4)];
    end
end

function [labels, text_handles, text_names, skipped] = avoid_peak_overlaps( ...
        fig, labels, ax, text_handles, text_names, candidates, target_count, ...
        dpi, ax_w_in, ax_h_in)
%AVOID_PEAK_OVERLAPS 候选池 + 贪心放置；放不下的峰跳过并继续更矮候选。
%   初始前 N 个标签保持可见，若本调用被负向控制禁用，300 dpi 自检仍会报压线。
    initial_handles = cell(numel(candidates), 1);
    for k = numel(labels):-1:1
        if startsWith(labels(k).name, 'pk')
            index = sscanf(labels(k).name, 'pk%d');
            initial_handles{index} = labels(k).handle;
            labels(k) = [];
        end
    end
    for k = 1:numel(initial_handles)
        if ~isempty(initial_handles{k})
            initial_handles{k}.Visible = 'off';
            remove = text_handles == initial_handles{k};
            text_handles(remove) = [];
            text_names(remove) = [];
        end
    end

    selected = 0;
    skipped = {};
    for k = 1:numel(candidates)
        if selected >= target_count
            break
        end
        label = candidates(k);
        if k <= numel(initial_handles) && ~isempty(initial_handles{k})
            handle = initial_handles{k};
            handle.Visible = 'on';
        else
            handle = make_peak_text(ax, label, k, ax_h_in);
            handle.Visible = 'on';
        end
        entry = struct('type', 'text', 'handle', handle, ...
            'name', sprintf('pk%d', k));
        [chosen, shift_used, raise_used] = try_place_peak_label( ...
            fig, entry, labels, ax, [candidates.x], k, dpi, ax_w_in, ax_h_in);
        if chosen
            selected = selected + 1;
            name = sprintf('pk%d', selected);
            handle.Tag = sprintf('peak_label_%d', selected);
            entry.name = name;
            labels(end + 1) = entry; %#ok<AGROW>
            text_handles(end + 1) = handle; %#ok<AGROW>
            text_names{end + 1} = name; %#ok<AGROW>
            if shift_used ~= 0 || raise_used ~= 0
                fprintf('标注避让 %s: 水平 %d px, 上移 %d px\n', ...
                    name, shift_used, raise_used);
            end
        else
            delete(handle);
            skipped{end + 1} = sprintf( ...
                '标注跳过 峰簇 [%.2f,%.2f] (%s)：邻近峰过密', ...
                label.cluster(1), label.cluster(2), tex_label(label.text)); %#ok<AGROW>
            fprintf('%s\n', skipped{end});
        end
    end
    for k = 1:numel(initial_handles)
        if ~isempty(initial_handles{k}) && ishandle(initial_handles{k}) && ...
                strcmp(initial_handles{k}.Visible, 'off')
            delete(initial_handles{k});
        end
    end
    if selected == 0
        warning('XRD:NoPeakLabels', '没有峰标签可放置，按无标签正常出图');
    end
    fprintf('标注完成: 成功 %d, 跳过 %d\n', selected, numel(skipped));
end

function handle = make_peak_text(ax, label, index, ax_h_in)
    handle = text(ax, 'String', tex_label(label.text), 'Units', 'normalized', ...
        'Position', [(label.x - ax.XLim(1)) / diff(ax.XLim), ...
                     (label.y + 30 / 600 / ax_h_in * ax.YLim(2)) / ax.YLim(2), 0], ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
        'FontName', 'Arial', 'FontSize', 22, 'Color', rgb(label.color), ...
        'Tag', sprintf('peak_label_%d', index), 'Visible', 'off');
end

function overlaps = label_boxes_intersect(entry, labels, ax)
    a = label_extent(entry, ax);
    overlaps = false;
    for k = 1:numel(labels)
        if labels(k).handle == entry.handle
            continue
        end
        b = label_extent(labels(k), ax);
        overlap_w = min(a(1) + a(3), b(1) + b(3)) - max(a(1), b(1));
        overlap_h = min(a(2) + a(4), b(2) + b(4)) - max(a(2), b(2));
        if overlap_w > 1e-6 && overlap_h > 1e-6
            overlaps = true;
            return
        end
    end
end

function ok = label_in_bounds(entry, ax)
    extent = label_extent(entry, ax);
    ok = extent(1) >= 0 && extent(2) >= 0 && ...
        extent(1) + extent(3) <= 1 + 1e-6 && ...
        extent(2) + extent(4) <= 1 + 1e-6;
end

function [chosen, shift_used, raise_used] = try_place_peak_label( ...
        fig, entry, labels, ax, peak_positions, label_index, dpi, ax_w_in, ax_h_in)
%TRY_PLACE_PEAK_LABEL 有界水平/垂直搜索；失败返回 false，由调用方跳过。
    handle = entry.handle;
    original = handle.Position;
    own_position = peak_positions(label_index);
    px_per_degree = ax_w_in * dpi / diff(ax.XLim);
    half_width = 0.55 * handle.FontSize / 72 * dpi * numel(handle.String) / 2;
    lower = -inf;
    upper = inf;
    for j = 1:numel(peak_positions)
        if j == label_index
            continue
        end
        delta = (peak_positions(j) - own_position) * px_per_degree;
        if delta > 0
            upper = min(upper, delta - half_width - 60);
        else
            lower = max(lower, delta + half_width + 60);
        end
    end
    shift_used = 0;
    if lower > upper
        shift_used = 0;  % 密集峰几何上放不下，交给有界搜索后跳过
    elseif lower > 0
        shift_used = ceil(lower);
    elseif upper < 0
        shift_used = floor(upper);
    end
    is_hkl = contains(handle.String, '(');
    if lower > upper && ~is_hkl
        shifts = 0;              % 数值密集峰只尝试有限抬高，避免无效长搜索
        raises = [0 60 120];
    elseif is_hkl
        shifts = [0 -80 80 -140 140];
        raises = [0 40 80 120];
    else
        shifts = [0 -80 80 -140 140];
        raises = [0 40 80 120];
    end
    shift_used = max(-150, min(150, shift_used));
    handle.Position(1) = original(1) + shift_used / (dpi * ax_w_in);
    drawnow;
    chosen = false;
    if label_in_bounds(entry, ax)
        single = check_labels(fig, entry, ax, dpi, false);
        chosen = single.clean && ~label_boxes_intersect(entry, labels, ax);
    end
    raise_used = 0;
    for r = 1:numel(raises)
        if chosen
            break
        end
        for s = 1:numel(shifts)
            if shifts(s) == 0 && raises(r) == 0
                continue
            end
            handle.Position = original + [shifts(s) / (dpi * ax_w_in), ...
                                           raises(r) / (dpi * ax_h_in), 0];
            drawnow;
            if ~label_in_bounds(entry, ax)
                continue
            end
            single = check_labels(fig, entry, ax, dpi, false);
            if single.clean && ~label_boxes_intersect(entry, labels, ax)
                shift_used = shifts(s);
                raise_used = raises(r);
                chosen = true;
                break
            end
        end
    end
    if ~chosen
        handle.Position = original;
    end
end


function check_text_box_overlaps(text_handles, text_names, ax)
%CHECK_TEXT_BOX_OVERLAPS Phase/峰标签的文字框不得相交。
    extents = zeros(numel(text_handles), 4);
    for k = 1:numel(text_handles)
        e = text_handles(k).Extent;
        extents(k, :) = [ax.Position(1) + e(1) * ax.Position(3), ...
                         ax.Position(2) + e(2) * ax.Position(4), ...
                         e(3) * ax.Position(3), e(4) * ax.Position(4)];
    end
    for i = 1:numel(text_handles)
        for j = i + 1:numel(text_handles)
            overlap_w = min(extents(i, 1) + extents(i, 3), ...
                            extents(j, 1) + extents(j, 3)) - ...
                        max(extents(i, 1), extents(j, 1));
            overlap_h = min(extents(i, 2) + extents(i, 4), ...
                            extents(j, 2) + extents(j, 4)) - ...
                        max(extents(i, 2), extents(j, 2));
            if overlap_w > 1e-6 && overlap_h > 1e-6
                error('XRD:LabelBoxOverlap', '文字框相交: %s / %s', ...
                    text_names{i}, text_names{j});
            end
        end
    end
    fprintf('文字框相交: 0\n');
end

function pad_to_page(path, ax_pos, page_w, page_h, dpi, verbose)
%PAD_TO_PAGE exportgraphics 自动裁掉白边；按坐标框位置补回固定页面。
    if nargin < 6
        verbose = true;
    end
    image = imread(path);
    [h, w, channels] = size(image);
    if channels == 1
        image = repmat(image, [1 1 3]);
    end
    dark = rgb2gray(image) < 100;
    columns = find(sum(dark, 1) > 0.6 * h);
    rows = find(sum(dark, 2) > 0.6 * w);
    target_w = round(page_w * dpi);
    target_h = round(page_h * dpi);
    origin_x = locate_canvas_origin(columns, ...
        round(ax_pos(1) * target_w), ...
        round((ax_pos(1) + ax_pos(3)) * target_w) + 3, w);
    origin_y = locate_canvas_origin(rows, ...
        round((1 - ax_pos(2) - ax_pos(4)) * target_h), ...
        round((1 - ax_pos(2)) * target_h) + 3, h);
    if origin_x < 0 || origin_y < 0 || origin_x + w > target_w || origin_y + h > target_h
        error('XRD:PageBounds', '导出内容超出固定页面: size=%dx%d origin=%d,%d', ...
            w, h, origin_x, origin_y);
    end
    canvas = 255 * ones(target_h, target_w, 3, 'uint8');
    canvas(origin_y + 1:origin_y + h, origin_x + 1:origin_x + w, :) = image;
    [~, ~, ext] = fileparts(path);
    if strcmpi(ext, '.png')
        imwrite(canvas, path, 'png');
    else
        imwrite(canvas, path, 'tif', 'Resolution', dpi);
    end
    if verbose
        fprintf('画布补边: 左 %d, 上 %d, 右 %d, 下 %d px\n', origin_x, origin_y, ...
            target_w - origin_x - w, target_h - origin_y - h);
    end
end

function origin = locate_canvas_origin(indices, target_a, target_b, image_size)
%LOCATE_CANVAS_ORIGIN 自动裁剪偶尔只保留一侧框线，用目标页面反解原点。
    groups = index_groups(indices);
    if isempty(groups)
        error('XRD:FrameNotFound', '无法定位导出图的坐标框');
    end
    if size(groups, 1) >= 2
        origin = target_a - groups(1, 1) + 1;
        return
    end
    candidates = [target_a - groups(1, 1) + 1, target_b - groups(1, 2) + 1];
    valid = candidates >= 0 & candidates + image_size <= max(target_a, target_b) + image_size;
    if ~any(valid)
        error('XRD:FrameNotFound', ...
            '无法根据单侧框线定位画布: indices=%s target=%d,%d image=%d candidates=%s', ...
            mat2str(indices), target_a, target_b, image_size, mat2str(candidates));
    end
    origin = min(candidates(valid));
end

function groups = index_groups(indices)
    if isempty(indices)
        groups = zeros(0, 2);
        return
    end
    starts = [1 find(diff(indices) > 1) + 1];
    ends = [find(diff(indices) > 1) numel(indices)];
    groups = [indices(starts)' indices(ends)'];
end

function align_legend_pixels(fig, lgd, ax_pos, page_w, page_h, dpi, target_r, target_t)
%ALIGN_LEGEND_PIXELS 用 300 dpi 像素反馈把图例文字对齐到目标间距。
    [~, probe_base] = fileparts(tempname);
    probe = ['.' probe_base '.png'];
    for iteration = 1:2
        exportgraphics(fig, probe, 'Resolution', dpi, ...
            'ContentType', 'auto', 'BackgroundColor', 'white');
        pad_to_page(probe, ax_pos, page_w, page_h, dpi, false);
        image = imread(probe);
        dark = rgb2gray(image) < 100;
        h = size(dark, 1);
        w = size(dark, 2);
        columns = find(sum(dark, 1) > 0.6 * h);
        rows = find(sum(dark, 2) > 0.6 * w);
        column_groups = index_groups(columns);
        row_groups = index_groups(rows);
        if isempty(column_groups) || isempty(row_groups)
            error('XRD:FrameNotFound', '图例对齐时无法定位坐标框');
        end
        right = column_groups(end, 2);
        top = row_groups(1, 1);
        roi = dark(top + 6:top + 350, right - 800:right - 5);
        [ys, xs] = find(roi);
        if isempty(xs)
            error('XRD:LegendNotFound', '图例对齐时未找到图例文字');
        end
        text_right = right - 800 + max(xs);
        text_top = top + 6 + min(ys);
        gap_r = right - 5 - text_right;
        gap_t = text_top - (top + 5);
        fprintf('LEGEND_ALIGN right_gap=%.1f top_gap=%.1f\n', gap_r, gap_t);
        if abs(gap_r - target_r) <= 1 && abs(gap_t - target_t) <= 1
            break
        end
        lgd.Position(1) = lgd.Position(1) + (gap_r - target_r) / (page_w * dpi);
        lgd.Position(2) = lgd.Position(2) + (gap_t - target_t) / (page_h * dpi);
        drawnow;
    end
    delete(probe);
end

function update_fixed_xticks(ax, ~)
    major = ceil(ax.XLim(1) / 10) * 10:10:floor(ax.XLim(2) / 10) * 10;
    ax.XTick = major;
    ax.XAxis.MinorTickValues = setdiff(5:5:floor(ax.XLim(2) / 5) * 5, major);
end

function close_restore(fig, old_pwd)
    if ishandle(fig)
        close(fig);
    end
    cd(old_pwd);
end

function value = merge_string(condition, yes, no)
    if condition
        value = yes;
    else
        value = no;
    end
end

function value = tex_label(value)
    value = strrep(value, '\-', '_');
end

function value = rgb(spec)
    parts = sscanf(spec, '%d,')';
    value = double(parts(1:3)) / 255;
end
