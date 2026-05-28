# 3AMVC-BIC 代码缺陷、方法改进与实验验证综合分析报告

> 基于仓库 `https://github.com/hxz1003/3AMVC-BIC/tree/main/3AMVC-main`  
> 结合《代码缺陷分析与超参数调整.md》《异构锚点数对齐分析.md》《任务完成要求.md》三份文档  
> 审查重点文件：`algo_qp.m`、`aligned.m`、`DSPFP.m`、`biclr/biclr_loglik_*.m`、`run_biclr_grid_search.m`

---

## 一、总体结论（最重要的 8 条）

1. **代码本身存在三处 P0 级正确性缺陷，必须优先修复，方法改进其次。** 这三处是：（1）数据与锚点标准化不一致；（2）非正交分支 Z 更新使用了错误的正交闭式；（3）BIC 对数似然在加入 epsVar 后仍使用了 MLE 简化残差项，导致公式在数值保护条件下失效。修复前的实验结果只能代表"当前实现的行为"，不代表所提方法的理论正确结果。

2. **对齐模块的补边逻辑与方法说明存在明显不一致。** `aligned.m` 仅在 `viewAnchorCount < baseAnchorCount` 时才为未覆盖的基准锚点补边；当非基准视图锚点数 ≥ 基准视图锚点数时，未覆盖的基准锚点不会被补边。这直接违反了方法文档第 7.3 节"对所有未覆盖基准锚点统一补边"的承诺，属于 P0 级代码-说明不一致。

3. **`algo_qp.m` 的 SVD 步骤未显式截断到前 c 个奇异向量。** 当前代码 `[UU,~,~]=svd(Z','econ')` 返回完整的经济型 SVD，没有截取前 `min(c, rank(S))` 列，导致嵌入维度超出理论预期，进而影响后续 KMeans 的稳定性。

4. **DSPFP.m 的最大绝对值缩放破坏了松弛矩阵的概率解释，hardening 则丢弃了 PFPA 迭代的连续信息。** `relaxedP` 已存于 `info.relaxedP`，但最终 P 仍由逐列 argmax 硬化得到，本质上把 PFPA 的连续优化信息全部丢弃。这是当前最值得改进的对齐细节，改动量极小，却能直接缓解异构锚点数下多对一的信息压缩。

5. **超参数网格搜索缺少全局随机种子固定，结果不能保证一键复现。** 代码中仅对锚点选择模块传入 `anchorOptions.randomSeed=1`，但 KMeans 重复的 MATLAB 内置随机状态未被全局 `rng(seed)` 固定；结果文件也未保存 git commit hash 和完整配置快照，导致不同时间运行的结果可能不一致。

6. **当前对齐最终统一到基准视图的 $m_b$ 维空间，基准视图 bottleneck 客观存在。** 软匹配（relaxed P + cosine + top-L）只能缓解，不能消除这一压缩；如需根本解决，需要共识锚图或公共子空间，但代价是重构论文主线，应列为未来工作。

7. **四个超参数去网格化的合理路线是：λ 归一化后固定、nmin 数据规模自适应、λBIC 主方法固定为 1、β 暂保留但用目标熵校准。** 在此之前必须先修代码正确性，否则"自适应参数"的性能表现建立在有缺陷的实现上，缺乏说服力。

8. **mixed report 口径不满足严格单变量消融要求，论文必须补一版同口径消融实验。** 当前 A0-best 使用 refined 最优参数，A1–A4 使用当前均值结果，参数和评价口径不统一；Caltech256 为 partial 结果（240/256 行），不能与其他数据集放入同一主表。

---

## 二、代码修改优先级总表

