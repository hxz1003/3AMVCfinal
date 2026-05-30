# proposed_method_zh 修订记录

## 修改范围

- 修改源文件：`methodology_latex/methodology.tex`
- 修改文献表：`methodology_latex/references.bib`
- 新增说明文件：`methodology_latex/proposed_method_revision_log.md`
- 生成 PDF：`methodology_latex/methodology.pdf` 与 `methodology_latex/proposed_method_zh.pdf`

## 章节修订摘要

1. 重写“符号体系与记号约定”，统一采用原始 3AMVC 主文中的行样本记号：
   \(X^{(v)}\in\mathbb{R}^{n\times d_v}\)，
   \(Z^{(v)}\in\mathbb{R}^{n\times m_v}\)，
   \(A^{(v)}\in\mathbb{R}^{m_v\times d_v}\)，
   重构项为 \(X^{(v)}-Z^{(v)}A^{(v)}\)。
2. 增加实现转置说明：
   MATLAB 主优化中使用
   \(\widetilde X^{(v)}=(X^{(v)})^\top\)，
   \(\widetilde Z^{(v)}=(Z^{(v)})^\top\)，
   \(\widetilde A^{(v)}=(A^{(v)})^\top\)，
   因而实现里的 \(\widetilde X-\widetilde A\widetilde Z\) 与论文公式等价。
3. 将优化目标拆分为单视图锚图构建、跨视图对齐、等权融合三个层次，删除原先混在一起的统一大目标。
4. 重写 BIC-LR 统计模型，补充 Schwarz-BIC、X-means、G-means 的统计渊源说明。
5. 详细推导 \(H_0\) 的独立样本似然、球形高斯密度、对数似然、\(\mu_0\) 与 \(\sigma_0^2\) 的 MLE。
6. 详细推导 \(H_1\) 的给定划分完全数据似然、混合权重 MLE、子簇均值 MLE 和共享方差 MLE。
7. 重写 BIC-LR 得分，明确共享方差模型下
   \(\Delta p=(2d+2)-(d+1)=d+1\)。
8. 补充 \(\lambda_{\mathrm{BIC}}\)、\(n_{\min}\)、\(\tau_{\mathrm{split}}\) 的作用差异与默认口径。
9. 重写候选切分搜索，说明投影方向只用于生成候选划分，似然仍在原始特征空间中计算。
10. 补充前缀和批量 SSE 推导与节点级缓存解释。
11. 补全递归二分算法与平衡/非平衡递归复杂度分析。
12. 重写视图级 BIC 证据增益，修正 \(\ell_{\mathrm{part}}\) 中共享方差项被重复求和的问题。
13. 重写跨视图对齐章节，明确区分：
    \(G^{(v)}=(Z^{(v)})^\top Z^{(v)}\) 为锚图响应诱导的同视图结构图；
    \(C^{(v)}=(Z^{(b)})^\top Z^{(v)}\) 或 \(K^{(v)}\) 为跨视图响应相似矩阵；
    \(P^{(v)}\) 为 PFPA/DSPFP 连续或硬化对应矩阵；
    \(T^{(v)}\) 为最终软 Top-\(L\) 锚点传输矩阵。
14. 补充 PFPA 梯度、双随机归一化、非负截断、硬化矩阵定位，以及软 Top-\(L\) 的动机与公式。
15. 重写复杂度分析，分别覆盖 BIC-LR、锚图构建、基准视图选择、对齐、SVD/KMeans，并区分渐进复杂度和 MATLAB 向量化实现效率。

## H1 模型确认

最终采用两个子簇共享球形方差的 \(H_1\)：

\[
\widehat\sigma_{12}^2=\frac{W_1+W_2}{n_C d}.
\]

依据是当前最新实现中双簇似然函数使用
`sigma12Sq = (W1 + W2) ./ (nC .* d) + epsVar`，
即两个子节点共享一个球形方差。正文理论公式不写 `+ epsVar`，只在实现说明中解释数值保护。

## 与代码实现保持一致的关键点

- BIC-LR 候选划分为确定性投影扫描，不使用随机初始化。
- 似然、SSE 和 BIC-LR 得分均在原始特征空间计算。
- 视图级证据增益使用共享方差多分量划分模型，并按
  \(\Delta\mathrm{BIC}/(2nd_v)\) 单位化。
- 对齐结构图采用锚图响应结构 \(Z^\top Z\)，不是锚点中心几何图。
- 最终对齐采用连续 PFPA 矩阵结合余弦相似度的软 Top-\(L\) 加权传输；硬映射只作为兼容旧路径或诊断解释。
- 融合仍为等权平均，不引入质量加权、\(\rho\) 或 \(\tau_S\)。

## 修正的不一致项

- 原 PDF 中 \(X^{(v)}-A^{(v)}Z^{(v)}\) 与原 3AMVC 主文记号及矩阵维度不一致，已改为 \(X^{(v)}-Z^{(v)}A^{(v)}\)，并说明实现转置。
- 原 PDF 将 \(\Theta^{(v)}(\Theta^{(v)})^\top\) 作为对齐结构图，与当前 `aligned.m` 使用 \(Z Z^\top\) 的实现不一致；已改为论文方向下的 \(G^{(v)}=(Z^{(v)})^\top Z^{(v)}\)。
- 原 PDF 对 \(K=Z^{(b)}(Z^{(v)})^\top\) 与结构图 \(G\) 的解释边界不清，已将跨视图响应相似矩阵记为 \(C/K\)，不再称为结构图。
- 原 PDF 中视图级 \(\ell_{\mathrm{partition}}\) 把 \(-nd/2\log(\cdot)\) 写入每个子簇求和项，已改为共享方差项只出现一次。
- 原 PDF 把工程数值保护项写入理论 MLE，已移出理论公式。

## 编译与检查

编译命令：

```powershell
cd D:\matlab\3AMVC-BIC-main\methodology_latex
xelatex -interaction=nonstopmode -halt-on-error methodology.tex
bibtex methodology
xelatex -interaction=nonstopmode -halt-on-error methodology.tex
xelatex -interaction=nonstopmode -halt-on-error methodology.tex

xelatex -jobname=proposed_method_zh -interaction=nonstopmode -halt-on-error methodology.tex
bibtex proposed_method_zh
xelatex -jobname=proposed_method_zh -interaction=nonstopmode -halt-on-error methodology.tex
xelatex -jobname=proposed_method_zh -interaction=nonstopmode -halt-on-error methodology.tex
```

检查结果：

- `proposed_method_zh.pdf` 编译成功，共 16 页。
- LaTeX 日志未发现未定义引用、未定义 citation、Overfull hbox 或编译错误。
- `pdftotext` 未发现 `??`、`[?]`、MATLAB 函数名作为正文方法描述、或旧的 `BIC_LR_HBNC`/`algo_qp`/`DSPFP.m` 等函数名残留。
- 章节编号连续，目录显示 1--9。

## 仍需人工确认

- 当前正文以最新代码为准，将对齐结构图写为锚图响应结构 \(Z^\top Z\)。若作者希望将结构项改为由锚点中心 \(\Theta\) 的几何相似度构造，则需要同步修改对齐代码和实验，不应只改论文表述。
- 本次仅修改方法章节源文件与编译产物，没有修改 MATLAB 算法代码。
