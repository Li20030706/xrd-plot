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
        step_y = (card_font_size / 72 + 2 / 600) / ax_h_in;
        for k = 1:numel(spec.cards)
            txt = text(ax, 'String', sprintf('%s %s', ...
                tex_label(spec.cards(k).label), spec.cards(k).card), ...
                'Units', 'normalized', ...
                'Position', [right, top_y - (k - 1) * step_y, 0], ...
                'HorizontalAlignment', 'right', 'VerticalAlignment', 'top', ...
                'FontName', font_name, 'FontSize', card_font_size, ...
                'Color', card_colors(k, :), 'Tag', sprintf('card_label_%d', k));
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
    % 先写临时 TIF；差分自检通过后再改成正式文件名，避免自检改动图形状态。
    [~, temp_base] = fileparts(tempname);
    temp_tif = ['.' temp_base '.tif'];
    exportgraphics(fig, temp_tif, 'Resolution', style.dpi, ...
        'ContentType', 'auto', 'BackgroundColor', 'white');
    pad_to_page(temp_tif, ax_pos, page_w, page_h, style.dpi);

    % 视觉自检：隐藏全部文字后重绘，检查原文字框内是否残留曲线/轴线墨迹。
    labels = [struct('type', 'text', 'handle', ytitle, 'name', 'ytitle'); ...
              struct('type', 'legend', 'handle', lgd, 'name', 'Legend')];
    for k = 1:numel(text_handles)
        labels(end + 1) = struct('type', 'text', 'handle', text_handles(k), ...
            'name', text_names{k}); %#ok<AGROW>
    end
    self_check = check_labels(fig, labels, ax);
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

function report = check_labels(fig, labels, ax)
%CHECK_LABELS 差分渲染自检，逻辑对应 Origin 后端的 check_overlap。
    probe = [tempname '.png'];
    print(fig, probe, '-dpng', '-r150');
    with_labels = imread(probe);
    visibility = cell(numel(labels), 1);
    for k = 1:numel(labels)
        visibility{k} = labels(k).handle.Visible;
        labels(k).handle.Visible = 'off';
    end
    try
        print(fig, probe, '-dpng', '-r150');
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

    [h, w, ~] = size(without_labels);
    gray = rgb2gray(without_labels);
    report = struct('name', {}, 'dark_pixels', {}, 'clean', {});
    for k = 1:numel(labels)
        if strcmp(labels(k).type, 'legend')
            p = labels(k).handle.Position;
            extent = [ax.Position(1) + p(1) * ax.Position(3), ...
                      ax.Position(2) + p(2) * ax.Position(4), ...
                      p(3) * ax.Position(3), p(4) * ax.Position(4)];
        else
            e = labels(k).handle.Extent;
            extent = [ax.Position(1) + e(1) * ax.Position(3), ...
                      ax.Position(2) + e(2) * ax.Position(4), ...
                      e(3) * ax.Position(3), e(4) * ax.Position(4)];
        end
        x0 = max(1, floor(extent(1) * w) + 1);
        x1 = min(w, ceil((extent(1) + extent(3)) * w));
        y0 = max(1, h - ceil((extent(2) + extent(4)) * h));
        y1 = min(h, h - floor(extent(2) * h));
        count = 0;
        if x1 >= x0 && y1 >= y0
            count = sum(sum(gray(y0:y1, x0:x1) < 240 / 255));
        end
        clean = count < 6;
        report(end + 1) = struct('name', labels(k).name, ...
            'dark_pixels', count, 'clean', clean); %#ok<AGROW>
        fprintf('自检 %-10s 深色像素 %5d  %s\n', labels(k).name, count, ...
            merge_string(clean, '干净', '压线！'));
    end
end

function pad_to_page(path, ax_pos, page_w, page_h, dpi)
%PAD_TO_PAGE exportgraphics 自动裁掉白边；按坐标框位置补回固定页面。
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
    imwrite(canvas, path, 'tif', 'Resolution', dpi);
    fprintf('画布补边: 左 %d, 上 %d, 右 %d, 下 %d px\n', origin_x, origin_y, ...
        target_w - origin_x - w, target_h - origin_y - h);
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