| # | 优先级 | 问题类型 | 文件 / 函数 | 当前问题 | 为什么是问题 | 数学/算法原理 | 具体改法（思路） | 影响已有结果 | 需重跑实验 | 验证方式 | 写入论文主方法 | 仅未来工作 |
|---|--------|----------|-------------|----------|--------------|---------------|-----------------|-------------|-----------|----------|----------------|------------|
| 1 | **P0** | 代码正确性 | `algo_qp.m` 初始化循环 | `X{i}` 做了 `mapstd` 标准化，但 `A{i}=theta{i}'` 未用同一 `ps` 参数同步变换 | $X \approx AZ$ 要求 $X$、$A$ 在同一特征空间；$A$ 在原始空间而 $X$ 在标准化空间会破坏初始化、重构目标和梯度方向 | $X = AZ$ 成立的前提是两侧在同一度量空间；否则 $\|X-AZ\|_F^2$ 测量的是跨空间的范数，无统计意义 | 先对 `X{i}'` 调用 `mapstd` 得到 `[Xstd, ps]`，再用 `mapstd('apply', theta{i}', ps)` 得到标准化后的锚点，以此初始化 `A{i}` | **是，显著** | 是 | 修复后对比相同参数下目标函数收敛曲线与聚类指标变化 | 是（必须修复才能称结果有效） | 否 |
| 2 | **P0** | 代码正确性 | `algo_qp.m` Z 更新循环 | 无论 A 是否正交，Z 更新均用 `M=(A'X)/(1+β)` 后投影单纯形，非正交分支误用了正交闭式 | 当 $A^\top A \neq I$ 时，$\arg\min_Z \|X - AZ\|_F^2 + \beta\|Z\|_F^2$ 的解为 $(A^\top A + \beta I)Z = A^\top X$，不是 $Z \propto A^\top X / (1+\beta)$ | 正交情形：$A^\top A = I \Rightarrow Z^* = A^\top X / (1+\beta)$（再投影单纯形）；非正交情形：需解带正则的最小二乘 $(A^\top A+\beta I)z_j = A^\top x_j$，再投影单纯形 | 在 Z 更新前加分支：`if norm(A'*A - eye(size(A,2)),'fro') < tol` 用闭式；否则对每个样本解 $(A^\top A+\beta I)z=A^\top x$（可用 Cholesky 分解，每轮复用同一矩阵） | **是，显著** | 是 | 对人工生成的非正交 A，验证修复前后目标函数单调下降 | 是 | 否 |
| 3 | **P0** | 代码正确性 | `biclr_loglik_single.m` / `biclr_loglik_double.m` | `sigma0Sq = W0/(nC*d) + epsVar` 后仍用 `-(nC*d/2)*(log(2π*σ²)+1)`，即错误地保留了 MLE 简化形式 `-W/(2σ²) = -nC*d/2` | 当 epsVar > 0 时，$\hat\sigma^2 = W/(nd) + \varepsilon \neq W/(nd)$，故 $-W/(2\hat\sigma^2) \neq -nd/2$，简化不成立，BIC 分裂得分系统性偏移 | MLE 对数似然：$\log L = -\frac{nd}{2}\log(2\pi\hat\sigma^2) - \frac{W}{2\hat\sigma^2}$；只有当 $\hat\sigma^2 = W/(nd)$（精确 MLE）时后项才等于 $-nd/2$；加了 epsVar 则必须保留完整残差项 | 将 `logL0 = -(nC.*d./2).*(log(2*pi.*sigma0Sq)+1)` 改为 `logL0 = -(nC.*d./2).*log(2*pi.*sigma0Sq) - W0./(2.*sigma0Sq)`；双簇版本同理 | **是，影响锚点数选择** | 是 | 在 epsVar>0 时手动验证 $\log L = -nd/2\cdot\log(2\pi\sigma^2) - W/(2\sigma^2)$ 是否等于代码输出 | 是 | 否 |
| 4 | **P0** | 代码正确性 | `aligned.m` → `build_weighted_alignment` | 覆盖补边逻辑 `if viewAnchorCount < baseAnchorCount` 仅在非基准视图锚点数严格少于基准时触发，锚点数 ≥ 基准时未覆盖的基准锚点不补边 | 方法文档第 7.3 节明确："对所有未覆盖的基准锚点补充最相似的非基准锚点"，不附加锚点数大小条件；实现与说明不符会导致部分基准锚点在融合时恒为零列 | 对任何 $m_b, m_i$ 组合，若基准锚点 $p$ 的所有 edgeMask(p,:) 均为 0，则 $[T_i Z_i]_p = 0$，该列在融合后归一化填充均匀值，严重损失该锚点的信息 | 将 `if viewAnchorCount < baseAnchorCount` 条件去除，改为在 edgeMask 构造完成后，对所有 `sum(edgeMask,2)==0` 的基准锚点统一执行最大相似度补边，无论锚点数大小关系 | **是** | 是 | 构造 $m_i \geq m_b$ 但存在未覆盖基准锚点的单元测试，验证修复前后 coverage 率 | 是 | 否 |
| 5 | **P0** | 代码正确性 | `algo_qp.m` 最终 SVD | `[UU,~,~]=svd(Z','econ')` 未截断到前 c 个奇异向量 | 方法说明第 8.2 节要求取前 $r=\min(c, \text{rank}(S))$ 个左奇异向量；完整经济型 SVD 的嵌入维度可超过 $c$，导致 KMeans 输入空间维度随锚点数而变 | 谱嵌入：$U_c \in \mathbb R^{n\times c}$ 对应最大 $c$ 个奇异值；保留更多分量只引入噪声方向，并使 KMeans 的欧氏距离失去低维聚类假设 | 在 `svd` 后加 `r = min(numClusters, size(UU,2)); UU = UU(:,1:r);`，同时加 `c < m_b` 的保护断言（若 $c > m_b$，则嵌入维度至多为 $m_b$） | **是** | 是 | 在 $c < m_b$ 和 $c > m_b$ 两种情况下对比修复前后嵌入矩阵秩和 KMeans 结果 | 是 | 否 |
| 6 | **P1** | 工程稳定性 | `run_biclr_grid_search.m` | 未在函数入口做全局 `rng(seed)` 固定，KMeans 重复的随机状态不受控；结果文件不保存 git commit hash 和完整配置快照 | 不同运行时间产生不同随机状态，`numRuns=8/kmeansReplicates=3` 的组合不能保证跨机器或跨时间复现；无法追溯哪个 commit 产生哪个结果 | 可复现性要求：固定 `rng(baseSeed+runIdx,'twister')` 后，相同参数应产生确定性 ACC/NMI | 在函数顶部加 `rng(config.globalSeed, 'twister')`；结果结构体中增加 `commitHash`（`!git rev-parse HEAD` 输出）、`matlabVersion`、完整 `config` 快照和时间戳字段 | 否（仅影响复现性） | 否（仅补录元数据） | 同一参数跑两次，验证 ACC 完全一致 | 否（工程问题） | 否 |
| 7 | **P1** | 工程稳定性 | `run_biclr_grid_search.m` | `lambda` 只影响 `aligned.m` 阶段，但当前每个 lambda 都重跑全部 `algo_qp`（包括锚图学习），浪费大量计算 | 锚图 $Z_i$ 与 $\lambda$ 无关（$\lambda$ 只进入对齐步骤）；重跑 `algo_qp` 等于对同一 `(beta, lambdaBIC, minNodeSize)` 下的结果做了 $|\text{lambdaList}|$ 倍无效重复 | `algo_qp` 输出 $\{Z_i\}$，再传入 `aligned(Z, lambda, target)` 中使用 $\lambda$；因此可先固定 `beta` 跑出 $\{Z_i\}$，再在 $\lambda$ 上遍历 | 拆分网格为两层：外层 `(beta, lambdaBIC, minNodeSize)` → 学习并缓存 $\{Z_i\}$；内层 `lambda` → 复用缓存，只重跑 `aligned` | 否 | 否 | 对比重构与分层跑法的 ACC，确认结果完全一致 | 否 | 否 |
| 8 | **P1** | 工程稳定性 | 结果文件 / `build_biclr_refined_config.m` | 部分 refined 配置文件的参数范围与最终结果文件中最优参数不匹配（如 Reuters 的 beta、lambdaBIC）；Caltech256 为 partial 结果但未在结果文件中标注 | 配置与结果不一致意味着仓库当前状态不能一键复现实验表；Caltech256 partial 结果混入主表会引起审稿人质疑 | 严格复现要求所有实验参数与结果文件均来自同一次运行 | 为每个结果文件增加 `configSnapshot` 字段；Caltech256 结果加 `isPartial=true` 标记；提供 `reproduce_table.m` 脚本 | 否 | 建议重跑 | 运行 `reproduce_table.m` 后验证主表数值与文件一致 | 否 | 否 |
| 9 | **P1** | 工程稳定性 | `aligned.m` / `DSPFP.m` | `DSPFP.m` 每次迭代做 `X = X / max(abs(X))` 缩放，破坏双随机投影的概率归一化含义；`gm_dsn` 的近似投影使结果依赖 30 次迭代的精度 | 双随机矩阵归一化要求列和与行和均为特定常数；按最大绝对值缩放会使矩阵元素的相对大小失真，后续 argmax 对应的锚点可能因此改变 | 双随机归一化应保持 $\sum_j P_{ij}=1/n_2$ 或 Sinkhorn-type 归一化，而不是按范数缩放 | 去掉 `X = X / scaleValue` 这一步（已有 `gm_dsn` 负责投影），或记录缩放前后目标函数值以诊断其影响 | 可能影响对齐结果 | 建议验证 | 比较有无缩放步骤时 `finalHardMaxObjective` 的差异 | 是（修复后需重新描述 DSPFP 流程） | 否 |
| 10 | **P1** | 工程稳定性 | `myNMIACCwithmean.m` | `summaryMode='bestACC'` 口径下只取最佳单次，奖励随机 KMeans 的好运气；当前结果文件同时保存 upper（mean+std）和 mean，但论文需明确口径 | 若以 bestACC 作为主表数字，审稿人会质疑是否只是随机运气；mean±std 更稳健 | 无监督聚类报告规范：主表用 mean±std，仅用 best-run 作为参考上界 | 在主结果表中统一用 mean±std；bestACC 只附于补充表格；增加一列"参数固定下的无监督评分"作为鲁棒性参考 | 不影响代码逻辑 | 建议补充 | 对比 mean±std 主表与 bestACC 上界的差距 | 是（论文表述） | 否 |
| 11 | **P2** | 方法改进 | `DSPFP.m` + `aligned.m` | hardening 丢弃 relaxed P 的连续对应信息；当前 `info.relaxedP` 存在但未被 `aligned.m` 利用 | relaxed P 包含每个非基准锚点对所有基准锚点的连续匹配强度，argmax 硬化后只保留一条边；top-L soft mapping 可在不增加网格参数的前提下保留更多结构信息 | soft mapping：$W_{pq} = \max(P^{relax}_{pq},0)\cdot\max(R_{pq},0)$；top-L 稀疏化后列归一化；计算量 $O(L \cdot \text{nnz}(Z_i))$，关于 $n$ 仍线性 | `aligned.m` 中增加 `alignmentMode` 参数；`softTopL` 模式从 `pairInfo{nv}.relaxedP` 和 `similarityMatrix` 构造稀疏 $T_i$；$L=3$ 固定，不进网格 | 可能提升性能 | 是 | 消融：hardMatch vs hardMatch+cosine vs softTopL，固定其他所有参数 | 是（可作为方法改进贡献） | 否 |
| 12 | **P2** | 方法改进 | `BIC_LR_HBNC.m` / `run_biclr_grid_search.m` | λBIC 仍作为网格搜索参数，标准 BIC 理论要求系数为 1 | 方法名强调 BIC，但 λBIC 跨度从 0.35 到 5，说明当前实现并非真正意义上的 BIC，而是"带超参数的 BIC"；审稿人会追问 | 标准 BIC 惩罚项 $\lambda_{BIC}(d+1)\log n_C$ 中 $\lambda_{BIC}=1$；其他值等价于 EBIC 或不同先验强度 | 主方法固定 `lambdaBIC=1`；仅在补充实验中比较 grid vs fixed-1；论文中明确写"使用标准 BIC 惩罚（λ=1）" | 可能变化锚点数，从而影响指标 | 是 | 对比 λBIC=1 固定与最优 grid 的 ACC，若差距 < 1-2%，则固定方案可行 | 是 | 否 |
| 13 | **P2** | 方法改进 | `BIC_LR_HBNC.m` | minNodeSize 仍做大范围网格搜索，但其实质是工程稳定性约束，应与数据规模绑定 | minNodeSize 网格从 16 到 120，与数据集大小强相关；手动搜索削弱"自动锚点选择"的叙事 | 合理设置：$n_{min} = \max(\lceil \log n \rceil, \lceil \rho n/c \rceil, d_{eff}+1)$；若不想依赖 $c$，可用 $\max(\lceil \log n \rceil, \lceil \sqrt{n}/2 \rceil)$ | 在 `BIC_LR_HBNC.m` 的默认 options 中增加 `autoMinNodeSize=true` 分支，按公式计算；保留手动覆盖接口 | 可能变化锚点数 | 是 | 对比自适应 nmin 与最优 grid nmin 的 ACC 差距 | 是 | 否 |
| 14 | **P2** | 方法改进 | `run_biclr_grid_search.m` / `algo_qp.m` | λ 仍做大网格搜索（300 到 1e5），但已有 refined config 注释认为 λ 对 ACC 影响相对较弱 | λ 控制对齐结构项权重；若对 K、Gb、Gi 归一化后固定 λ=1，可消去一个网格维度 | 自适应 λ：令 $\lambda = \|K\|_F / (2\|G_b P_0 G_i\|_F + \varepsilon)$，使特征项与结构项梯度量级平衡；或直接对 K、Gb、Gi 统一归一化后固定 λ=1 | 在 `DSPFP.m` 入口增加归一化开关；在 `run_biclr_grid_search.m` 中将 λ 从主网格移至固定默认值 | 可能轻微影响 | 是（验证性） | 对比 λ 自适应 vs 最优 grid λ 的 ACC | 是 | 否 |
| 15 | **P2** | 方法改进 | `algo_qp.m` 等权融合 | 等权融合无法利用视图级 BIC 证据差异 | 结果文件显示不同视图的 unitBICEvidence 差异大；等权融合让弱视图与强视图同权，引入不必要噪声 | 建议：视图权重 $w_v \propto q_v$（单位 BIC 证据），归一化后 $\sum_v w_v = 1$；这仍在 $O(Vnm)$ 复杂度内 | 在 `aligned.m` 中传入 `viewWeights` 向量；融合改为 `S = sum(w_v * Z_v_aligned)` | 可能提升性能 | 是 | 消融：等权 vs BIC 证据加权 | 是（可作为贡献） | 否 |
| 16 | **P3** | 方法改进 | `aligned.m` | 当前对齐只通过基准视图坐标系，存在 $m_b$ bottleneck | 公共子空间或共识锚图可避免此 bottleneck，但需要重构优化目标 | FGW/GW 型传输；共识锚图迭代联合优化 | 作为未来工作，不修改现有主流程 | — | — | 未来工作对比实验 | 否 | **是** |
| 17 | **P3** | 方法改进 | `aligned.m` | OT/UOT 可在数学上给出更完整的矩形软传输 | UOT 允许质量不守恒，适合锚点数差距大的场景 | Sinkhorn-type 迭代；UOT 加边缘松弛 ρ | 作为消融实验验证；不作为主方法 | — | — | B 类消融 | 否（仅消融） | 仅消融 |

