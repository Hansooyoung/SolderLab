"""
Multi-Scale Integral-Image Proposal Generator for Soldy-Net-V7.
Must stay 100% aligned with lib/services/ai/solder_localizer_service.dart!
Captures both shiny silver fillets and matte conical THT solder joints across
scales (~4%..24% of min dimension), suppressing flat scenes & pure silkscreen text.
"""

import numpy as np
from PIL import Image


def _integral(a: np.ndarray) -> np.ndarray:
    pad = np.zeros((a.shape[0] + 1, a.shape[1] + 1), dtype=np.float64)
    pad[1:, 1:] = a.cumsum(axis=0).cumsum(axis=1)
    return pad


def _box_sum_clipped(ii: np.ndarray, y1: np.ndarray, x1: np.ndarray, y2: np.ndarray, x2: np.ndarray, h: int, w: int):
    cy1 = np.clip(y1, 0, h)
    cy2 = np.clip(y2, 0, h)
    cx1 = np.clip(x1, 0, w)
    cx2 = np.clip(x2, 0, w)
    area = np.maximum(1, (cy2 - cy1) * (cx2 - cx1))
    val = ii[cy2, cx2] - ii[cy1, cx2] - ii[cy2, cx1] + ii[cy1, cx1]
    return val, area


def check_pcb_plausibility(rgb_arr: np.ndarray) -> bool:
    """
    Fast chromatic & structural PCB board plausibility check used primarily for
    live preview and extreme non-PCB clutter guards (wood desk, plain white wall).
    """
    r = rgb_arr[:, :, 0]
    g = rgb_arr[:, :, 1]
    b = rgb_arr[:, :, 2]
    y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    chroma = mx - mn

    green_pcb = (g > r + 10.0) & (g > b + 6.0)
    blue_pcb = (b > r + 18.0) & (b > g + 6.0) & (g < b * 0.90)
    # Crimson/red solder mask strictly separated from peach skin & warm wood (g < 0.62*r)
    red_pcb = (r > 70.0) & ((r - g) > 28.0) & (g < r * 0.62) & (b < r * 0.68)
    yellow_pcb = (r > 120.0) & (g > 105.0) & (b < g * 0.60)
    bright_bg = float(((y > 195.0) & (chroma < 30.0)).mean())
    chromatic_pcb = float((green_pcb | blue_pcb | red_pcb | yellow_pcb).mean())
    if chromatic_pcb >= 0.08 and (bright_bg < 0.45 or chromatic_pcb >= 0.20):
        return True

    # Matte black/charcoal PCB fallback: requires very dark board pixels PLUS crisp bright neutral metallic features
    dark_mask = float(((y < 62.0) & (chroma < 22.0)).mean())
    glint_mask = float(((y > 165.0) & (chroma < 32.0)).mean())
    if dark_mask >= 0.22 and 0.004 <= glint_mask <= 0.24 and bright_bg < 0.40:
        return True

    return False


