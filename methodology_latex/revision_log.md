# methodology_latex 本轮补充修订记录

## 源文件与编译产物

- 修改源文件：`D:\matlab\3AMVC-BIC-main\methodology_latex\methodology.tex`
- 修改参考文献：`D:\matlab\3AMVC-BIC-main\methodology_latex\references.bib`
- 重新生成 PDF：`D:\matlab\3AMVC-BIC-main\methodology_latex\methodology.pdf`
- 编译命令：

```powershell
latexmk -xelatex -interaction=nonstopmode -halt-on-error methodology.tex
```

## 每个问题对应插入位置

1. 问题一：混合权重项 \(n_1\log\pi_1+n_2\log\pi_2\) 的来源
   - 插入位置：第 3.3 节“双簇模型 \(H_1\) 的似然与 MLE”。
   - 新增内容：给定候选划分后的完全数据似然、子簇指示变量 \(z_i\)、联合似然乘积、取对数后的权重项来源、\(\pi_j=n_j/n_C\) 的 MLE 解释。
   - 理论来源：有限混合模型完全数据似然与 X-means 的 BIC 分裂思想。

2. 问题二：为什么对中心化矩阵做 SVD 并取第一右奇异向量
   - 插入位置：第 4.1 节“沿投影方向扫描候选切分”。
   - 新增内容：中心化矩阵 \(\widetilde X_C=X_C-\mathbf{1}_{n_C}\widehat\mu_0^\top\) 的意义，投影平方和
     \(u^\top\widetilde X_C^\top\widetilde X_Cu\)，Rayleigh quotient 推导，以及第一右奇异向量与最大方差方向的关系。
   - 补充区别：本文不同于 G-means，不对一维投影直接做高斯性检验，而是在原始 \(d\) 维空间评价 BIC-LR 得分。

3. 问题三：左右 SSE 的定义、来源和数学意义
   - 插入位置：第 4.2 节“前缀和与批量 SSE”。
   - 新增内容：投影排序后候选左右子节点
     \(C_L(j)\)、\(C_R(j)\) 的定义；左右 SSE \(W_1(j)\)、\(W_2(j)\) 的定义；SSE 恒等式的展开推导。
   - 说明：左右 SSE 不是新统计量，而是标准簇内平方误差在候选左右子节点上的应用。

4. 问题四：视图级 BIC 证据增益的完整计算过程
   - 插入位置：第 4.4 节“视图级 BIC 证据增益与基准视图选择”。
   - 新增内容：明确视图级证据不是最后一次分裂得分，也不是只看最后一个叶节点，而是在递归完成后比较整视图单簇模型与最终所有叶节点共同解释模型。
   - 补充模型：\(M_0^{\mathrm{view}}\) 与 \(M_{\mathrm{part}}^{\mathrm{view}}\)。
   - 补充公式：整视图均值、整视图 SSE、整视图方差、\(\ell_{\mathrm{whole}}^{(v)}\)、最终划分似然 \(\ell_{\mathrm{part}}^{(v)}\)、\(\Delta p_v=(m_v-1)(d_v+1)\)、\(\Delta\mathrm{BIC}_v\)、单位证据增益 \(u_v\) 的解释。

5. 问题五：PFPA/DSPFP 是否沿用原 3AMVC，以及本文如何处理 \(P\)
   - 插入位置：第 6.2 节“PFPA/DSPFP 连续对齐”和第 6.3 节“软 Top-\(L\) 加权对齐”。
   - 新增内容：第 6.2 明确连续对齐部分基本沿用原始 3AMVC 的响应对应项与结构对应项，并通过投影固定点迭代得到 \(P_{\mathrm{relax}}^{(v)}\)。
   - 新增内容：第 6.3 明确本文变化在 \(P_{\mathrm{relax}}^{(v)}\) 之后，即
     \(P_{\mathrm{relax}}^{(v)}\rightarrow (P_{\mathrm{relax}}^{(v)},R^{(v)})\rightarrow W^{(v)}\rightarrow T^{(v)}\)。
   - 补充解释：乘积权重
     \(W_{pq}^{(v)}=\max(P_{\mathrm{relax},pq}^{(v)},0)\max(R_{pq}^{(v)},0)\)
     同时融合全局对齐可信度和局部响应相似度；Top-\(L\) 保留多个高置信对应并抑制稠密低置信噪声。

## 新增或扩展的公式推导

- 完全数据似然：

```tex
p(x_i,z_i=1\mid H_1)=\pi_1\mathcal{N}(x_i;\mu_1,\sigma_{12}^2I_d)
```

```tex
L_1=
\prod_{i\in C_1}[\pi_1\mathcal{N}(x_i;\mu_1,\sigma_{12}^2I_d)]
\prod_{i\in C_2}[\pi_2\mathcal{N}(x_i;\mu_2,\sigma_{12}^2I_d)]
```