---

## 三、P0 必须修复项详细说明

### P0-1：数据与锚点标准化不一致

**文件位置**：`algo_qp.m`，第 30–42 行初始化循环。

**当前实现**：
```matlab
A{i} = theta{i}';               % 锚点矩阵：原始空间，d × m_i
X{i} = mapstd(X{i}',0,1);       % 数据矩阵：标准化后，d × n
```

**问题本质**：`mapstd(X,0,1)` 对每个特征维度做零均值单位方差变换，变换参数（均值 μ、标准差 σ）由当前视图数据决定。变换后 $\tilde{X} = (X - \mu\mathbf{1}^\top) \cdot \text{diag}(\sigma)^{-1}$。但 `theta{i}` 是由 BIC-LR 在原始数据上产生的锚点，直接转置赋给 A 后没有经过同一 μ、σ 变换。

这导致约束 $X \approx AZ$ 在一个混合空间中度量：左侧 $X$ 是标准化空间中的向量，右侧 $A$ 的列向量是原始空间中的锚点。在迭代更新 A 的步骤中，由于 $X$ 已标准化，A 会从原始空间逐渐漂移，但初始化就已不在同一空间，导致初始目标函数值虚高，前几轮迭代行为异常。

**修复思路**：
- 对第 i 个视图，先调用 `[Xstd, ps] = mapstd(X{i}', 0, 1)` 得到标准化矩阵和参数 `ps`；
- 再用 `thetaStd = mapstd('apply', theta{i}', ps)` 把锚点投影到同一标准化空间；
- 以 `A{i} = thetaStd` 初始化。
- 这样 $X$ 和 $A$ 在同一空间，$\|X - AZ\|_F^2$ 的度量才有意义。

**影响**：初始 A 的数值范围、初始目标函数值、前几轮迭代轨迹、收敛结果均会改变。已有实验结果不再代表正确实现的性能。

---

### P0-2：非正交分支 Z 更新使用错误闭式

**文件位置**：`algo_qp.m`，Z 更新循环（约第 51–60 行）。

**当前实现**：
```matlab
M{a} = (A{a}'*X{a})/(1+beta);
% 随后对每列调用 EProjSimplex_new
```

A 更新分支中有正交 vs 非正交判断：
```matlab
if size(A{ia},1) < size(A{ia},2)
    A{ia} = X{ia}*Zi{ia}'*pinv(Zi{ia}*Zi{ia}');  % 非正交最小二乘
else
    [U,~,V] = svd(C,'econ'); A{ia} = U*V';         % 正交 Procrustes
end
```

