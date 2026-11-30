"""
Exact 80-dimensional domain-invariant feature extractor for Soldy-Net-V7.
Must stay 100% mathematically aligned with lib/services/ai/solder_model_engine.dart!
Features 0..47 preserve V6 photometric, gradient, and morphometric descriptors;
Features 48..79 add matte-dome continuity, angular Fourier symmetry, 4-corner mask
chroma consistency, empty copper-ring pit, and wood/skin/non-PCB separation cues.
"""

import math
import numpy as np
from PIL import Image

FEATURE_COUNT = 80
GRID_N = 32

_ys, _xs = np.mgrid[0:GRID_N, 0:GRID_N].astype(np.float32)
_dx = (_xs - 15.5) / 15.5
_dy = (_ys - 15.5) / 15.5
_rad = np.sqrt(_dx * _dx + _dy * _dy)
_ang = np.arctan2(_dy, _dx)

MASK_CORE = _rad <= 0.30
MASK_MID = (_rad > 0.30) & (_rad <= 0.62)
MASK_OUTER = _rad > 0.62
MASK_IN60 = _rad <= 0.60
MASK_IN65 = _rad <= 0.65
MASK_IN75 = _rad <= 0.75
MASK_CORE45 = _rad <= 0.45
MASK_CORE28 = _rad <= 0.28
MASK_RING_DONUT = (_rad >= 0.25) & (_rad <= 0.50)
MASK_CENTER18 = _rad <= 0.18
MASK_CENTER22 = _rad <= 0.22
MASK_CORNERS = _rad > 0.88

# V7 extra ring & corner bands
MASK_R_APEX = _rad <= 0.18
MASK_R_INNER = (_rad > 0.18) & (_rad <= 0.38)
MASK_R_FILLET = (_rad > 0.38) & (_rad <= 0.60)
MASK_R_FOURIER = (_rad >= 0.22) & (_rad <= 0.72)
MASK_OFF_VOID = (_rad > 0.12) & (_rad <= 0.62)
MASK_C4_00 = (_ys < 7) & (_xs < 7)
MASK_C4_01 = (_ys < 7) & (_xs >= 25)
MASK_C4_10 = (_ys >= 25) & (_xs < 7)
MASK_C4_11 = (_ys >= 25) & (_xs >= 25)

_COS1 = np.cos(_ang[MASK_R_FOURIER])
_SIN1 = np.sin(_ang[MASK_R_FOURIER])
_COS2 = np.cos(2.0 * _ang[MASK_R_FOURIER])
_SIN2 = np.sin(2.0 * _ang[MASK_R_FOURIER])
_COS3 = np.cos(3.0 * _ang[MASK_R_FOURIER])
_SIN3 = np.sin(3.0 * _ang[MASK_R_FOURIER])
_COS4 = np.cos(4.0 * _ang[MASK_R_FOURIER])
_SIN4 = np.sin(4.0 * _ang[MASK_R_FOURIER])

_RAYS = [
    (1.0, 0.0), (0.70710678, 0.70710678), (0.0, 1.0), (-0.70710678, 0.70710678),
    (-1.0, 0.0), (-0.70710678, -0.70710678), (0.0, -1.0), (0.70710678, -0.70710678),
]


def resize_bilinear_32_from_pil(im: Image.Image) -> tuple[np.ndarray, float]:
    """
    Match Dart bilinear sampling cleanly:
    gx = x * (w - 1) / 31.0, gy = y * (h - 1) / 31.0
    """
    im = im.convert('RGB')
    w, h = im.size
    arr = np.asarray(im, dtype=np.float32) / 255.0
    if w == 1 or h == 1:
        resized = np.asarray(im.resize((GRID_N, GRID_N), Image.Resampling.BILINEAR), dtype=np.float32) / 255.0
    else:
        xs = np.arange(GRID_N, dtype=np.float32) * ((w - 1) / 31.0)
        ys = np.arange(GRID_N, dtype=np.float32) * ((h - 1) / 31.0)
        x0 = np.floor(xs).astype(np.int32)
        y0 = np.floor(ys).astype(np.int32)
        x1 = np.minimum(w - 1, x0 + 1)
        y1 = np.minimum(h - 1, y0 + 1)
        wx = (xs - x0)[None, :, None]
        wy = (ys - y0)[:, None, None]
        c00 = arr[y0[:, None], x0[None, :], :]
        c10 = arr[y0[:, None], x1[None, :], :]
        c01 = arr[y1[:, None], x0[None, :], :]
        c11 = arr[y1[:, None], x1[None, :], :]
        top = c00 * (1.0 - wx) + c10 * wx
        bot = c01 * (1.0 - wx) + c11 * wx
        resized = top * (1.0 - wy) + bot * wy
    aspect = float(min(w, h)) / float(max(1, max(w, h)))
    return resized.astype(np.float32), aspect