def propose_solder_candidates(
    im: Image.Image,
    work_max: int = 512,
    max_cands: int = 110,
    is_live: bool = False,
) -> list[tuple[float, float, float, float, float]]:
    """
    Returns list of (cx, cy, w, h, score) normalized in [0, 1].
    """
    im_rgb = im.convert('RGB')
    w, h = im_rgb.size
    sc = min(1.0, work_max / max(1, max(w, h)))
    nw = max(48, int(w * sc))
    nh = max(48, int(h * sc))
    arr = np.asarray(im_rgb.resize((nw, nh), Image.Resampling.BILINEAR), dtype=np.float64)

    # In live viewfinder mode, reject obvious flat/wood/wall non-PCB scenes immediately
    if is_live and not check_pcb_plausibility(arr):
        return []

    r_ch, g_ch, b_ch = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    y_ch = 0.2126 * r_ch + 0.7152 * g_ch + 0.0722 * b_ch
    chroma = np.maximum(np.maximum(r_ch, g_ch), b_ch) - np.minimum(np.minimum(r_ch, g_ch), b_ch)

    metal_norm = np.clip(y_ch - 1.25 * chroma, 0.0, 255.0)
    cone_mid = ((y_ch >= 42.0) & (y_ch <= 210.0) & (chroma <= 45.0)).astype(np.float64)
    glint = ((y_ch >= 150.0) & (chroma <= 44.0)).astype(np.float64)
    silk_white = ((y_ch >= 205.0) & (chroma <= 26.0)).astype(np.float64)

    grad_xy = np.zeros_like(y_ch)
    grad_xy[1:-1, 1:-1] = np.abs(y_ch[1:-1, 2:] - y_ch[1:-1, :-2]) + np.abs(y_ch[2:, 1:-1] - y_ch[:-2, 1:-1])
    high_freq = (grad_xy > 75.0).astype(np.float64)

    ii_y = _integral(y_ch)
    ii_y2 = _integral(y_ch * y_ch)
    ii_m = _integral(metal_norm)
    ii_cone = _integral(cone_mid)
    ii_g = _integral(glint)
    ii_silk = _integral(silk_white)
    ii_hf = _integral(high_freq)

    scale_base = min(nw, nh)
    radii = [
        max(4, int(round(scale_base * f_r)))
        for f_r in (0.020, 0.030, 0.043, 0.061, 0.086, 0.118)
    ]
    # Deduplicate integer radii while preserving ascending order
    radii = sorted(set(radii))

    cands: list[tuple[float, int, int, int]] = []
    for rad in radii:
        out_r = max(rad + 3, int(round(rad * 1.55)))
        step = max(3, rad // 3)
        em = max(5, int(round(rad * 0.75)))
        if nw <= em * 2 or nh <= em * 2:
            continue
        yy, xx = np.meshgrid(np.arange(em, nh - em, step), np.arange(em, nw - em, step), indexing='ij')

        y_sum_in, in_area = _box_sum_clipped(ii_y, yy - rad, xx - rad, yy + rad, xx + rad, nh, nw)
        y2_sum_in, _ = _box_sum_clipped(ii_y2, yy - rad, xx - rad, yy + rad, xx + rad, nh, nw)
        m_sum_in, _ = _box_sum_clipped(ii_m, yy - rad, xx - rad, yy + rad, xx + rad, nh, nw)
        g_in, _ = _box_sum_clipped(ii_g, yy - rad, xx - rad, yy + rad, xx + rad, nh, nw)
        silk_sum, _ = _box_sum_clipped(ii_silk, yy - rad, xx - rad, yy + rad, xx + rad, nh, nw)
        hf_sum, _ = _box_sum_clipped(ii_hf, yy - rad, xx - rad, yy + rad, xx + rad, nh, nw)

        c_rad = max(3, int(round(rad * 0.65)))
        cone_sum, c_area = _box_sum_clipped(ii_cone, yy - c_rad, xx - c_rad, yy + c_rad, xx + c_rad, nh, nw)

        y_in = y_sum_in / in_area
        std_in = np.sqrt(np.maximum(0.0, y2_sum_in / in_area - y_in * y_in))
        m_in = m_sum_in / in_area
        cone_c = cone_sum / c_area
        silk_c = silk_sum / in_area
        hf_in = hf_sum / in_area

        y_tot, tot_area = _box_sum_clipped(ii_y, yy - out_r, xx - out_r, yy + out_r, xx + out_r, nh, nw)
        m_tot, _ = _box_sum_clipped(ii_m, yy - out_r, xx - out_r, yy + out_r, xx + out_r, nh, nw)
        out_area = np.maximum(1, tot_area - in_area)
        y_out = (y_tot - y_sum_in) / out_area
        m_out = (m_tot - m_sum_in) / out_area

        y_t_s, at = _box_sum_clipped(ii_y, yy - out_r, xx - rad, yy - rad, xx + rad, nh, nw)
        y_b_s, ab = _box_sum_clipped(ii_y, yy + rad, xx - rad, yy + out_r, xx + rad, nh, nw)
        y_l_s, al = _box_sum_clipped(ii_y, yy - rad, xx - out_r, yy + rad, xx - rad, nh, nw)
        y_r_s, ar = _box_sum_clipped(ii_y, yy - rad, xx + rad, yy + rad, xx + out_r, nh, nw)
        m_t_s, _ = _box_sum_clipped(ii_m, yy - out_r, xx - rad, yy - rad, xx + rad, nh, nw)
        m_b_s, _ = _box_sum_clipped(ii_m, yy + rad, xx - rad, yy + out_r, xx + rad, nh, nw)
        m_l_s, _ = _box_sum_clipped(ii_m, yy - rad, xx - out_r, yy + rad, xx - rad, nh, nw)
        m_r_s, _ = _box_sum_clipped(ii_m, yy - rad, xx + rad, yy + rad, xx + out_r, nh, nw)

        y_t, y_b, y_l, y_r = y_t_s / at, y_b_s / ab, y_l_s / al, y_r_s / ar
        m_t, m_b, m_l, m_r = m_t_s / at, m_b_s / ab, m_l_s / al, m_r_s / ar

        enc_m = (
            ((m_in - m_t) > 4.0).astype(np.int32)
            + ((m_in - m_b) > 4.0).astype(np.int32)
            + ((m_in - m_l) > 4.0).astype(np.int32)
            + ((m_in - m_r) > 4.0).astype(np.int32)
        )
        enc_d = (
            ((y_t - y_in) > 8.0).astype(np.int32)
            + ((y_b - y_in) > 8.0).astype(np.int32)
            + ((y_l - y_in) > 8.0).astype(np.int32)
            + ((y_r - y_in) > 8.0).astype(np.int32)
        )
        enclosure = np.maximum(enc_m, enc_d)

        step_edge = np.maximum(np.abs(y_l - y_r), np.abs(y_t - y_b))
        # Use brightness inversion ONLY for dark holes/craters; bright solder must lead in neutral metal_norm
        dom_c = np.maximum(m_in - m_out, np.maximum(0.0, y_out - y_in) * 0.72)
        silk_pen = np.where((hf_in > 0.20) & (cone_c < 0.24) & (silk_c > 0.08), 38.0, 0.0)
        score = (
            dom_c
            + np.minimum(24.0, std_in * 0.35)
            + cone_c * 24.0
            + np.minimum(12.0, g_in * 1.2)
            + np.log(max(1.0, rad / max(4.0, radii[0]))) * 4.5
            - 0.45 * step_edge
            - silk_pen
        )

        valid = (enclosure >= 2) & (std_in >= 9.0) & (dom_c >= 5.5) & (y_in >= 24.0) & (score > 13.0)
        for iy, ix in zip(*np.where(valid)):
            cands.append((float(score[iy, ix]), int(xx[iy, ix]), int(yy[iy, ix]), rad))

    cands.sort(reverse=True, key=lambda t: t[0])
    kept: list[tuple[float, int, int, int]] = []
    for sc_val, cx, cy, rad in cands:
        if any((cx - kx) ** 2 + (cy - ky) ** 2 < (0.78 * (rad + kr)) ** 2 for _, kx, ky, kr in kept):
            continue
        kept.append((sc_val, cx, cy, rad))
        if len(kept) >= max_cands:
            break

    return [
        (
            cx / nw,
            cy / nh,
            min(0.45, (2.0 * rad * 1.32) / nw),
            min(0.45, (2.0 * rad * 1.32) / nh),
            sc_val,
        )
        for sc_val, cx, cy, rad in kept
    ]