但 Z 更新没有对应分支，对所有视图均使用 `(1+beta)` 归一化的梯度下降步，这隐含 $A^\top A = I$（正交）假设。

**数学原理**：
- 固定 A，对样本 $j$ 优化：$\min_{z_j \geq 0, \mathbf{1}^\top z_j=1} \|x_j - A z_j\|^2 + \beta \|z_j\|^2$
- 等价于：$\min_{z_j \in \Delta} (A^\top A + \beta I) z_j - 2 A^\top x_j$（单纯形约束二次规划）
- 当 $A^\top A = I$（正交）时，$A^\top A + \beta I = (1+\beta)I$，梯度方向为 $A^\top x_j / (1+\beta)$，单纯形投影闭式成立。
- 当 $A^\top A \neq I$（非正交，对应 `size(A,1)<size(A,2)` 分支），需解含 $A^\top A$ 的二次规划，不能直接用 $A^\top x/(1+\beta)$。

**修复思路**：
- 在 Z 更新前，判断 A 是否近似正交：`isOrthogonal = (norm(A'*A - eye(size(A,2)),'fro') < tol)`；
- 正交分支保留现有闭式单纯形投影；
- 非正交分支：预计算 $H = A^\top A + \beta I$（对所有样本共用，只算一次），用 Cholesky 分解 $H = LL^\top$，对每个样本 $j$ 解 $H z_j = A^\top x_j$（无约束最小二乘步），再投影单纯形（`EProjSimplex_new`）；或直接用 FISTA 做投影梯度下降。

**影响**：凡是数据维度 $d_v < m_v$（超定锚点数）的视图，Z 的更新方向均不正确；这在锚点数较多时普遍存在。

---

### P0-3：BIC 对数似然残差项错误（加入 epsVar 后的不一致）

**文件位置**：`biclr/biclr_loglik_single.m`（第 33–34 行），`biclr/biclr_loglik_double.m`（第 37–38 行）。

**当前实现**：
```matlab
sigma0Sq = W0 ./ (nC .* d) + epsVar;
logL0 = -(nC .* d ./ 2) .* (log(2 * pi .* sigma0Sq) + 1);
```

**问题本质**：完整球形高斯对数似然为：
$$\log L = -\frac{nd}{2}\log(2\pi\hat\sigma^2) - \frac{W}{2\hat\sigma^2}$$

仅当 $\hat\sigma^2 = W/(nd)$（精确 MLE）时，$-W/(2\hat\sigma^2) = -nd/2$，可以简化为：
$$\log L = -\frac{nd}{2}(\log(2\pi\hat\sigma^2) + 1)$$

但代码在 `sigma0Sq` 中加入了 `epsVar`，使得 $\hat\sigma^2 = W/(nd) + \varepsilon \neq W/(nd)$，此时：
$$-\frac{W}{2\hat\sigma^2} = -\frac{W}{2(W/(nd)+\varepsilon)} \neq -\frac{nd}{2}$$

当 `epsVar` 较大（如节点方差接近零时为了数值稳定而设较大 epsVar），两者差距显著，BIC 分裂得分系统性偏移，导致过分裂或欠分裂。

**修复思路**：将公式改为完整形式：
```
logL0 = -(nC.*d./2).*log(2*pi.*sigma0Sq) - W0./(2.*sigma0Sq);
```
双簇版本同理将 `(nC*d/2)*(log(...)+1)` 改为分两项计算。

---

### P0-4：aligned.m 补边条件遗漏

**文件位置**：`aligned.m` → `build_weighted_alignment`，第 83–92 行。

**当前实现**：
```matlab
if viewAnchorCount < baseAnchorCount
    uncoveredBase = find(sum(edgeMask, 2) == 0);
    for i = 1:numel(uncoveredBase)
        % 补边
    end
end
```

**问题本质**：当 $m_i \geq m_b$ 时，虽然 DSPFP 为每个非基准锚点做了硬匹配（列方向 argmax），理论上每个非基准锚点都会指向某个基准锚点，但由于多对一现象（多个非基准锚点可能都指向同一基准锚点），仍然可能存在某些基准锚点没有任何非基准锚点指向它（其 `sum(edgeMask(p,:))==0`）。此时 `edgeMask` 的第 p 行全零，`weightMatrix` 的第 p 行全零，`alignedGraph` 的第 p 行为零向量，该基准锚点在融合后被均匀填充，彻底丢失信息。

方法文档承诺"对所有未覆盖基准锚点统一补边"，代码实现只在 $m_i < m_b$ 时执行，两者不一致。

**修复思路**：将补边逻辑移到 edgeMask 构造完成后，无条件执行：
```
uncoveredBase = find(sum(edgeMask, 2) == 0);
对所有 uncoveredBase 中的 p：找到与第 p 个基准锚点相似度最高的非基准锚点，设 edgeMask(p, bestViewAnchor) = true
```
此操作与 $m_i$ 和 $m_b$ 的大小关系无关。

---

### P0-5：SVD 嵌入未截断到前 c 个奇异向量

**文件位置**：`algo_qp.m`，最后 `svd` 调用（约第 74 行）。

**当前实现**：
```matlab
[UU,~,~]=svd(Z','econ');
```

**问题本质**：`svd(Z','econ')` 返回 $\min(n, m_b)$ 个左奇异向量。当 $m_b > c$（锚点数超过聚类数，通常如此），UU 的列数为 $m_b$ 而非 $c$，嵌入维度超过理论预期。后续 KMeans 在高维空间聚类，Ball 效应（距离集中）加剧，稳定性下降。更严重的是，当不同数据集产生不同 $m_b$ 时，嵌入维度随之变化，使不同数据集间的实验缺乏可比性。

**修复思路**：
```
r = min(numClusters, size(UU_full, 2));
UU = UU_full(:, 1:r);
UU = bsxfun(@rdivide, UU, max(sqrt(sum(UU.^2,2)), eps));  % 行归一化
```
同时加保护：若 `numClusters > m_b`，发出警告（c > m_b 时 SVD rank 不足，嵌入不完整）。

---

## 四、P1 工程稳定性改进

### 4.1 全局随机种子固定（`run_biclr_grid_search.m`）

当前代码通过 `anchorOptions.randomSeed=1` 控制锚点选择的随机性（`Neighbor.m` 和 `Pre_HBNC.m` 中有 `rng(randomSeed,'twister')`），但 KMeans 调用（`myNMIACCwithmean.m` 内部）使用的 MATLAB 全局随机状态未被固定。

**改法思路**：在 `run_biclr_grid_search.m` 函数顶部加 `rng(config.globalSeed, 'twister')`，确保整个网格搜索期间的随机状态确定。对于多次 KMeans 重复，使用 `rng(baseSeed + runIdx, 'twister')` 为每次运行设定种子。

### 4.2 结果文件元数据完善

当前结果文件（`.mat`）缺少以下元数据：git commit hash、MATLAB 版本、完整参数网格快照、运行时间分解、数据版本哈希。

**改法思路**：在 `run_biclr_grid_search.m` 的结果保存段加入：
- `results.commitHash`：通过 `[~, hash] = system('git rev-parse HEAD')` 获取；
- `results.matlabVersion`：`version`；
- `results.configSnapshot`：完整 `config` 结构体深拷贝；
- `results.dataChecksum`：数据文件的 MD5 或 size+mtime 摘要。

### 4.3 lambda 层与锚图学习层解耦（复杂度优化）

