function [S, T, info] = aligned(Z, c, target_view, options)
%ALIGNED 使用锚图列相似度加权对齐多视图锚图。
%   [S, T] = ALIGNED(Z, C, TARGET_VIEW) 使用 TARGET_VIEW 作为基准视图，
%   调用 DSPFP 学习连续匹配关系，并默认使用 relaxedP 与锚图余弦
%   相似度构造 top-L 软对应矩阵，返回融合锚图 S 与实际用于融合的
%   加权匹配矩阵 T。
%
%   [S, T] = ALIGNED(Z, C, TARGET_VIEW, OPTIONS) 支持字段：
%   - alignmentMode : 'softTopL'（默认）或 'hardWeighted'。
%   - topL          : softTopL 中每个非基准锚点保留的基准锚点数，默认 3。
%
%   [S, T, INFO] = ALIGNED(...) 额外返回每个视图对齐过程的目标函数轨迹。
%   INFO.totalMaxObjectiveTrace 为补充材料 Eq.(2) 的跨视图汇总最大化目标，
%   可用于绘制收敛曲线。
%
%   输入参数：
%   Z           : cell 数组，每个单元为 m_v*n 的锚图矩阵。
%   C           : 对齐结构项权重，对应论文中的 lambda。
%   TARGET_VIEW : 基准视图编号。
%
%   输出参数：
%   S    : 融合后的锚图矩阵。
%   T    : 每个视图到基准视图的加权匹配矩阵 cell。
%   INFO : 对齐阶段诊断信息与目标函数轨迹。
%
%   注意事项：
%   1. 锚图列相似度在当前代码方向下等价于锚图行向量相似度，即每个
%      锚点对全部样本的关系向量之间的余弦相似度。
%   2. softTopL 使用 DSPFP 的 relaxedP，避免逐列 argmax 硬化丢弃
%      次优软对应信息；hardWeighted 保留旧式硬匹配后相似度加权路径。
%   3. 对所有未覆盖的基准锚点都会补充最相似的非基准锚点，不再只在
%      非基准锚点数少于基准锚点数时补边。
%   4. 每个非基准视图对齐后会重新执行列归一化，保证样本到锚点的关
%      系仍满足非负且列和为 1。

validateattributes(Z, {'cell'}, {'vector', 'nonempty'}, mfilename, 'Z', 1);
validateattributes(c, {'double', 'single'}, {'scalar', 'real', 'finite'}, mfilename, 'c', 2);
validateattributes(target_view, {'double', 'single'}, ...
    {'scalar', 'integer', 'positive', '<=', numel(Z)}, mfilename, 'target_view', 3);
if nargin < 4
    options = struct();
end
options = fill_alignment_options(options);

numview = length(Z);
S = Z{target_view};
T = cell(numview, 1);
T{target_view} = eye(size(S, 1));
pairInfo = cell(numview, 1);
maxTraceList = cell(numview, 1);
lossTraceList = cell(numview, 1);

S1 = Z{target_view} * Z{target_view}';
for nv = 1:numview
    if nv ~= target_view
        K = Z{target_view} * Z{nv}';
        S2 = Z{nv} * Z{nv}';
        [hardMatch, pairInfo{nv}] = DSPFP(S1, S2, K, c);
        similarityMatrix = compute_anchor_graph_similarity(Z{target_view}, Z{nv}, K);
        [T{nv}, alignedGraph, weightedInfo] = build_weighted_alignment( ...
            Z{target_view}, Z{nv}, hardMatch, pairInfo{nv}.relaxedP, ...
            similarityMatrix, S1, S2, K, c, options);
        pairInfo{nv}.hardMatchMatrix = hardMatch;
        pairInfo{nv}.weightedAlignment = weightedInfo;
        maxTraceList{nv} = pairInfo{nv}.maxObjectiveTrace(:);
        lossTraceList{nv} = pairInfo{nv}.lossObjectiveTrace(:);
        S = S + alignedGraph;
    end
end
S = S / numview;
S = normalize_anchor_graph_columns(S);
assert_valid_anchor_graph(S, '融合锚图 S');