- 混合权重项：

```tex
\sum_{i\in C_1}\log\pi_1+\sum_{i\in C_2}\log\pi_2
=n_1\log\pi_1+n_2\log\pi_2
```

- SVD 投影方向：

```tex
\sum_{i\in C}z_i^2
=\|\widetilde X_Cu\|_2^2
=u^\top\widetilde X_C^\top\widetilde X_Cu
```

```tex
\max_{\|u\|_2=1}u^\top\widetilde X_C^\top\widetilde X_Cu
```

- 左右 SSE：

```tex
C_L(j)=\{x_{\pi(1)},\ldots,x_{\pi(j)}\},\quad
C_R(j)=\{x_{\pi(j+1)},\ldots,x_{\pi(n_C)}\}
```

```tex
W_1(j)=\sum_{x_i\in C_L(j)}\|x_i-\mu_L(j)\|_2^2,\quad
W_2(j)=\sum_{x_i\in C_R(j)}\|x_i-\mu_R(j)\|_2^2
```

- SSE 恒等式：

```tex
\mathrm{SSE}(A)
=\sum_{x_i\in A}\|x_i\|_2^2
-\frac{1}{|A|}\left\|\sum_{x_i\in A}x_i\right\|_2^2
```

- 视图级整体证据：

```tex
\ell_{\mathrm{whole}}^{(v)}
=-\frac{nd_v}{2}\log(2\pi\widehat\sigma_{\mathrm{whole}}^2)
-\frac{W_{\mathrm{whole}}^{(v)}}{2\widehat\sigma_{\mathrm{whole}}^2}
```

```tex
\Delta\mathrm{BIC}_v
=2\{\ell_{\mathrm{part}}^{(v)}-\ell_{\mathrm{whole}}^{(v)}\}
-\lambda_{\mathrm{BIC}}\Delta p_v\log n
```

- 软 Top-\(L\) 后处理路径：

```tex
P_{\mathrm{relax}}^{(v)}
\rightarrow
(P_{\mathrm{relax}}^{(v)},R^{(v)})
\rightarrow
W^{(v)}
\rightarrow
T^{(v)}
```

## 参考文献补充

本轮向 `references.bib` 新增：

- `mclachlan2000_finite_mixtures`：有限混合模型、完全数据似然、混合权重 MLE。
- `jolliffe2002_pca`：PCA 与最大方差方向。
- `golub2013_matrix`：SVD、Rayleigh quotient 与矩阵计算。
- `lu2016_pfp_graph_matching`：投影固定点图匹配与双随机投影。
- `gold1996_graduated_assignment`：图匹配中的软匹配/双随机松弛思想。
- `vaswani2017_attention`：用于“权重重标定/注意力式置信度融合”类比。

文档已继续引用已有：

- `schwarz1978_bic`：BIC 的 \(p\log n\) 惩罚。
- `pelleg2000_xmeans`：X-means 使用 BIC 评价候选分裂。
- `hamerly2003_gmeans`：G-means 的投影与高斯性检验。
- `ma2024_3amvc`：原始 3AMVC 对齐框架来源。
- `macqueen1967_kmeans`：k-means 型 SSE 目标。

## 模型与实现一致性确认

- 已确认 \(H_1\) 仍为两个子簇共享球形方差模型。
- 已确认第 6.2 节的 PFPA/DSPFP 连续对齐基本沿用原始 3AMVC 对齐路径。
- 已确认第 6.3 节是本文新增的 \(P_{\mathrm{relax}}^{(v)}\) 后处理策略：连续匹配矩阵与余弦响应相似度相乘，再做 Top-\(L\) 稀疏化和归一化得到 \(T^{(v)}\)。
- 正文未引入质量加权融合、\(\rho\)、\(\tau_S\) 或完整最优传输求解。

## 公式编号与编译检查

- 跨视图对齐定义式 `eq:alignment_matrices` 当前仍为式 (7)。
- 跨视图对齐最大化目标 `eq:pfpa_max_objective` 当前仍为式 (8)。
- 本轮新增解释性公式主要使用无编号展示式，避免改变 2.2 中关键公式编号。
- `methodology.pdf` 编译成功，共 23 页。
- LaTeX 日志未发现未定义引用、未定义 citation、Overfull hbox 或编译错误。
- PDF 文本检查未发现 `??`、`[?]`，也未发现 `BIC_LR_HBNC`、`Neighbor_BICLR`、`algo_qp`、`aligned.m`、`DSPFP.m` 或 `biclr_` 等函数名。

## 仍需人工确认项

- 未发现新的代码/论文不一致项。
- 本轮仅修改方法文档与参考文献，没有修改算法代码。