`lambda` 只在 `aligned.m` 中使用，但当前 `run_biclr_grid_search.m` 对每个 lambda 值都重新调用完整的 `algo_qp`（包含锚图学习），导致计算量为 $|\beta| \times |\lambda| \times |\lambda_{BIC}| \times |n_{min}|$，其中 $|\lambda|$ 倍计算是无效重复。

**改法思路**：将网格分为两层：外层 `(beta, lambdaBIC, minNodeSize)` 完成锚图学习并缓存 $\{Z_i\}$；内层遍历 `lambda`，只重跑 `aligned(Z, lambda, target_view)` 并调用 KMeans。这可将总计算量降低 $|\lambda|$ 倍。

### 4.4 Caltech256 partial 结果标注

当前 `res_biclr_refined` 目录中 Caltech256 的 txt 文件标注为未完成（240/256 行），但没有在代码层面做 `isPartial` 标记，可能被脚本当作完整结果处理。

**改法**：在 Caltech256 结果的保存结构中加 `results.isPartial = true; results.completedRows = 240; results.totalRows = 256`，并在 `reproduce_table.m` 中跳过或标注该数据集。

---

## 五、P2 当前论文可尝试的方法改进

### 5.1 soft mapping：relaxed P + cosine + top-L

这是当前最优先、改动最小、不增加网格参数的方法改进。

**当前流程**：
$$P^{hard}_{p^*(q),q}=1,\quad p^*(q)=\arg\max_p P^{relax}_{pq}$$
仅保留一条边，丢弃 PFPA 迭代产生的所有连续信息。

**建议改为**：

**步骤 1**：构造元素权重：
$$W_{pq} = \max(P^{relax}_{pq}, 0) \cdot \max(R_{pq}, 0)$$
其中 $R_{pq}$ 为基准锚点 $p$ 与非基准锚点 $q$ 之间的余弦相似度（`similarityMatrix` 已在代码中计算）。

**步骤 2**：top-L 稀疏化（固定 $L=3$，不作为网格参数）：
$$W_{pq} = 0,\quad p \notin \text{TopL}(W_{:q})$$

**步骤 3**：列归一化（保持概率单纯形约束）：
$$T_{pq} = \frac{W_{pq}}{\sum_{p'} W_{p'q} + \varepsilon}$$

**步骤 4**：对齐与融合（与现有融合步骤兼容）：
$$\bar{Z}^{(i)} = T_i Z^{(i)}, \quad S = \frac{1}{V}\left(Z^{(b)} + \sum_{i \neq b} \bar{Z}^{(i)}\right)$$

**实现位置**：
- `DSPFP.m`：无需修改，`info.relaxedP` 已存在；
- `aligned.m` → `build_weighted_alignment`：增加 `mode='softTopL'` 分支，从 `pairInfo{nv}.relaxedP` 读取连续矩阵，与 `similarityMatrix` 逐元素乘积后稀疏化归一化；
- `demo_biclr.m`：增加 `alignmentMode` 参数；
- `run_biclr_grid_search.m`：$L$ 不进网格，以 $L=3$ 固定值作为消融基准。

**新增超参数**：0 个（$L=3$ 固定，$\varepsilon$ 为数值常数）。

**复杂度**：$T_i$ 每列保留 $L$ 个非零，乘法 $T_i Z_i$ 退化为稀疏矩阵乘法，复杂度 $O(L \cdot \text{nnz}(Z_i))$，关于 $n$ 仍线性。

**为什么比 hardMatch 更合理**：relaxed P 保留了 PFPA 迭代产生的连续对应关系（哪些锚点对之间匹配强度相近），argmax 硬化相当于把所有次优对应信息清零；在异构锚点数下，多对一映射被强制为最强单一边，而 soft mapping 通过余弦相似度加权对多对一进行凸组合，信息损失更小。

---

### 5.2 λBIC 固定为 1（主方法去网格）

**原理**：标准 BIC 惩罚为 $(d+1)\log n_C$，系数为 1。其他值等价于 EBIC 或更强/更弱的先验。

**建议**：
- 主方法固定 `lambdaBIC = 1`；
- 仅在超参数敏感性分析（附录）中比较 grid 值与固定值的性能差异；
- 论文表述：**"本文采用标准 BIC 惩罚系数（$\lambda_{BIC}=1$），无需额外搜索"**。

**风险**：部分数据集的最优 `lambdaBIC` 不在 1 附近（如 Reuters 的 0.35），固定为 1 可能使锚点数增加，性能稍降。需通过消融实验量化差距，若 ≤ 2% ACC，则固定方案有说服力。

---

### 5.3 minNodeSize 自适应（主方法去网格）

**建议公式**：
$$n_{min} = \max\!\left(\lceil \log n \rceil,\; \lceil \sqrt{n}/2 \rceil,\; d_{eff}+1\right)$$
其中 $d_{eff}$ 为当前节点数据的有效维度（可用 participation ratio 估计）。若不想增加有效维度计算，简化为：
$$n_{min} = \max\!\left(\lceil \log n \rceil,\; \lceil \sqrt{n}/2 \rceil\right)$$

**实现位置**：`BIC_LR_HBNC.m` 的 options 初始化中，增加 `autoMinNodeSize=true` 分支；递归调用时传入子节点 $n_C$ 计算局部 `nmin`（比全局常数更合理）。

---

### 5.4 λ 归一化后固定（去网格）

**原理**：`DSPFP` 的目标函数为：
$$\text{tr}(K^\top P) + \lambda \cdot \text{tr}(G_b P G_i P^\top)$$
两项的数值量级取决于 $K$、$G_b$、$G_i$ 的 Frobenius 范数，与视图特征维度、锚点数和标准化程度相关。

**建议**：对 K、Gb、Gi 分别除以各自的 Frobenius 范数后，固定 $\lambda = 1$；或用自适应：
$$\lambda = \frac{\|K\|_F}{2 \|G_b \cdot 1_{m_b \times m_i} \cdot G_i\|_F + \varepsilon}$$
（用均匀矩阵作为 P 的代理估计结构项量级）。

**注意**：此改动只在 P0-1 标准化修复完成后才有意义，因为标准化不一致是当前 λ 跨度大的主要原因之一。

---

## 六、P3 未来工作或复杂扩展

### 6.1 OT / UOT（建议作为消融，不作为主方法）

**Feature OT（矩形 Sinkhorn）**：
- **数学目标**：$\min_{P \in U(p,q)} \langle C, P \rangle + \varepsilon H(P)$，代价矩阵 $C_{pq} = 1 - R_{pq}$（余弦距离）；
- **代替当前**：把 DSPFP 的整个流程替换为 Sinkhorn 迭代；
- **复杂度**：$O(T_{sk} m_b m_i)$，关于 $n$ 不增加二次项（$C$ 基于锚点关系向量已有 $K$ 矩阵）；
- **新增超参数**：熵正则 $\varepsilon$，可固定为 $0.05 \cdot \text{median}(C)$；
- **建议**：作为 B 类消融实验，对比 hardMatch、softTopL、OT 三个对齐方案的 ACC。

**Unbalanced OT**：
- 当某些非基准锚点质量差（对应的 $Z_i$ 稀疏行）时，UOT 允许"不完全传输"，降低噪声锚点的影响；
- 新增边缘松弛参数 $\rho$，可固定为 $10\varepsilon$；
- 适合 Caltech101/256 这类锚点数差距大的场景；
- 作为 B 类消融。

