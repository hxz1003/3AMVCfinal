function [UU, A, Z, iter, obj, traceInfo] = algo_qp(X, Y, theta, beta, lambda, target_view, alignmentOptions)
%ALGO_QP 执行 3AMVC 主优化并在对齐阶段记录补充材料目标函数。
%   [UU, A, Z, ITER, OBJ] = ALGO_QP(X, Y, THETA, BETA, LAMBDA, TARGET_VIEW)
%   保持原始接口语义，OBJ 仍为主优化阶段的锚图重构目标。
%
%   [UU, A, Z, ITER, OBJ, TRACEINFO] = ALGO_QP(...) 额外返回对齐阶段
%   DSPFP/PFPA 的目标函数轨迹。TRACEINFO.alignmentMaxObjectiveTrace 对应
%   原 3AMVC 补充材料 Eq.(2)，适合绘制论文中的收敛曲线。
%
%   [...] = ALGO_QP(..., ALIGNMENTOPTIONS) 将对齐选项传给 ALIGNED，
%   例如 struct('alignmentMode','softTopL','topL',3)。省略时使用
%   ALIGNED 的默认软 top-L 对齐。
%
%   输入参数：
%   X           : cell 数组，每个单元为 n*d_i 的视图特征矩阵。
%   Y           : n*1 标签向量，仅用于确定聚类数。
%   THETA       : cell 数组，每个单元为 m_i*d_i 的锚点矩阵。
%   BETA        : 锚图正则化参数。
%   LAMBDA      : 对齐结构项权重。
%   TARGET_VIEW : 基准视图编号。
%   ALIGNMENTOPTIONS : 可选，对齐阶段配置结构体。
%
%   输出参数：
%   UU        : 融合锚图 SVD 后的嵌入矩阵。
%   A         : 每个视图的投影矩阵。
%   Z         : 融合后的锚图。
%   ITER      : 主优化阶段迭代次数。
%   OBJ       : 主优化阶段目标函数轨迹，保留向后兼容。
%   TRACEINFO : 对齐阶段补充材料目标函数轨迹与诊断信息。

%% initialize
if nargin < 7 || isempty(alignmentOptions)
    alignmentOptions = struct();
end

maxIter = 50 ; % the number of iterations
numview = length(X);
numsample = size(Y,1);
numClusters = numel(unique(Y));
M = cell(numview,1);
A = cell(numview, 1);
Zi = cell(numview, 1);
standardizeInfo = cell(numview, 1);