def _morph_stats(mask_bin: np.ndarray) -> tuple[float, float, float, float, float, float, float, float, float]:
    top_m = float(mask_bin[:3, :].mean())
    bot_m = float(mask_bin[-3:, :].mean())
    left_m = float(mask_bin[:, :3].mean())
    right_m = float(mask_bin[:, -3:].mean())
    max_exit = max(top_m, bot_m, left_m, right_m)

    my, mx_idx = np.where(mask_bin)
    aniso = 0.0
    fill_bb = 0.0
    circ = 0.0
    r_lam1 = 0.0
    r_lam2 = 0.0
    if len(my) >= 4:
        cy = float(my.mean())
        cx = float(mx_idx.mean())
        dy_c = my.astype(np.float32) - cy
        dx_c = mx_idx.astype(np.float32) - cx
        cxx = float((dx_c * dx_c).mean())
        cyy = float((dy_c * dy_c).mean())
        cxy = float((dx_c * dy_c).mean())
        tr = cxx + cyy
        diff = math.sqrt((cxx - cyy) ** 2 + 4.0 * cxy * cxy)
        lam1 = max(1e-4, 0.5 * (tr + diff))
        lam2 = max(1e-4, 0.5 * (tr - diff))
        aniso = (lam1 - lam2) / (lam1 + lam2)
        r_lam2 = math.sqrt(lam2) / 16.0
        r_lam1 = math.sqrt(lam1) / 16.0
        major_len = max(2.0, 2.0 * math.sqrt(lam1))
        bw = float(mx_idx.max() - mx_idx.min() + 1)
        bh = float(my.max() - my.min() + 1)
        fill_bb = float(len(my)) / (bw * bh)
        circ = min(1.0, (4.0 * float(len(my))) / (math.pi * major_len * major_len))

    exits = sorted([top_m, bot_m, left_m, right_m], reverse=True)
    return max_exit, aniso, r_lam2, r_lam1, fill_bb, circ, exits[0], exits[1], exits[3]