**为什么 OT 不适合作为主方法**：（1）会替换掉现有 DSPFP 整个流程，改动量大；（2）新增至少一个需要调整的 $\varepsilon$；（3）当前最优先的问题是代码正确性，而不是对齐范式替换；（4）soft mapping 能以零网格参数获得连续对应的好处，无需引入 OT。

### 6.2 FGW / GW（建议作为未来工作）

FGW 同时利用锚点特征相似度（$C_{feat}$）和锚点间结构相似度（$C_{struct}$）：
$$\min_{P} (1-\alpha)\langle C_{feat}, P \rangle + \alpha \sum_{p,q,p',q'} |G_b(p,p') - G_i(q,q')|^2 P_{pp'} P_{qq'}$$

理论上最完整，但（1）内层 GW 项为二次约束，计算复杂度 $O(m_b^2 m_i^2)$；（2）新增权重参数 $\alpha$；（3）将论文从"改进 3AMVC 对齐"变成"新的 OT/FGW 框架"，改变论文主线；（4）适合作为未来工作章节。

### 6.3 共识锚图 / 公共子空间（建议作为未来工作）

共识锚图学习公共 $G^* \in \mathbb R^{r \times r}$，各视图局部锚图与 $G^*$ 联合优化。这能从根本上消除基准视图 bottleneck，但需要（1）重写优化目标；（2）引入交替优化和收敛性分析；（3）这已不是"改进 3AMVC"而是"新框架"，与论文当前主线不符。建议在论文讨论节明确说明这是 3AMVC 类方法的内生局限，指向未来工作。

---

## 七、对齐模块数学原理详解

### 7.1 当前对齐完整流程

设基准视图为 $b$，非基准视图为 $i$，锚图矩阵 $Z^{(b)} \in \mathbb R^{m_b \times n}$，$Z^{(i)} \in \mathbb R^{m_i \times n}$。

**Step 1**：构造输入矩阵：
$$K = Z^{(b)} {Z^{(i)}}^\top \in \mathbb R^{m_b \times m_i}$$
$$G_b = Z^{(b)} {Z^{(b)}}^\top \in \mathbb R^{m_b \times m_b}$$
$$G_i = Z^{(i)} {Z^{(i)}}^\top \in \mathbb R^{m_i \times m_i}$$

**Step 2**：DSPFP 优化（最大化目标，对应补充材料 Eq.(2)）：
$$\max_{P} \;\text{tr}(K^\top P) + \lambda \;\text{tr}(G_b P G_i P^\top)$$
通过 PFPA 迭代（梯度 + `gm_dsn` 近似双随机投影），得到 relaxed P $\in \mathbb R^{m_b \times m_i}$。

**Step 3**：hardening（当前实现的关键信息损失点）：
$$P^{hard}_{p^*(q), q} = 1, \quad p^*(q) = \arg\max_p P^{relax}_{pq}$$
对每列取最大行，结果为 $\{0,1\}$ 矩阵。

**Step 4**：构造 edgeMask（硬匹配支持集），在 $m_i < m_b$ 时为未覆盖基准锚点补边（**当前 BUG：$m_i \geq m_b$ 时也可能有未覆盖基准锚点，但不补边**）。

**Step 5**：按余弦相似度构造加权矩阵 $T_i$：
- 多对一（$m_i \geq m_b$）：对每个基准锚点 $p$，在其关联的非基准锚点集合上按相似度凸组合；
- 一对多（$m_i < m_b$）：对每个非基准锚点 $q$，在其覆盖的基准锚点集合上按相似度凸组合；
- 列和归一化保证非负和列和为 1。

**Step 6**：对齐与融合：
$$\bar{Z}^{(i)} = T_i Z^{(i)}, \quad S = \frac{1}{V}\sum_{v=1}^{V} Z_v^{aligned}$$
其中 $Z_b^{aligned} = Z^{(b)}$（基准视图不变）。

### 7.2 当前方法是否真正解决了异构锚点数对齐？

**many-to-one（$m_i \geq m_b$）**：通过逐列 argmax，多个非基准锚点可映射到同一基准锚点（edgeMask 的同一行有多个 1）；加权步骤对同行的多个非基准锚点按相似度做凸组合。这是真实的 many-to-one 实现。

**one-to-many（$m_i < m_b$）**：通过补边机制，一个非基准锚点被强制映射到多个基准锚点（edgeMask 的同一列有多个 1）；加权步骤对同列的多个基准锚点按相似度分配非基准锚点的"质量"。这是后处理补边，不是 DSPFP 优化的原生输出。

**根本局限**：无论如何，最终融合图 $S \in \mathbb R^{m_b \times n}$，所有信息被压缩到基准视图的 $m_b$ 维坐标系。非基准视图中超出 $m_b$ 的细粒度锚点结构在多对一映射中被合并，不可逆地损失。这是基准视图 bottleneck，soft mapping 只能缓解（通过更精确的权重分配减少信息扭曲），不能消除（因为信息维度本身从 $m_i$ 压缩到 $m_b$）。

### 7.3 加权映射的数学作用

加权映射 $T_i$ 是 hardMatch 后的局部校准机制，不是 OT 意义上的全局传输优化：
- **与 OT 的区别**：OT 对全局代价矩阵做全局最优传输，边缘分布有质量守恒约束；$T_i$ 的支持集由 DSPFP 的 hardMatch 决定，在支持集内按局部余弦相似度加权，没有全局优化性质。
- **作用**：在 many-to-one 时缓解"最相似的锚点被忽略、次优锚点被全部舍弃"的问题；在 one-to-many 时通过相似度分配避免均匀补边带来的信息稀释。
- **非负性与列归一化**：`normalize_edge_weights` 保证每列权重之和为 1（非负）；`normalize_anchor_graph_columns` 在对齐后再次保证锚图列和为 1（单纯形约束）。

### 7.4 soft mapping 的数学优势

**保留连续信息**：relaxed P 的每个元素 $P^{relax}_{pq}$ 代表非基准锚点 $q$ 与基准锚点 $p$ 之间的匹配强度，是 PFPA 迭代的连续输出；hardening 把所有非最大值元素清零，相当于把"第二强的对应"丢弃。

**避免 argmax 不稳定**：当两个基准锚点对同一非基准锚点的匹配强度相近时，argmax 会因数值噪声随机选择其中一个；soft mapping 通过连续加权自然处理此类模糊对应。

**top-L 控制稀疏度**：$L=3$ 每列只保留 3 个非零元素，避免全密集传输带来的噪声扩散，同时保留最主要的多重对应关系；$L$ 固定不作为调参，不增加搜索空间。

**列归一化保持概率解释**：归一化后 $T_i$ 的列和为 1，$\bar{Z}^{(i)} = T_i Z^{(i)}$ 的列和也为 1（因为 $Z^{(i)}$ 的列和为 1），保持锚图的概率单纯形约束。

---

## 八、超参数去网格化建议