info = struct();
info.targetView = target_view;
info.lambda = c;
info.alignmentMethod = weighted_method_name(options.alignmentMode);
info.alignmentMode = options.alignmentMode;
info.topL = options.topL;
info.weightDescription = ['由 DSPFP 产生连续匹配矩阵，并结合锚图列余弦相似度' ...
    '构造对齐权重；hardWeighted 模式用于兼容旧式硬匹配路径。'];
info.fusionNormalization = 'ColumnSimplexAfterEachAlignedViewAndFinalFusion';
info.pairInfo = pairInfo;
info.maxObjectiveTraceByView = maxTraceList;
info.lossObjectiveTraceByView = lossTraceList;
info.totalMaxObjectiveTrace = aggregate_trace(maxTraceList);
info.totalLossObjectiveTrace = aggregate_trace(lossTraceList);
info.objectiveName = 'SupplementEq2AlignmentMaxObjective';
info.lossName = 'SupplementEq1AlignmentLoss';
end

function options = fill_alignment_options(options)
defaultOptions = struct();
defaultOptions.alignmentMode = 'softTopL';
defaultOptions.topL = 3;

fieldNames = fieldnames(defaultOptions);
for i = 1:numel(fieldNames)
    name = fieldNames{i};
    if ~isfield(options, name) || isempty(options.(name))
        options.(name) = defaultOptions.(name);
    end
end

if isstring(options.alignmentMode)
    options.alignmentMode = char(options.alignmentMode);
end
validateattributes(options.alignmentMode, {'char'}, {'row', 'nonempty'}, mfilename, 'options.alignmentMode');
options.alignmentMode = lower(strtrim(options.alignmentMode));
if ~ismember(options.alignmentMode, {'softtopl', 'hardweighted'})
    error('aligned:InvalidAlignmentMode', ...
        'alignmentMode 必须为 softTopL 或 hardWeighted。');
end
validateattributes(options.topL, {'double', 'single'}, ...
    {'scalar', 'integer', 'positive', 'finite'}, mfilename, 'options.topL');
options.topL = double(options.topL);
end

