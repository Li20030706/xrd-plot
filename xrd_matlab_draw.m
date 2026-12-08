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
    box(ax, 'on');
    set(ax, 'FontName', font_name, 'FontSize', font_size, ...
        'TickLabelInterpreter', 'tex', 'YDir', 'normal', 'YTick', [], ...
        'XMinorTick', 'off', 'TickDir', 'in', 'LineWidth', 1);
    xlim(ax, spec.xlim);
    ylim(ax, spec.ylim);
    major = ceil(spec.xlim(1) / 10) * 10:10:floor(spec.xlim(2) / 10) * 10;
    ax.XTick = major;
    sample_line = plot(ax, spec.sample_x, spec.sample_y, ...
        'Color', sample_color, 'LineWidth', style.sample_w / 500, ...
        'Clipping', 'on', 'Tag', 'sample');
    minor = ceil(spec.xlim(1) / 5) * 5:5:floor(spec.xlim(2) / 5) * 5;
    minor = setdiff(minor, major);
    for k = 1:numel(minor)
        line(ax, [minor(k) minor(k)], [0 0.012], 'Color', [0 0 0], ...
            'LineWidth', 0.5, 'Clipping', 'off', 'Tag', 'xrd_minor_tick');
    end
    xlabel(ax, '2\theta (degree)', 'FontName', font_name, ...
        'FontSize', font_size, 'Color', '0 0 0');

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
    lgd.Units = 'normalized';
    old_pos = lgd.Position;
    pad_x = style.legend_pad_r / 600 / ax_w_in;
    pad_y = style.legend_pad_t / 600 / ax_h_in;
    lgd.Position = [1 - pad_x - old_pos(3), 1 - pad_y - old_pos(4), ...
                    old_pos(3), old_pos(4)];

    drawnow;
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
    avoid_peak_overlaps(fig, labels, ax, [spec.peak_labels.x], ...
        style.dpi, ax_w_in, ax_h_in);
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

function avoid_peak_overlaps(fig, labels, ax, peak_positions, dpi, ax_w_in, ax_h_in)
%AVOID_PEAK_OVERLAPS 用保守字宽避开邻近强峰，再按 300 dpi 像素复验。
    px_per_degree = ax_w_in * dpi / diff(ax.XLim);
    shifts = [0 -80 80 -140 140 -200 200];
    raises = [0 40 80 120];
    for k = 1:numel(labels)
        if ~startsWith(labels(k).name, 'pk')
            continue
        end
        handle = labels(k).handle;
        original = handle.Position;
        label_index = sscanf(labels(k).name, 'pk%d');
        own_position = peak_positions(label_index);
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
        if lower > 0
            shift_used = ceil(lower);
        elseif upper < 0
            shift_used = floor(upper);
        end
        handle.Position(1) = original(1) + shift_used / (dpi * ax_w_in);
        drawnow;
        single = check_labels(fig, labels(k), ax, dpi, false);
        chosen = single.clean;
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
                single = check_labels(fig, labels(k), ax, dpi, false);
                if single.clean
                    shift_used = shifts(s);
                    raise_used = raises(r);
                    chosen = true;
                    break
                end
            end
        end
        if ~chosen
            handle.Position = original;
            error('XRD:LabelOverlap', '无法为 %s 找到无压线的位置', labels(k).name);
        end
        if shift_used ~= 0 || raise_used ~= 0
            fprintf('标注避让 %s: 水平 %d px, 上移 %d px\n', ...
                labels(k).name, shift_used, raise_used);
        end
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
    if numel(columns) < 2 || numel(rows) < 2
        error('XRD:FrameNotFound', '无法定位导出图的坐标框');
    end
    target_w = round(page_w * dpi);
    target_h = round(page_h * dpi);
    origin_x = round(ax_pos(1) * target_w) - columns(1) + 1;
    origin_y = round((1 - ax_pos(2) - ax_pos(4)) * target_h) - rows(1) + 1;
    if origin_x < 0 || origin_y < 0 || origin_x + w > target_w || origin_y + h > target_h
        error('XRD:PageBounds', '导出内容超出固定页面: size=%dx%d origin=%d,%d frame=%d,%d,%d,%d', ...
            w, h, origin_x, origin_y, columns(1), rows(1), columns(end), rows(end));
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