| 参数 | 当前作用 | 当前问题 | 是否可固定 | 是否可自适应 | 推荐方案 | 是否仍需网格搜索 | 数学依据 | 修改位置 |
|------|----------|----------|-----------|-------------|----------|-----------------|---------|---------|
| **β** | 锚图 Z 的 Frobenius 正则，控制分配平滑/稀疏 | 跨数据集最佳值从 10 到 2000，强依赖数据尺度和标准化；P0-1 未修复前 β 还吸收了尺度不一致的影响 | 不建议直接固定 | **适合用目标熵自适应** | 先修 P0-1；修复后用"目标有效锚点数"校准 β：令平均每样本激活锚点数的香农熵接近目标值（如 $\log 3$ 对应约 3 个有效锚点）；或令 β ∝ $\text{median}(\text{diag}(A^\top A)) \cdot \hat\sigma^2_n$ | **暂保留，但压缩范围** | β 的最优值与 $\|A^\top A\|$ 的谱范数和数据噪声水平有关；标准化后可大幅收窄搜索范围 | `algo_qp.m` Z 更新前的 β 初始化；或在 `run_biclr_grid_search.m` 中缩小 betaList |
| **λ** | 对齐目标中特征项与结构项的权衡 | 最佳值从 300 到 1e5；refined config 注释已指出 λ 对 ACC 影响弱于其他参数 | **可在归一化后固定为 1** | 可按梯度量级平衡自适应 | 对 K、Gb、Gi 归一化（除以各自 F-范数）后固定 λ=1；或用自适应 $\lambda = \|K\|_F / (2 \|G_b \cdot 1 \cdot G_i\|_F)$ | **建议去掉大范围网格** | 归一化后两项量级相当，无需搜索 | `DSPFP.m` 入口处加归一化开关；`run_biclr_grid_search.m` 中从主网格移除 |
| **λBIC** | BIC 惩罚系数，控制分裂保守程度，直接决定锚点数 | 最佳值从 0.35 到 5，使"自动锚点选择"变成"自动锚点数由另一个超参数控制" | **主方法固定为 1** | 可用 EBIC 思路（考虑有效维度）做局部自适应 | 主方法固定 `lambdaBIC=1`；仅在消融和敏感性分析中搜索其他值；τ 固定为 0（默认值，不作为超参数） | **主方法不搜索** | 标准 BIC 理论系数为 1，其他值缺乏理论依据 | `BIC_LR_HBNC.m` 的 options 默认值；`run_biclr_grid_search.m` lambdaBICList 缩减为 [1] |
| **minNodeSize** | BIC-LR 分裂时子节点最小样本数，影响过/欠分裂 | 最佳值从 16 到 120，与数据集大小强相关；手动搜索削弱"自动"叙事 | 不建议固定为单一值 | **非常适合数据规模自适应** | $n_{min} = \max(\lceil \log n \rceil, \lceil \sqrt{n}/2 \rceil, d_{eff}+1)$；节点内递归调用时传入局部 $n_{min}(C)$ | **建议去掉大范围网格** | $n_{min}$ 的本质是保证子节点有足够样本估计均值和方差；这与 $n$ 的对数或平方根自然相关 | `BIC_LR_HBNC.m` 的 options 中增加 `autoMinNodeSize=true` 分支 |

**关于 τ（tauSplit）和 ε（epsVar）**：
- `tauSplit=0` 为默认值，当前无数据集需要非零；固定为 0，不作为超参数，不进网格；
- `epsVar` 是数值保护常数（避免方差为零导致除零），典型值 `1e-10`，不需要搜索；但 P0-3 修复后，`epsVar` 在对数似然中的作用从"可被简化掉"变成"真实影响 BIC 得分"，建议统一设为一个足够小的常数（如 `1e-8`），在论文中说明这是数值保护而非模型参数。

**最终建议**：修复 P0-P1 后，主网格仅保留 **β**（缩小为 3–4 个值）；**λ**、**λBIC**、**minNodeSize** 均通过固定或自适应去网格化。这样总调参工作量从 $|\beta||\lambda||\lambda_{BIC}||n_{min}|$ 降低到约 $|\beta|$，同时"自动锚点选择"的叙事才真正站得住脚。

---

## 九、实验验证方案

### 9.1 第一阶段：代码修复验证（必须先完成）

所有修复验证必须使用完全相同的随机种子、数据版本和参数。

| 验证项 | 对比设置 | 期望现象 | 通过标准 |
|--------|----------|----------|----------|
| P0-1 标准化修复 | 修复前 vs 修复后，相同 β/λ/λBIC/nmin | 目标函数初值和收敛曲线改变；标准化空间中 $\|X-AZ\|^2$ 更小 | 目标函数初值差异 > 5%，说明不一致确实存在且有影响 |
| P0-2 非正交 Z 更新 | 正交 A vs 非正交 A，相同数据 | 非正交情形下修复前目标函数出现非单调下降；修复后单调 | 修复后每轮迭代目标函数值不上升（或不超过 1e-8 数值噪声）|
| P0-3 BIC 似然修复 | epsVar=0 vs epsVar=1e-8，比较两种公式 | epsVar=0 时两种公式等价；epsVar>0 时修复前后 BIC 得分有差异 | 打印 epsVar=0 时两种公式的数值差 < 1e-12；epsVar=1e-8 时差异 > 1e-6 |
| P0-4 补边逻辑 | 构造 $m_i \geq m_b$ 且存在未覆盖基准锚点的测试用例 | 修复前：某些基准锚点列为均匀分布；修复后：所有基准锚点有非零覆盖 | 修复后 `emptyBaseAnchorsAfterCoverage=0` |
| P0-5 SVD 截断 | 修复前 vs 修复后，$m_b > c$ 的数据集 | 修复前 UU 列数为 $m_b$；修复后为 $c$ | 断言 `size(UU,2)==numClusters`（在 $m_b \geq c$ 时）|

### 9.2 第二阶段：对齐模块消融（在代码修复后）

**消融配置**（A0–A5 必须使用完全相同参数和随机种子）：

| 版本 | 描述 | 差异来源 |
|------|------|---------|
| A0-hard | 完整方法，hardMatch + 余弦加权 | 基准 |
| A1-softTopL | relaxed P × cosine，top-L=3，列归一化 | 仅改 aligned.m 的 mode |
| A2-featureOT | 用 Sinkhorn OT 替代 DSPFP，$\varepsilon$ 固定 | 替换整个 DSPFP |
| A3-UOT | Unbalanced OT，$\varepsilon$ 和 $\rho$ 固定 | 替换整个 DSPFP + 边缘松弛 |
| A4-noAlign | 去掉对齐，直接等权融合 $Z_i$ | 无对齐 |
| A5-noFusion | 只用基准视图，不融合其他视图 | 无融合 |

### 9.3 第三阶段：超参数去网格消融

| 消融对 | A vs B | 评价标准 |
|--------|--------|---------|
| λBIC 固定 vs 网格 | λBIC=1 固定 vs 当前最优 grid | ACC 差距 < 2% 则固定方案可行 |
| minNodeSize 自适应 vs 网格 | 公式自适应 vs 当前最优 nmin | 各数据集 ACC 差距分布 |
| λ 归一化固定 vs 网格 | 归一化 K/Gb/Gi 后 λ=1 vs 最优 grid λ | ACC 差距；收敛速度 |
| β 范围压缩 vs 大网格 | 修复标准化后 β=[1,10,100] vs 当前大网格 | 是否覆盖最优性能 |

### 9.4 诊断图（必须补充）