for i = 1:numview
    anchorCount = size(theta{i}, 1);
    if size(theta{i}, 2) ~= size(X{i}, 2)
        error('algo_qp:ThetaDimensionMismatch', ...
            '第 %d 个视图的锚点维度与数据维度不一致。', i);
    end
    % 沿用原始 3AMVC 的视图内标准化流程，并用同一组 mapstd 参数同步
    % 变换锚点，避免 X 与 A 处在不同特征空间。
    [X{i}, mapstdSettings] = safe_mapstd_standardize(X{i}'); % d*n
    A{i} = safe_mapstd_apply(theta{i}', mapstdSettings); % d*m
    standardizeInfo{i} = mapstdSettings;

    M{i} = A{i}' * X{i};
    Zi{i} = project_columns_to_simplex(M{i}, anchorCount, numsample);
end

flag = 1;
iter = 0;
obj = zeros(1, maxIter + 1);
traceInfo = struct();
optimizationTimer = tic;
%%
while flag
    iter = iter + 1;
    
    %% optimize A_i
    % 视图数通常较少，串行更新可避免未配置并行环境时对 Parallel Computing Toolbox 的依赖。
    for ia = 1:numview
        if size(A{ia},1)<size(A{ia},2)
            A{ia} = X{ia}*Zi{ia}'*pinv(Zi{ia}*Zi{ia}');
        else
            C = X{ia}*Zi{ia}';      
            [U,~,V] = svd(C,'econ');
            A{ia} = U*V';
        end
    end
    
   %% optimize Z-i            

    for a=1:numview
        anchorCount = size(theta{a}, 1);
        M{a} = compute_z_update_point(A{a}, X{a}, beta);
        Zi{a} = project_columns_to_simplex(M{a}, anchorCount, numsample);
    end

    %%
    term1 = 0;
    term2 = 0;
    for iv = 1:numview
        term1 = term1 + norm(X{iv} - A{iv} * Zi{iv},'fro')^2;
        term2 = term2 + norm(Zi{iv},'fro')^2;
    end
    
    obj(iter) = term1+beta*term2;
    
    stopByRelativeChange = false;
    if iter > 9
        prevObjScale = max(abs(obj(iter - 1)), eps(class(obj)));
        relativeChange = abs((obj(iter - 1) - obj(iter)) / prevObjScale);
        stopByRelativeChange = relativeChange < 1e-6;
    end

    if (iter>9) && (stopByRelativeChange || iter >= maxIter || obj(iter) < 1e-10)
        graphLearningTime = toc(optimizationTimer);
        alignmentTimer = tic;
        [Z, ~, alignmentInfo] = aligned(Zi, lambda, target_view, alignmentOptions);
        alignmentTime = toc(alignmentTimer);
        [Ufull,~,~]=svd(Z','econ');
        embeddingDim = min([numClusters, size(Ufull, 2), numsample]);
        UU = Ufull(:, 1:embeddingDim);
        if embeddingDim < numClusters
            warning('algo_qp:EmbeddingDimLessThanClusters', ...
                '融合锚图秩不足，嵌入维度 %d 小于类别数 %d。', embeddingDim, numClusters);
        end
        obj = obj(1:iter);
        traceInfo = build_trace_info(obj, alignmentInfo, standardizeInfo, Zi, alignmentOptions, ...
            graphLearningTime, alignmentTime);
        flag = 0;
    end
end
end
         
         
function Z = project_columns_to_simplex(M, anchorCount, numsample)
Z = zeros(anchorCount, numsample);
for ii = 1:numsample
    Z(:, ii) = EProjSimplex_new(M(:, ii));
end

if ~all(isfinite(Z(:)))
    error('algo_qp:InvalidAnchorGraph', '锚图 Z 出现 NaN 或 Inf。');
end
if max(abs(sum(Z, 1) - 1)) >= 1e-8
    error('algo_qp:InvalidAnchorGraphSum', '锚图 Z 的列和不为 1。');
end
if min(Z(:)) < -1e-10
    error('algo_qp:InvalidAnchorGraphNeg', '锚图 Z 存在明显负值。');
end
end

function M = compute_z_update_point(A, X, beta)
anchorCount = size(A, 2);
gramMatrix = A' * A;
orthogonalError = norm(gramMatrix - eye(anchorCount), 'fro') / max(sqrt(anchorCount), 1);
rightHandSide = A' * X;

if orthogonalError < 1e-8
    M = rightHandSide / (1 + beta);
    return;
end

% 非正交 A 下不能继续使用正交闭式。这里先求解岭回归无约束驻点，
% 再投影到单纯形，保持无第三方工具箱依赖。
ridgeMatrix = gramMatrix + beta * eye(anchorCount);
ridgeMatrix = (ridgeMatrix + ridgeMatrix') / 2;
[cholFactor, cholFlag] = chol(ridgeMatrix);
if cholFlag == 0
    M = cholFactor \ (cholFactor' \ rightHandSide);
else
    jitter = max(eps(class(ridgeMatrix)) * norm(ridgeMatrix, 'fro'), eps);
    M = (ridgeMatrix + jitter * eye(anchorCount)) \ rightHandSide;
end
end

function traceInfo = build_trace_info(graphObjTrace, alignmentInfo, standardizeInfo, preAlignmentZi, ...
    alignmentOptions, graphLearningTime, alignmentTime)
traceInfo = struct();
traceInfo.graphObjectiveTrace = graphObjTrace(:)';
traceInfo.alignmentInfo = alignmentInfo;
traceInfo.standardizeInfo = standardizeInfo;
traceInfo.preAlignmentZi = preAlignmentZi;
traceInfo.alignmentOptions = alignmentOptions;
traceInfo.graphLearningTime = graphLearningTime;
traceInfo.alignmentTime = alignmentTime;
traceInfo.alignmentMaxObjectiveTrace = alignmentInfo.totalMaxObjectiveTrace(:)';
traceInfo.alignmentLossObjectiveTrace = alignmentInfo.totalLossObjectiveTrace(:)';
traceInfo.objectiveTraceForPlot = traceInfo.alignmentMaxObjectiveTrace;
traceInfo.objectiveTraceType = 'SupplementEq2AlignmentMaxObjective';
traceInfo.lossTraceType = 'SupplementEq1AlignmentLoss';
traceInfo.note = ['obj 保留原主优化锚图重构目标；objectiveTraceForPlot 使用' ...
    '补充材料 Eq.(2) 的对齐最大化目标。'];
end

function [Y, settings] = safe_mapstd_standardize(X)
%SAFE_MAPSTD_STANDARDIZE 按列零均值单位方差标准化，不依赖 Neural Network Toolbox。
%   X 为 d*n 矩阵，每列为一个样本/特征维度。
%   返回标准化后的 Y 和 settings 结构体。
hasMapstd = exist('mapstd', 'file') == 2;
if hasMapstd
    [Y, settings] = mapstd(X, 0, 1);
else
    mu = mean(X, 2);
    sigma = std(X, 0, 2);
    sigma(sigma == 0) = 1;
    Y = bsxfun(@rdivide, bsxfun(@minus, X, mu), sigma);
    settings.mu = mu;
    settings.sigma = sigma;
    settings.hasMapstd = false;
end
end

function Y = safe_mapstd_apply(X, settings)
%SAFE_MAPSTD_APPLY 使用已有的标准化参数变换新数据。
if isfield(settings, 'hasMapstd') && ~settings.hasMapstd
    Y = bsxfun(@rdivide, bsxfun(@minus, X, settings.mu), settings.sigma);
else
    Y = mapstd('apply', X, settings);
end
end

