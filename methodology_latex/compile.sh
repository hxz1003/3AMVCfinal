#!/bin/bash
# 一键编译 methodology.tex 为 PDF（使用 xelatex 支持中文）
# 使用方法: bash compile.sh

set -e

echo "=== 第一遍 xelatex ==="
xelatex -interaction=nonstopmode methodology.tex

echo "=== bibtex ==="
bibtex methodology || true

echo "=== 第二遍 xelatex ==="
xelatex -interaction=nonstopmode methodology.tex

echo "=== 第三遍 xelatex ==="
xelatex -interaction=nonstopmode methodology.tex

echo ""
echo "=== 编译完成 ==="
echo "输出文件: methodology.pdf"

# 清理辅助文件
rm -f *.aux *.bbl *.blg *.log *.out *.toc *.fls *.fdb_latexmk *.synctex.gz 2>/dev/null || true
echo "辅助文件已清理。"