def extract_features_32x32(grid: np.ndarray, aspect_ratio: float) -> np.ndarray:
    """
    grid: (32, 32, 3) float32 in [0, 1], RGB.
    Returns (80,) float32 vector.
    """
    f = np.zeros(FEATURE_COUNT, dtype=np.float32)
    r = grid[:, :, 0]
    g = grid[:, :, 1]
    b = grid[:, :, 2]

    y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    chroma = mx - mn
    sat = chroma / (mx + 1e-4)

    luma_mean = float(y.mean())
    luma_std = float(y.std())
    core_luma = float(y[MASK_CORE].mean())
    mid_luma = float(y[MASK_MID].mean())
    outer_luma = float(y[MASK_OUTER].mean())

    metal = (y > 0.48) & (sat < 0.26)
    spec_core = (y > 0.78) & (sat < 0.22)
    dark_core_pit = (y < 0.22) & MASK_CORE

    gx = np.abs(y[1:-1, 2:] - y[1:-1, :-2]) * 0.5
    gy = np.abs(y[2:, 1:-1] - y[:-2, 1:-1]) * 0.5
    grad = np.zeros_like(y)
    grad[1:-1, 1:-1] = gx + gy

    lap = np.zeros_like(y)
    lap[1:-1, 1:-1] = np.abs(
        4.0 * y[1:-1, 1:-1]
        - y[:-2, 1:-1] - y[2:, 1:-1]
        - y[1:-1, :-2] - y[1:-1, 2:]
    )

    f[0] = luma_mean
    f[1] = luma_std
    f[2] = core_luma
    f[3] = mid_luma
    f[4] = outer_luma
    f[5] = core_luma - mid_luma
    f[6] = mid_luma - outer_luma
    f[7] = float(dark_core_pit.sum()) / float(MASK_CORE.sum())
    f[8] = float((spec_core & MASK_CORE45).sum()) / float(MASK_CORE45.sum())
    f[9] = float((metal & MASK_IN65).sum()) / float(MASK_IN65.sum())
    f[10] = float((metal & MASK_OUTER).sum()) / float(MASK_OUTER.sum())

    top_m = float(metal[:3, :].mean())
    bot_m = float(metal[-3:, :].mean())
    left_m = float(metal[:, :3].mean())
    right_m = float(metal[:, -3:].mean())
    f[11] = max(top_m, bot_m, left_m, right_m)

    ysorted = np.sort(y.ravel())
    f[12] = float(ysorted[921] - ysorted[102])

    q1 = float(y[:16, :16].mean())
    q2 = float(y[:16, 16:].mean())
    q3 = float(y[16:, :16].mean())
    q4 = float(y[16:, 16:].mean())
    q_arr = np.array([q1, q2, q3, q4], dtype=np.float32)
    f[13] = max(0.0, 1.0 - float(q_arr.std()) * 3.0)

    f[14] = float(grad.mean())
    f[15] = float(grad[_rad <= 0.55].mean())
    metal_bright = (y > 0.35) & (sat < 0.28)
    if metal_bright.any():
        f[16] = float(lap[metal_bright].mean())
    in60_lap = np.sort(lap[MASK_IN60])
    f[17] = float(in60_lap[int(len(in60_lap) * 0.90)])
    f[18] = float(((y < (mid_luma - 0.16)) & MASK_CORE28).sum()) / float(MASK_CORE28.sum())
    f[19] = float(y[MASK_RING_DONUT].mean() - y[MASK_CENTER18].mean())

    bins = np.clip((y * 7.999).astype(np.int32), 0, 7)
    hist = np.bincount(bins.ravel(), minlength=8).astype(np.float32) / 1024.0
    nz = hist[hist > 0]
    f[20] = float(-(nz * np.log(nz)).sum() / math.log(8.0))
    f[21] = (float((y[MASK_CORE] > 0.55).mean()) + 0.01) / (float((y[MASK_MID] > 0.45).mean()) + 0.05)

    exits = int(top_m > 0.12) + int(bot_m > 0.12) + int(left_m > 0.12) + int(right_m > 0.12)
    f[22] = exits / 4.0

    cm_h = float(metal[13:19, :].mean())
    cm_v = float(metal[:, 13:19].mean())
    f[23] = max(min(top_m, bot_m) * cm_v, min(left_m, right_m) * cm_h)

    row_m = metal.mean(axis=1)
    col_m = metal.mean(axis=0)
    h_ends = min(float(row_m[3:12].max()), float(row_m[20:29].max()))
    h_waist = float(row_m[12:20].min()) if h_ends > 0 else 0.0
    v_ends = min(float(col_m[3:12].max()), float(col_m[20:29].max()))
    v_waist = float(col_m[12:20].min()) if v_ends > 0 else 0.0
    f[24] = max(
        (h_ends - h_waist) if h_ends > 0.15 else 0.0,
        (v_ends - v_waist) if v_ends > 0.15 else 0.0,
    )

    y75 = y[MASK_IN75]
    ym = float(y75.mean())
    high = y75[y75 >= ym]
    low = y75[y75 < ym]
    if len(high) > 0 and len(low) > 0:
        w1 = len(high) / len(y75)
        w0 = len(low) / len(y75)
        inter = w0 * w1 * float((high.mean() - low.mean()) ** 2)
        f[25] = inter / (float(y75.var()) + 1e-4)

    _, f[26], f[27], f[28], f[30], f[31], _, _, _ = _morph_stats(metal)

    ray_dists = []
    for dx_r, dy_r in _RAYS:
        dist = 0
        for step in range(1, 15):
            sx = int(round(15.5 + dx_r * step))
            sy = int(round(15.5 + dy_r * step))
            if sx < 0 or sx >= 32 or sy < 0 or sy >= 32:
                break
            if y[sy, sx] > max(0.45, luma_mean + 0.04) and sat[sy, sx] < 0.28:
                dist = step
            else:
                sx2 = int(round(15.5 + dx_r * (step + 1)))
                sy2 = int(round(15.5 + dy_r * (step + 1)))
                if 0 <= sx2 < 32 and 0 <= sy2 < 32 and y[sy2, sx2] > max(0.48, luma_mean + 0.05) and sat[sy2, sx2] < 0.26:
                    dist = step
                else:
                    break
        ray_dists.append(dist / 14.0)
    f[36] = min(ray_dists)
    f[37] = float(sum(ray_dists) / 8.0)

    best_wire = 0.0
    for a_idx in range(4):
        p_idx = (a_idx + 2) % 4
        ax_ext = 0.5 * (ray_dists[a_idx] + ray_dists[a_idx + 4])
        perp_ext = 0.5 * (ray_dists[p_idx] + ray_dists[p_idx + 4])
        wire_sc = max(0.0, ax_ext - perp_ext * 1.3)
        if wire_sc > best_wire:
            best_wire = wire_sc
    f[29] = best_wire

    qm = np.array([
        float(metal[:16, :16].mean()),
        float(metal[:16, 16:].mean()),
        float(metal[16:, :16].mean()),
        float(metal[16:, 16:].mean()),
    ], dtype=np.float32)
    f[32] = float(qm.min()) / (float(qm.max()) + 0.01)
    f[33] = float(row_m.max() - np.median(row_m))
    f[34] = float(col_m.max() - np.median(col_m))
    f[35] = (float(metal[MASK_CORE45].mean()) + 0.01) / (float(metal[MASK_CORNERS].mean()) + 0.05)

    f[38] = float(sat.mean())
    f[39] = float(sat[MASK_CORE].mean())
    f[40] = float(sat[MASK_OUTER].mean())
    f[41] = f[40] - f[39]
    warm_oxide = (r > g + 0.07) & (g > b + 0.05) & (r > b + 0.14) & MASK_IN60
    f[42] = float(warm_oxide.sum()) / float(MASK_IN60.sum())
    neutral_paper = (y > 0.65) & (grad < 0.04) & (sat < 0.14)
    f[43] = float(neutral_paper.mean())
    f[44] = float((y < 0.30).mean())
    outer_spread = (np.abs(r - g) + np.abs(g - b) + np.abs(r - b)) / 3.0
    f[45] = float(outer_spread[MASK_OUTER].mean())
    f[46] = float(aspect_ratio)
    f[47] = float(sat[MASK_MID].mean()) - f[39]

    # === V7 FEATURES [48..79] ===
    # Adaptive conical metallic mask (catches matte THT cones & silver bridges even in lower lighting!)
    cone_metal = (y >= 0.24) & (y <= 0.78) & (chroma < 0.16)
    adap_thr = max(0.26, outer_luma * 0.72 + 0.10)
    adap_metal = (y > adap_thr) & (chroma < 0.18)

    f[48] = float((cone_metal & MASK_IN65).sum()) / float(MASK_IN65.sum())
    f[49] = float((cone_metal & MASK_OUTER).sum()) / float(MASK_OUTER.sum())
    y_apex = float(y[MASK_R_APEX].mean())
    y_inn = float(y[MASK_R_INNER].mean())
    y_fil = float(y[MASK_R_FILLET].mean())
    f[50] = y_inn - y_fil
    f[51] = y_fil - outer_luma

    # Silkscreen high-step edge vs smooth dome gradient separator
    in70 = _rad <= 0.70
    sharp_steps = float(((grad > 0.25) & in70).sum()) / float(in70.sum())
    smooth_ramp = float(((grad > 0.03) & (grad <= 0.15) & in70).sum()) / float(in70.sum())
    f[52] = sharp_steps - smooth_ramp

    # Off-center crater/pinhole void & core chroma vs outer chroma contrast
    f[53] = float(((y < (mid_luma - 0.18)) & MASK_OFF_VOID).sum()) / float(MASK_OFF_VOID.sum())
    f[54] = float(chroma[MASK_CORE45].mean()) - float(chroma[MASK_OUTER].mean())

    # 4-Corner outer PCB consistency (splits plug/frame borders from centered joints!)
    rg = r - g
    gb = g - b
    rb = r - b
    corners_v = [
        (float(rg[MASK_C4_00].mean()), float(gb[MASK_C4_00].mean()), float(y[MASK_C4_00].mean())),
        (float(rg[MASK_C4_01].mean()), float(gb[MASK_C4_01].mean()), float(y[MASK_C4_01].mean())),
        (float(rg[MASK_C4_10].mean()), float(gb[MASK_C4_10].mean()), float(y[MASK_C4_10].mean())),
        (float(rg[MASK_C4_11].mean()), float(gb[MASK_C4_11].mean()), float(y[MASK_C4_11].mean())),
    ]
    max_cd = 0.0
    for i in range(4):
        for j in range(i + 1, 4):
            d = abs(corners_v[i][0] - corners_v[j][0]) + abs(corners_v[i][1] - corners_v[j][1]) + 0.6 * abs(corners_v[i][2] - corners_v[j][2])
            if d > max_cd:
                max_cd = d
    f[55] = max(0.0, 1.0 - max_cd)

    # Angular Fourier Harmonic Descriptors (rotation-invariant magnitudes on ring 0.22..0.72)
    yr = y[MASK_R_FOURIER]
    yr_c = yr - float(yr.mean())
    denom = float(np.sqrt((yr_c * yr_c).mean())) + 0.03
    n_fr = float(len(yr_c))
    m1 = math.sqrt(float((yr_c * _COS1).sum()) ** 2 + float((yr_c * _SIN1).sum()) ** 2) / (n_fr * denom)
    m2 = math.sqrt(float((yr_c * _COS2).sum()) ** 2 + float((yr_c * _SIN2).sum()) ** 2) / (n_fr * denom)
    m3 = math.sqrt(float((yr_c * _COS3).sum()) ** 2 + float((yr_c * _SIN3).sum()) ** 2) / (n_fr * denom)
    m4 = math.sqrt(float((yr_c * _COS4).sum()) ** 2 + float((yr_c * _SIN4).sum()) ** 2) / (n_fr * denom)
    f[56] = m1
    f[57] = m2
    f[58] = m3
    f[59] = m4
    f[60] = (m2 + 0.01) / (m1 + m3 + 0.02)

    amax_e, aaniso, _, _, afill, acirc, ae1, ae2, aemin = _morph_stats(adap_metal)
    f[61] = aaniso
    f[62] = afill
    f[63] = acirc

    # Outer mask chroma environment (enables mask invariance AND wood/skin rejection)
    f[64] = float(rg[MASK_OUTER].mean())
    f[65] = float(gb[MASK_OUTER].mean())
    f[66] = float(rb[MASK_OUTER].mean())
    f[67] = float(((g > r + 0.04) & (g > b + 0.025) & MASK_OUTER).mean())
    f[68] = float(((r > g + 0.10) & (g < r * 0.62) & (b < r * 0.68) & MASK_OUTER).mean())
    f[69] = float(((b > r + 0.06) & (b > g + 0.02) & MASK_OUTER).mean())
    f[70] = float(((r > g + 0.04) & (g >= r * 0.56) & (g > b + 0.03)).mean())

    # Empty un-soldered brass/copper hole with dark drill cavity
    brass_ring = float(((r > g + 0.07) & (g > b + 0.05) & (y > 0.32) & MASK_RING_DONUT).mean())
    dark_hole = float(((y < 0.22) & MASK_CENTER22).mean())
    f[71] = brass_ring * dark_hole

    y50 = np.sort(y[_rad <= 0.50])
    f[72] = float(y50[int(len(y50) * 0.90)] - y50[int(len(y50) * 0.10)])
    f[73] = (float(y[MASK_CORE45].mean()) + 0.05) / (outer_luma + 0.05)

    # Rotation-invariant sorted exit fractions of adaptive metal + donut diff
    f[74] = ae1
    f[75] = ae2
    f[76] = aemin
    f[77] = float(adap_metal[MASK_RING_DONUT].mean()) - float(adap_metal[MASK_CENTER18].mean())

    # Cold matte roughness + Foreground-to-Outer L1 RGB Contrast
    f[78] = float(y[MASK_RING_DONUT].std()) / (float(y[MASK_RING_DONUT].mean()) + 0.05)
    f[79] = (
        abs(float(r[MASK_CORE45].mean()) - float(r[MASK_OUTER].mean()))
        + abs(float(g[MASK_CORE45].mean()) - float(g[MASK_OUTER].mean()))
        + abs(float(b[MASK_CORE45].mean()) - float(b[MASK_OUTER].mean()))
    ) / 3.0

    return np.nan_to_num(f, nan=0.0, posinf=1.0, neginf=0.0)


def extract_features_from_pil(im: Image.Image) -> np.ndarray:
    grid, aspect = resize_bilinear_32_from_pil(im)
    return extract_features_32x32(grid, aspect)
