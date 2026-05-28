function tests = test_biclr_small
%TEST_BICLR_SMALL BIC-LR 锚点选择与评价接口的最小单元测试。
tests = functiontests(localfunctions);
end

function testNeighborBICLRBasic(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

rng(1, 'twister');
X = [randn(30, 2) * 0.15 + [-2, -2]; ...
    randn(30, 2) * 0.15 + [2, 2]; ...
    randn(30, 2) * 0.15 + [-2, 2]];
Y = [ones(30, 1); 2 * ones(30, 1); 3 * ones(30, 1)];

options = struct('lambdaBIC', 1, 'minNodeSize', 8, 'tauSplit', 0, ...
    'epsVar', 1e-8, 'maxAnchors', 12, 'verbose', false, 'randomSeed', 1);
[res, ~, label_neighbor, object, theta, class, info] = Neighbor_BICLR(X, Y, options);

verifyGreaterThanOrEqual(testCase, class, 3, 'BIC-LR 至少应产生 3 个锚点。');
verifyEqual(testCase, numel(unique(label_neighbor)), class, '标签类别数与锚点数不一致。');
verifyEqual(testCase, size(theta, 1), class, '锚点中心数量与 class 不一致。');
verifyEqual(testCase, numel(object), class, 'object 长度与锚点数不一致。');
verifyGreaterThanOrEqual(testCase, res(1), 0.5, '该合成数据上的 ACC 不应过低。');
verifyEqual(testCase, sum(object), info.totalSSE, 'AbsTol', 1e-8, '总 SSE 记录不一致。');
end

function testMyNMIACCwithmeanOptionalOptions(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

U = eye(6);
Y = [1; 1; 2; 2; 3; 3];
evalOptions = struct('numRuns', 2, 'kmeansReplicates', 1, 'useParallel', false, 'baseSeed', 5);
[meanMetric, stdMetric, evalInfo] = myNMIACCwithmean(U, Y, 3, evalOptions);

verifySize(testCase, meanMetric, [1, 8]);
verifySize(testCase, stdMetric, [1, 8]);
verifyGreaterThanOrEqual(testCase, meanMetric(1), 0);
verifyLessThanOrEqual(testCase, meanMetric(1), 1);
verifyEqual(testCase, evalInfo.summaryMode, 'mean');
verifySize(testCase, evalInfo.allMetrics, [2, 8]);
verifySize(testCase, evalInfo.minMetrics, [1, 8]);
verifySize(testCase, evalInfo.maxMetrics, [1, 8]);
verifyLessThanOrEqual(testCase, evalInfo.minMetrics(1), meanMetric(1));
verifyGreaterThanOrEqual(testCase, evalInfo.maxMetrics(1), meanMetric(1));
end

function testMyNMIACCwithmeanBestACCMode(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

U = eye(6);
Y = [1; 1; 2; 2; 3; 3];
evalOptions = struct('numRuns', 3, 'kmeansReplicates', 1, ...
    'useParallel', false, 'baseSeed', 5, 'summaryMode', 'bestACC');
[bestMetric, stdMetric, evalInfo] = myNMIACCwithmean(U, Y, 3, evalOptions);

verifySize(testCase, bestMetric, [1, 8]);
verifySize(testCase, stdMetric, [1, 8]);
verifyEqual(testCase, evalInfo.summaryMode, 'bestacc');
verifyEqual(testCase, bestMetric, evalInfo.bestRunMetrics, 'AbsTol', 1e-12);
verifyEqual(testCase, bestMetric(1), max(evalInfo.allMetrics(:, 1)), 'AbsTol', 1e-12);
end

function testBICLRLogLikelihoodUsesFullResidual(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

n = 12;
d = 3;
W = 4.5;
epsVar = 1e-3;
sigmaSq = W / (n * d) + epsVar;
expectedLogL0 = -(n * d / 2) * log(2 * pi * sigmaSq) - W / (2 * sigmaSq);
actualLogL0 = biclr_loglik_single(n, d, W, epsVar);
verifyEqual(testCase, actualLogL0, expectedLogL0, 'AbsTol', 1e-12);

n1 = 5;
n2 = 7;
W1 = 1.8;
W2 = 2.7;
nTotal = n1 + n2;
sigma12Sq = (W1 + W2) / (nTotal * d) + epsVar;
expectedLogL1 = n1 * log(n1 / nTotal) + n2 * log(n2 / nTotal) ...
    - (nTotal * d / 2) * log(2 * pi * sigma12Sq) ...
    - (W1 + W2) / (2 * sigma12Sq);
actualLogL1 = biclr_loglik_double(n1, n2, d, W1, W2, epsVar);
verifyEqual(testCase, actualLogL1, expectedLogL1, 'AbsTol', 1e-12);
end

function testAutoMinNodeSize(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

rng(2, 'twister');
X = randn(64, 4);
options = struct('lambdaBIC', 1, 'minNodeSize', 1, 'autoMinNodeSize', true, ...
    'tauSplit', 0, 'epsVar', 1e-8, 'maxAnchors', 20, 'verbose', false, 'randomSeed', 1);
[~, ~, ~, ~, ~, info] = BIC_LR_HBNC(X, options);

expectedMinNodeSize = max([5, ceil(log2(size(X, 1))), ceil(sqrt(size(X, 1)) / 2)]);
verifyEqual(testCase, info.options.minNodeSize, expectedMinNodeSize);
verifyEqual(testCase, info.options.minNodeSizeMode, 'autoSqrtLog');
end

function testAlgoQPEmbeddingTruncatedToClusterCount(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

rng(3, 'twister');
X = cell(2, 1);
Y = repelem((1:3)', 12);
X{1} = [randn(12, 4) + 2; randn(12, 4) - 2; randn(12, 4)];
X{2} = [randn(12, 3) + 1; randn(12, 3) - 1; ...
    bsxfun(@plus, randn(12, 3), [2, -2, 0])];
theta = cell(2, 1);
theta{1} = X{1}(1:6, :);
theta{2} = X{2}(1:5, :);

[U, ~, ~, ~, ~] = algo_qp(X, Y, theta, 1, 1, 1);
verifyEqual(testCase, size(U, 1), numel(Y));
verifyEqual(testCase, size(U, 2), numel(unique(Y)));
end

function testAlignedSimilarityWeightedColumns(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

Zbase = [0.80 0.75 0.10 0.10 0.20; ...
    0.15 0.20 0.80 0.75 0.20; ...
    0.05 0.05 0.10 0.15 0.60];
Zview = [0.90 0.85 0.05 0.10 0.25; ...
    0.10 0.15 0.95 0.90 0.75];
verifyEqual(testCase, sum(Zbase, 1), ones(1, size(Zbase, 2)), 'AbsTol', 1e-12);
verifyEqual(testCase, sum(Zview, 1), ones(1, size(Zview, 2)), 'AbsTol', 1e-12);

[Sfused, T, info] = aligned({Zbase, Zview}, 10, 1);

verifySize(testCase, Sfused, size(Zbase));
verifySize(testCase, T{2}, [size(Zbase, 1), size(Zview, 1)]);
verifyTrue(testCase, all(isfinite(Sfused(:))), '融合锚图不应出现 NaN 或 Inf。');
verifyGreaterThanOrEqual(testCase, min(Sfused(:)), -1e-12, '融合锚图不应出现明显负值。');
verifyEqual(testCase, sum(Sfused, 1), ones(1, size(Sfused, 2)), 'AbsTol', 1e-8, ...
    '融合锚图应保持样本列归一化。');
verifyEqual(testCase, info.alignmentMethod, 'RelaxedPFPA_CosineSoftTopL');
verifyEqual(testCase, info.pairInfo{2}.weightedAlignment.methodName, ...
    'RelaxedPFPA_CosineSoftTopL');
verifyEqual(testCase, info.pairInfo{2}.weightedAlignment.emptyBaseAnchorsAfterCoverage, 0, ...
    '软 top-L 对齐后应覆盖所有基准锚点。');
end

function testAlignedHardWeightedCompatibility(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

Zbase = [0.80 0.75 0.10 0.10 0.20; ...
    0.15 0.20 0.80 0.75 0.20; ...
    0.05 0.05 0.10 0.15 0.60];
Zview = [0.90 0.85 0.05 0.10 0.25; ...
    0.10 0.15 0.95 0.90 0.75];
options = struct('alignmentMode', 'hardWeighted');

[Sfused, T, info] = aligned({Zbase, Zview}, 10, 1, options);

verifySize(testCase, Sfused, size(Zbase));
verifySize(testCase, T{2}, [size(Zbase, 1), size(Zview, 1)]);
verifyEqual(testCase, sum(Sfused, 1), ones(1, size(Sfused, 2)), 'AbsTol', 1e-8);
verifyEqual(testCase, info.alignmentMethod, 'SimilarityWeightedAnchorGraphColumns');
verifyEqual(testCase, info.pairInfo{2}.weightedAlignment.methodName, ...
    'SimilarityWeightedAnchorGraphColumns');
verifyGreaterThan(testCase, info.pairInfo{2}.weightedAlignment.addedCoverageEdges, 0, ...
    '硬加权路径中非基准锚点更少时应为未覆盖基准锚点补充相似度边。');
end

function testAlignedCoverageWhenViewHasMoreAnchors(testCase)
rootDir = fileparts(fileparts(mfilename('fullpath')));
addpath(genpath(rootDir));

Zbase = [0.90 0.85 0.05 0.05 0.20 0.20; ...
    0.05 0.10 0.90 0.85 0.20 0.25; ...
    0.05 0.05 0.05 0.10 0.60 0.55];
Zview = [0.95 0.90 0.02 0.05 0.10 0.10; ...
    0.03 0.05 0.93 0.90 0.10 0.15; ...
    0.01 0.03 0.03 0.03 0.70 0.65; ...
    0.01 0.02 0.02 0.02 0.10 0.10];
verifyEqual(testCase, sum(Zbase, 1), ones(1, size(Zbase, 2)), 'AbsTol', 1e-12);
verifyEqual(testCase, sum(Zview, 1), ones(1, size(Zview, 2)), 'AbsTol', 1e-12);

[~, ~, info] = aligned({Zbase, Zview}, 10, 1, struct('alignmentMode', 'hardWeighted'));

coverageInfo = info.pairInfo{2}.weightedAlignment;
verifyEqual(testCase, coverageInfo.emptyBaseAnchorsAfterCoverage, 0, ...
    '即使非基准锚点不少于基准锚点，也必须覆盖每个基准锚点。');
verifyGreaterThanOrEqual(testCase, coverageInfo.addedCoverageEdges, 0);
end
