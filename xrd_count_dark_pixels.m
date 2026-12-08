function [count, clean] = xrd_count_dark_pixels(image, box)
%XRD_COUNT_DARK_PIXELS 统计图像框中灰度 < 240 的像素，并返回是否干净。
%   image 可为 RGB 图像数组或文件路径；box = [x0 y0 x1 y1]，1-based 且包含端点。
%   imread 返回 uint8（0-255），阈值必须直接用 240，不能写成 240/255。
    if ischar(image) || isstring(image)
        image = imread(image);
    end
    if size(image, 3) == 1
        gray = image;
    else
        gray = rgb2gray(image);
    end
    count = sum(sum(gray(box(2):box(4), box(1):box(3)) < 240));
    clean = count == 0;
end
