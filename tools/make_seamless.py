"""把 AI 生成的方形贴图做成可无缝平铺的纹理。

原理（offset + 线性混合）：
    1. 把图像沿对角线平移半个画布，让原本不连续的接缝跑到对角线位置。
    2. 用 numpy 在接缝带内，把「平移后的像素」与「原图像素」按线性权重混合，
       权重在接缝处为 1（完全采用平移结果，保证接缝对齐），在远离接缝处为 0。
    3. 混合后左右边缘、上下边缘的像素差被压到最小，视觉上实现无缝。

用法：python tools/make_seamless.py <输入目录> <输出目录> [尺寸]
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image


def make_seamless(source: Image.Image, size: int = 1254, blend: float = 0.28) -> Image.Image:
    """返回无缝可平铺的 RGB 图像。"""
    image = source.convert("RGB").resize((size, size), Image.LANCZOS)
    array = np.asarray(image).astype(np.float32)
    half = size // 2

    # 对角平移：把左上角搬到右下角，让所有不连续边都集中在两条对角线上。
    shifted = np.roll(np.roll(array, half, axis=0), half, axis=1)

    # 构造权重图：对角线附近权重接近 1，远离对角线权重接近 0。
    ys = np.linspace(-1.0, 1.0, size, dtype=np.float32)
    xs = np.linspace(-1.0, 1.0, size, dtype=np.float32)
    grid_y, grid_x = np.meshgrid(ys, xs, indexing="ij")
    distance = np.abs(grid_x - grid_y) / 2.0          # 0 在主对角线上，1 在副对角线上
    # 主对角线是最需要处理的不连续边，副对角线是平移产生的第二条不连续边。
    weight = np.minimum(distance, np.abs(grid_x + grid_y) / 2.0)
    # 用 blend 控制过渡带宽度：blend 越大过渡越宽、接缝残留越小。
    weight = np.clip(1.0 - weight / max(blend, 1e-3), 0.0, 1.0)
    weight = weight ** 2  # 平方让过渡更柔和

    blended = array * (1.0 - weight[..., None]) + shifted * weight[..., None]

    # 再做一次轻微的边缘对齐：把首行/末行、首列/末列做线性交叉淡化，
    # 消除平移残留的 1 像素错位。
    edge = max(2, size // 256)
    ramp = np.linspace(0.0, 1.0, edge, dtype=np.float32)
    for index in range(edge):
        alpha = ramp[index]
        top = int(alpha * (edge - 1 - index))
        blended[index, :, :] = blended[index, :, :] * (1 - alpha) + blended[top, :, :] * alpha
        bottom = size - 1 - index
        source_row = size - edge + top
        blended[bottom, :, :] = blended[bottom, :, :] * (1 - alpha) + blended[source_row, :, :] * alpha
        blended[:, index, :] = blended[:, index, :] * (1 - alpha) + blended[:, top, :] * alpha
        right = size - 1 - index
        source_col = size - edge + top
        blended[:, right, :] = blended[:, right, :] * (1 - alpha) + blended[:, source_col, :] * alpha

    return Image.fromarray(np.clip(blended, 0, 255).astype(np.uint8), "RGB")


def seam_score(image: Image.Image) -> float:
    """评估接缝强度：左右边缘与上下边缘的平均像素差（越小越无缝）。"""
    array = np.asarray(image).astype(np.float32)
    horizontal = np.abs(array[:, 0, :] - array[:, -1, :]).mean()
    vertical = np.abs(array[0, :, :] - array[-1, :, :]).mean()
    return float((horizontal + vertical) / 2.0)


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 1
    source_dir = Path(sys.argv[1])
    target_dir = Path(sys.argv[2])
    size = int(sys.argv[3]) if len(sys.argv) > 3 else 1254
    target_dir.mkdir(parents=True, exist_ok=True)
    for path in sorted(source_dir.glob("*.jpg")) + sorted(source_dir.glob("*.png")):
        name = path.stem.replace("_v2", "")
        original = Image.open(path)
        fixed = make_seamless(original, size)
        before = seam_score(original.resize((size, size), Image.LANCZOS))
        after = seam_score(fixed)
        output = target_dir / f"{name}.png"
        fixed.save(output, optimize=True)
        print(f"{path.name} -> {output.name}  seam {before:.2f} -> {after:.2f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
