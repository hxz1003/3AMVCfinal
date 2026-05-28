function [x ft] = EProjSimplex_new(v, k)
%EPROJSIMPLEX_NEW 将向量投影到单纯形约束集。
%   [X, FT] = EPROJSIMPLEX_NEW(V, K) 求解：
%     min  1/2 || x - v||^2
%     s.t. x >= 0, 1'x = k
%   默认 k=1（标准概率单纯形）。
%
%   输入：
%   v - 数值向量
%   k - 单纯形约束和，正标量，默认 1
%
%   输出：
%  x  - 投影结果，与 v 同尺寸
%  ft - 迭代次数（含首次）

if nargin < 2
    k = 1;
end

validateattributes(v, {'double', 'single'}, {'vector', 'nonempty', 'real'}, mfilename, 'v', 1);
validateattributes(k, {'double', 'single'}, {'scalar', 'real', 'finite', 'positive'}, mfilename, 'k', 2);
if any(~isfinite(v(:)))
    error('EProjSimplex_new:InvalidInput', '输入 v 合有 NaN 或 Inf。');
end

ft=1;
n = numel(v);

v0 = v(:) - mean(v(:)) + k/n;
vmin = min(v0);
if vmin < 0
    f = 1;
    lambda_m = 0;
    while abs(f) > 10^-10
        v1 = v0 - lambda_m;
        posidx = v1>0;
        npos = sum(posidx);
        g = -npos;
        f = sum(v1(posidx)) - k;
        lambda_m = lambda_m - f/g;
        ft=ft+1;
        if ft > 100
            x = max(v1,0);
            if ~isequal(size(v), size(x))
                x = reshape(x, size(v));
            end
            return;
        end
    end
    x = max(v1,0);
else
    x = v0;
end

if ~isequal(size(v), size(x))
    x = reshape(x, size(v));
end