| 图 | 内容 | 目的 |
|----|------|------|
| 图 1 | 各数据集各视图实际生成的 $m_v$（BIC-LR 自适应结果） | 验证锚点数真正自适应 |
| 图 2 | 基准视图选择频率 × 对应 unitBICEvidence | 验证 BIC 证据基准选择稳定性 |
| 图 3 | 对齐前后目标函数值：$\|Z_b - T_i Z_i\|_F^2$ 和 alignment max objective | 证明对齐模块真正起作用 |
| 图 4 | soft mapping 的权重熵（每列 $H(T_{:q})$）分布 | 比较 hard/soft 信息量差异 |
| 图 5 | λBIC × minNodeSize 参数敏感性热图（固定 β/λ 后） | 评估 BIC-LR 对这两个参数的鲁棒性 |
| 图 6 | 运行时间分解：锚点选择 / 锚图学习 / 对齐 / SVD / KMeans | 验证近线性复杂度（近线性部分占主导）|
| 图 7 | 主目标 $J(t)$ 收敛曲线（每轮迭代）+ 对齐目标轨迹 | 稳定性说明 |
| 图 8 | 各视图 base anchor coverage 率（修复 P0-4 前后对比） | 量化补边逻辑修复的影响 |

### 9.5 结果口径规范

- 所有正式结果统一使用 **mean±std**（50 次 KMeans 重复），bestACC 作为上界参考列于附录；
- 每个结果文件必须保存：commit hash、MATLAB 版本、完整 config 快照、随机种子、运行时间；
- Caltech256 在满足完整 256 行网格之前，不放入主表；
- 消融实验（A0–A5）必须使用完全相同的 randomSeed、betaList（单一最优值）、lambdaList（单一最优值）；
- 不要用 A0-best（refined 最优 grid）vs 消融版本均值作为"严格对比"，这是混合口径。

---

## 十、论文表述建议

### 10.1 可作为方法贡献

1. **BIC-LR 替代 HBNC 阈值停止**：锚点数选择有更清晰的统计解释（球形高斯 MLE + BIC 惩罚）；前缀和 / 前缀平方和避免重复遍历，实现效率高；
2. **单位 BIC 证据选择基准视图**：比固定第一视图或随机选择更合理；
3. **允许不同视图使用不同锚点数**：前端自适应粒度选择是方法的核心贡献；
4. **硬匹配 + 相似度加权映射处理异构锚点数对齐**：在保持近线性复杂度的前提下支持 many-to-one 和（有限的）one-to-many；
5. **soft mapping（改进后）**：在不增加超参数的前提下保留 PFPA 的连续对应信息，可作为方法贡献（前提是论文明确区分"我们提出"vs"现有 DSPFP 已有"）。

### 10.2 只能作为实现细节

1. `epsVar` 是数值保护，不是模型参数；
2. `maxAnchors=min(n,500)` 是上界保护，不是理论贡献；
3. 相似度加权映射（未修复版本）只是 hard assignment 的后处理权重校准，不应包装为独立理论贡献；
4. `gm_dsn` 的 30 轮近似是工程近似，不是理论证明的最优解；
5. `summaryMode='bestACC'` 只能放附录。

### 10.3 必须作为局限性说明

1. **基准视图 bottleneck**：最终融合图维度为 $m_b$，非基准视图细粒度信息不可避免压缩；
2. **hardening 信息损失**：DSPFP 的连续匹配被 argmax 截断（修复前；修复后改为 soft mapping 则可弱化）；
3. **BIC 证据最高不等于最优融合基准**：BIC 衡量数据可分性，不直接等价于"对齐最稳定的基准"；
4. **球形共享方差假设偏强**：高维视觉/文本特征的协方差矩阵远非球形；
5. **异构锚点数对齐仍受限于基准空间**：这不是"完全解决"异构对齐，而是"在基准视图坐标系内处理"；
6. **复杂度表述**：应写"当 $m_v \ll n$ 时，关于 $n$ 近线性"，不能直接写 $O(n)$；对齐阶段含 $O(m_b m_i n)$ 和 SVD 的 $O(n m_b^2)$。

### 10.4 如何避免夸大异构锚点数对齐

- **不要写**："我们完全解决了异构锚点数下的跨视图对齐问题"；
- **应写**："我们提出了一种基于基准视图坐标系的异构锚图融合方案，通过 DSPFP 软匹配和相似度加权映射，在保持近线性复杂度的前提下，支持不同视图使用不同数量的锚点，并通过多对一和（补边式的）一对多映射将非基准视图锚图投影到基准坐标系进行融合。与完全同构锚点数的方法相比，该方案允许每个视图按照自身数据结构选择适当的锚点粒度，从而减少粒度不匹配带来的信息损失，但仍受基准视图坐标系维度的约束。"
- **关于 soft mapping 贡献**：写"我们进一步将硬匹配改进为软对应（relaxed P 与余弦相似度联合加权，top-L 稀疏化），在不增加超参数的前提下保留了更多连续匹配信息，并通过消融实验证明其在多个数据集上稳定优于硬匹配。"

### 10.5 未来工作建议写法

"（1）OT/Unbalanced OT 在锚点数差距较大时具有更完整的数学性质，可避免基准视图空间压缩中的边缘质量失衡问题；（2）Fused Gromov-Wasserstein 通过联合锚点特征和锚图结构的最优传输，从理论上提供更完整的异构锚图融合，但其二次约束项带来更高的计算开销，留作未来工作；（3）公共子空间或共识锚图方法通过学习跨视图公共低维结构，可从根本上消除基准视图 bottleneck，但需要重构优化目标和收敛性分析，是更完整的扩展方向。"

---

## 附录：代码-论文不一致清单

| 位置 | 论文 / 文档表述 | 代码实现 | 优先级 |
|------|---------------|----------|--------|
| 补边逻辑 | 对所有未覆盖基准锚点补边（无条件） | `if viewAnchorCount < baseAnchorCount` 才补边 | **P0** |
| SVD 截断 | 取前 $r=\min(c, r_0)$ 个左奇异向量 | `svd(Z','econ')` 返回完整经济型 SVD，无截断 | **P0** |
| BIC 似然 | 完整高斯对数似然，包含残差项 | 使用 MLE 简化形式，epsVar > 0 时不正确 | **P0** |
| 标准化一致性 | 数据与锚点应在同一特征空间 | 数据标准化，锚点未同步 | **P0** |
| 矩形 P 约束 | one-to-many / many-to-one 软匹配 | 实际为逐列 argmax 硬化，后接余弦加权 | P1（已有 relaxedP，改为 soft mapping 即可） |
| 异构锚点数对齐 | 充分处理 one-to-many 和 many-to-one | one-to-many 仅为补边后处理；many-to-one 才是真正的对齐核心 | 必须在论文中弱化表述 |
| 相似度加权 | 可能被表述为优化解 | 实际为 hardMatch 后的后处理校准 | 表述修正 |
| 复杂度 $O(n)$ | 近线性 | 含 $O(m_b m_i n)$、$O(nm_b^2)$ | 必须加"当 $m \ll n$ 时" |
| Z 方向 | 文档有时用 $m \times n$ 有时用 $n \times m$ | 代码中 `Zi{i}` 为 `anchorCount × numSample` | 论文符号表加转置说明 |

---

*报告生成时间：2026-05-27*  
*代码版本：hxz1003/3AMVC-BIC，基于 git clone --depth=1 的最新 main 分支*  
*三份参考文档：代码缺陷分析与超参数调整.md、异构锚点数对齐分析.md、任务完成要求.md*