function similarityMatrix = compute_anchor_graph_similarity(baseGraph, viewGraph, K)
%COMPUTE_ANCHOR_GRAPH_SIMILARITY 计算锚图行向量间的余弦相似度。
%   K 为调用方已计算的 baseGraph * viewGraph'，避免重复矩阵乘法。
baseNorm = sqrt(sum(baseGraph.^2, 2));
viewNorm = sqrt(sum(viewGraph.^2, 2));
denom = bsxfun(@times, baseNorm, viewNorm');
denom = max(denom, eps(class(baseGraph)));
similarityMatrix = K ./ denom;
similarityMatrix(~isfinite(similarityMatrix)) = 0;
similarityMatrix = max(min(real(similarityMatrix), 1), -1);
end

function [weightMatrix, alignedGraph, weightedInfo] = build_weighted_alignment( ...
    baseGraph, viewGraph, hardMatch, relaxedMatch, similarityMatrix, ...
    baseStructure, viewStructure, K, c, options)
baseAnchorCount = size(baseGraph, 1);
viewAnchorCount = size(viewGraph, 1);
if ~isequal(size(hardMatch), [baseAnchorCount, viewAnchorCount])
    error('aligned:MatchSizeMismatch', 'hardMatch 的尺寸与锚点数量不一致。');
end
if ~isequal(size(similarityMatrix), [baseAnchorCount, viewAnchorCount])
    error('aligned:SimilaritySizeMismatch', 'similarityMatrix 的尺寸与锚点数量不一致。');
end
if ~isequal(size(relaxedMatch), [baseAnchorCount, viewAnchorCount])
    error('aligned:RelaxedMatchSizeMismatch', 'relaxedMatch 的尺寸与锚点数量不一致。');
end

positiveSimilarity = max(similarityMatrix, 0);
switch options.alignmentMode
    case 'softtopl'
        [edgeMask, rawWeight, normalizationMode] = build_soft_topl_edges( ...
            relaxedMatch, positiveSimilarity, options.topL);
    case 'hardweighted'
        edgeMask = hardMatch > 0;
        rawWeight = positiveSimilarity;
        normalizationMode = choose_hard_normalization(edgeMask, baseAnchorCount, viewAnchorCount);
    otherwise
        error('aligned:UnknownAlignmentMode', '未知对齐模式：%s。', options.alignmentMode);
end

[edgeMask, addedCoverageEdges, preCoverageEmptyBaseAnchors] = add_uncovered_base_edges( ...
    edgeMask, rawWeight, positiveSimilarity);
if addedCoverageEdges > 0 && strcmp(normalizationMode, 'manyToOneByBaseAnchor')
    normalizationMode = 'mixedByViewAnchor';
end
weightMatrix = normalize_alignment_weights(edgeMask, rawWeight, normalizationMode);
alignedGraph = weightMatrix * viewGraph;
alignedGraph = normalize_anchor_graph_columns(alignedGraph);
assert_valid_anchor_graph(alignedGraph, '单视图加权对齐锚图');

weightedInfo = struct();
weightedInfo.methodName = weighted_method_name(options.alignmentMode);
weightedInfo.alignmentMode = options.alignmentMode;
weightedInfo.topL = options.topL;
weightedInfo.normalizationMode = normalizationMode;
weightedInfo.preCoverageEmptyBaseAnchors = preCoverageEmptyBaseAnchors;
weightedInfo.addedCoverageEdges = addedCoverageEdges;
weightedInfo.edgeCount = nnz(edgeMask);
weightedInfo.emptyBaseAnchorsAfterCoverage = sum(sum(edgeMask, 2) == 0);
weightedInfo.minWeight = min(weightMatrix(:));
weightedInfo.maxWeight = max(weightMatrix(:));
weightedInfo.meanPositiveSimilarity = mean(positiveSimilarity(edgeMask));
weightedInfo.hardMaxObjective = alignment_max_objective(baseStructure, viewStructure, K, c, hardMatch);
weightedInfo.weightedMaxObjective = alignment_max_objective(baseStructure, viewStructure, K, c, weightMatrix);
weightedInfo.weightedLossObjective = alignment_loss_objective(baseStructure, viewStructure, K, c, weightMatrix);
weightedInfo.note = ['weightedMaxObjective 用于诊断相似度加权后的连续匹配矩阵，' ...
    '不替代 DSPFP 的硬匹配收敛轨迹。'];
end

function [edgeMask, rawWeight, normalizationMode] = build_soft_topl_edges( ...
    relaxedMatch, positiveSimilarity, topL)
rawWeight = max(real(relaxedMatch), 0) .* positiveSimilarity;
edgeMask = false(size(rawWeight));
baseAnchorCount = size(rawWeight, 1);
viewAnchorCount = size(rawWeight, 2);
topL = min(topL, baseAnchorCount);

for viewIndex = 1:viewAnchorCount
    columnWeight = rawWeight(:, viewIndex);
    if all(columnWeight <= eps(class(columnWeight))) || any(~isfinite(columnWeight))
        columnWeight = positiveSimilarity(:, viewIndex);
    end
    [~, order] = sort(columnWeight, 'descend');
    selectedBase = order(1:topL);
    edgeMask(selectedBase, viewIndex) = true;
    rawWeight(selectedBase, viewIndex) = max(columnWeight(selectedBase), 0);
end
normalizationMode = 'softTopLByViewAnchor';
end

function normalizationMode = choose_hard_normalization(edgeMask, baseAnchorCount, viewAnchorCount)
if viewAnchorCount < baseAnchorCount || any(sum(edgeMask, 1) > 1)
    normalizationMode = 'oneToManyByViewAnchor';
else
    normalizationMode = 'manyToOneByBaseAnchor';
end
end

function [edgeMask, addedCoverageEdges, preCoverageEmptyBaseAnchors] = add_uncovered_base_edges( ...
    edgeMask, rawWeight, positiveSimilarity)
uncoveredBase = find(sum(edgeMask, 2) == 0);
preCoverageEmptyBaseAnchors = numel(uncoveredBase);
addedCoverageEdges = 0;
for i = 1:numel(uncoveredBase)
    baseIndex = uncoveredBase(i);
    candidateWeight = rawWeight(baseIndex, :);
    if all(candidateWeight <= eps(class(candidateWeight))) || any(~isfinite(candidateWeight))
        candidateWeight = positiveSimilarity(baseIndex, :);
    end
    [~, bestViewAnchor] = max(candidateWeight);
    edgeMask(baseIndex, bestViewAnchor) = true;
    addedCoverageEdges = addedCoverageEdges + 1;
end
end

function weightMatrix = normalize_alignment_weights(edgeMask, rawWeight, normalizationMode)
weightMatrix = zeros(size(rawWeight), class(rawWeight));
switch normalizationMode
    case {'oneToManyByViewAnchor', 'mixedByViewAnchor', 'softTopLByViewAnchor'}
        for viewIndex = 1:size(edgeMask, 2)
            baseSet = find(edgeMask(:, viewIndex));
            if isempty(baseSet)
                continue;
            end
            weights = rawWeight(baseSet, viewIndex);
            weights = normalize_edge_weights(weights);
            weightMatrix(baseSet, viewIndex) = weights;
        end
    case 'manyToOneByBaseAnchor'
        for baseIndex = 1:size(edgeMask, 1)
            viewSet = find(edgeMask(baseIndex, :));
            if isempty(viewSet)
                continue;
            end
            weights = rawWeight(baseIndex, viewSet);
            weights = normalize_edge_weights(weights);
            weightMatrix(baseIndex, viewSet) = weights;
        end
    otherwise
        error('aligned:UnknownNormalizationMode', '未知加权归一化模式：%s。', normalizationMode);
end
end

function methodName = weighted_method_name(alignmentMode)
switch lower(alignmentMode)
    case 'softtopl'
        methodName = 'RelaxedPFPA_CosineSoftTopL';
    case 'hardweighted'
        methodName = 'SimilarityWeightedAnchorGraphColumns';
    otherwise
        methodName = 'UnknownAlignmentMode';
end
end

function weights = normalize_edge_weights(weights)
weights = real(weights(:));
weightSum = sum(weights);
if weightSum <= eps(class(weights)) || any(~isfinite(weights))
    weights = ones(size(weights), class(weights)) / numel(weights);
else
    weights = weights / weightSum;
end
end

function graph = normalize_anchor_graph_columns(graph)
graph = max(real(graph), 0);
columnSum = sum(graph, 1);
invalidColumns = columnSum <= eps(class(graph)) | ~isfinite(columnSum);
if any(invalidColumns)
    graph(:, invalidColumns) = 1 / size(graph, 1);
    columnSum = sum(graph, 1);
end
graph = bsxfun(@rdivide, graph, max(columnSum, eps(class(graph))));
end

function assert_valid_anchor_graph(graph, graphName)
if any(~isfinite(graph(:)))
    error('aligned:InvalidAlignedGraph', '%s 出现 NaN 或 Inf。', graphName);
end
if min(graph(:)) < -1e-10
    error('aligned:NegativeAlignedGraph', '%s 存在明显负值。', graphName);
end
columnError = max(abs(sum(graph, 1) - 1));
if columnError > 1e-8
    error('aligned:InvalidAlignedGraphSum', '%s 的列和不为 1。', graphName);
end
end

function value = alignment_max_objective(A1, A2, K, c, P)
featureTerm = sum(sum(K .* P));
structureTerm = trace(A1 * P * A2 * P');
value = featureTerm + c * structureTerm;
end

function value = alignment_loss_objective(A1, A2, K, c, P)
PAPt = P * A2 * P';
featureLoss = trace(A1) - 2 * sum(sum(K .* P)) + trace(PAPt);
structureResidual = A1 - PAPt;
structureLoss = sum(sum(structureResidual .^ 2));
value = featureLoss + c * structureLoss;
end

function totalTrace = aggregate_trace(traceList)
validMask = cellfun(@(x) ~isempty(x), traceList);
if ~any(validMask)
    totalTrace = [];
    return;
end

validTraces = traceList(validMask);
maxLen = max(cellfun(@numel, validTraces));
totalTrace = zeros(maxLen, 1);
for i = 1:numel(validTraces)
    traceVec = validTraces{i}(:);
    paddedTrace = zeros(maxLen, 1);
    paddedTrace(1:numel(traceVec)) = traceVec;
    if numel(traceVec) < maxLen
        paddedTrace(numel(traceVec) + 1:end) = traceVec(end);
    end
    totalTrace = totalTrace + paddedTrace;
end
end
