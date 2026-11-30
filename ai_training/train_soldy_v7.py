"""
Train Soldy-Net-V7 Two-Head Hybrid Architecture on Purified Open-Source Data (`curated_v7`):
  - Head A (`gate`): Binary Solder Verifier (Solder Joint vs Non-Solder: bare pads,
    silkscreen, uncut wires, SMD component bodies, empty surfaces).
    Ensembles 2x Standardized MLP (80 -> 128 -> 64 -> 2) + 28 Depth-7 ExtraTrees.
  - Head B (`classifier`): 6-Class IPC Defect Classifier
    [PASS_NORMAL, D1_BRIDGE, D2_COLD, D3_INSUFFICIENT, D4_EXCESS, D5_PINHOLE].
    Ensembles 2x Standardized MLP (80 -> 160 -> 80 -> 6) + 40 Depth-8 ExtraTrees.

Exports:
  assets/models/soldy_v7_model.json
  assets/models/model_metadata.json
  assets/models/labels.txt
"""

import os
import csv
import json
import time
import math
from collections import Counter
import numpy as np
from PIL import Image

from soldy_features import FEATURE_COUNT, extract_features_from_pil

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
CURATED_ROOT = os.environ.get(
    'SOLDERLAB_CURATED_DIR',
    os.path.join(os.path.dirname(__file__), 'datasets', 'curated_v7'),
)
APP_MODELS = os.path.join(REPO_ROOT, 'assets', 'models')
CACHE_NPZ = os.path.join(CURATED_ROOT, 'features_v7_cache.npz')

CLASSES_7 = [
    'PASS_NORMAL',
    'D1_BRIDGE',
    'D2_COLD',
    'D3_INSUFFICIENT',
    'D4_EXCESS',
    'D5_PINHOLE',
    'NON_SOLDER',
]
DEFECT_CLASSES = CLASSES_7[:6]
NUM_DEFECT_CLASSES = len(DEFECT_CLASSES)


def synthesize_mask_hue(im: Image.Image, target: str) -> Image.Image | None:
    """
    Train-only domain augmentation: shift colored PCB solder mask (green/blue/red)
    to another real PCB solder mask hue (`red`, `blue`, `black`) while keeping
    neutral silver solder & amber/copper metal highlights untouched!
    """
    arr = np.asarray(im, dtype=np.float32)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    chroma = mx - mn
    sat = chroma / (mx + 1.0)

    # Identify solder mask background (dark or chromatic mask, non-silver)
    is_green = (g > r + 8.0) & (g > b + 5.0)
    is_blue = (b > r + 10.0) & (b > g + 3.0)
    is_red = (r > g + 22.0) & (g < r * 0.65)
    is_mask = (sat >= 0.18) & (is_green | is_blue | is_red)
    if int(is_mask.sum()) < 32:
        return None

    out = arr.copy()
    lum = (0.25 * r + 0.55 * g + 0.20 * b)[is_mask]
    if target == 'red':
        out[is_mask, 0] = np.clip(lum * 1.45 + 32.0, 0.0, 238.0)
        out[is_mask, 1] = np.clip(lum * 0.28 + 6.0, 0.0, 95.0)
        out[is_mask, 2] = np.clip(lum * 0.34 + 10.0, 0.0, 110.0)
    elif target == 'blue':
        out[is_mask, 0] = np.clip(lum * 0.30 + 6.0, 0.0, 100.0)
        out[is_mask, 1] = np.clip(lum * 0.55 + 12.0, 0.0, 145.0)
        out[is_mask, 2] = np.clip(lum * 1.42 + 30.0, 0.0, 238.0)
    elif target == 'black':
        out[is_mask, 0] = np.clip(lum * 0.42 + 8.0, 0.0, 68.0)
        out[is_mask, 1] = np.clip(lum * 0.44 + 9.0, 0.0, 72.0)
        out[is_mask, 2] = np.clip(lum * 0.46 + 10.0, 0.0, 76.0)
    else:
        return None
    return Image.fromarray(out.astype(np.uint8))


def adjust_exposure(im: Image.Image, gain: float) -> Image.Image:
    arr = np.asarray(im, dtype=np.float32) * gain
    return Image.fromarray(np.clip(arr, 0.0, 255.0).astype(np.uint8))


def load_or_extract_dataset(force_rebuild: bool = False):
    if os.path.exists(CACHE_NPZ) and not force_rebuild:
        d = np.load(CACHE_NPZ, allow_pickle=True)
        if d['X_train'].shape[1] == FEATURE_COUNT:
            print(f'Loaded cached features: train={d["X_train"].shape}, val={d["X_val"].shape}')
            return (
                d['X_train'], d['y_train'], list(d['src_train']),
                d['X_val'], d['y_val'], list(d['src_val']),
            )

    manifest = os.path.join(CURATED_ROOT, 'manifest.csv')
    X_tr, y_tr, s_tr = [], [], []
    X_va, y_va, s_va = [], [], []
    rows = list(csv.DictReader(open(manifest, 'r', encoding='utf-8')))
    t0 = time.time()

    for i, r in enumerate(rows):
        im = Image.open(r['path']).convert('RGB')
        feat = extract_features_from_pil(im)
        cid = int(r['class_id'])
        sp = r['split']
        src = r['source']

        if sp == 'train':
            X_tr.append(feat)
            y_tr.append(cid)
            s_tr.append(src)

            # Orientation invariance on PCB joints, trace/via HNs, and uncut wires
            do_rot = (
                cid in (0, 2, 3, 4, 5)
                or src in ('zhouyongbing', 'clean_uncut_wire', 'hn_trace_via', 'hn_bare_pcb')
                or src.startswith(('kb_', 'pcbsp_', 'andy_'))
            )
            if do_rot:
                for k_rot in (1, 2, 3):
                    X_tr.append(extract_features_from_pil(im.rotate(90 * k_rot, expand=True)))
                    y_tr.append(cid)
                    s_tr.append(src)
                if cid in (2, 3, 5) or src in ('zhouyongbing', 'clean_uncut_wire', 'kb_dry_join', 'hn_trace_via'):
                    X_tr.append(extract_features_from_pil(im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)))
                    y_tr.append(cid)
                    s_tr.append(src)

            # Multi-color PCB solder-mask invariance (so red/blue/black boards match green training accuracy!)
            if src.startswith(('pcbsp_', 'zhouyongbing', 'kb_', 'hn_bare_pcb', 'hn_trace_via')):
                for hue in ('red', 'blue', 'black'):
                    # Subsample black/blue slightly on huge sources to keep training balanced & crisp
                    if hue in ('blue', 'black') and (i % 2 != 0) and src not in ('zhouyongbing', 'hn_trace_via'):
                        continue
                    shifted = synthesize_mask_hue(im, hue)
                    if shifted is not None:
                        X_tr.append(extract_features_from_pil(shifted))
                        y_tr.append(cid)
                        s_tr.append(f'{src}_{hue}')

            # Exposure invariance on clean THT & rare defects
            if (cid in (0, 2, 3, 4, 5) and i % 3 == 0) or src in ('zhouyongbing', 'kb_dry_join', 'kb_short_ci'):
                gain = 0.84 if (i % 2 == 0) else 1.16
                X_tr.append(extract_features_from_pil(adjust_exposure(im, gain)))
                y_tr.append(cid)
                s_tr.append(src)
        else:
            X_va.append(feat)
            y_va.append(cid)
            s_va.append(src)

        if (i + 1) % 3000 == 0:
            print(f'  Extracted {i+1}/{len(rows)} rows ({time.time()-t0:.1f}s)')

    X_train = np.array(X_tr, dtype=np.float32)
    y_train = np.array(y_tr, dtype=np.int64)
    X_val = np.array(X_va, dtype=np.float32)
    y_val = np.array(y_va, dtype=np.int64)
    np.savez_compressed(
        CACHE_NPZ,
        X_train=X_train, y_train=y_train, src_train=np.array(s_tr),
        X_val=X_val, y_val=y_val, src_val=np.array(s_va),
    )
    print(f'Extracted V7 features in {time.time()-t0:.1f}s: train={X_train.shape}, val={X_val.shape}')
    return X_train, y_train, s_tr, X_val, y_val, s_va


class NumpyMLP:
    def __init__(self, in_dim: int, h1: int, h2: int, out_dim: int, seed: int = 42):
        rng = np.random.default_rng(seed)
        self.W1 = (rng.standard_normal((in_dim, h1)) * math.sqrt(2.0 / in_dim)).astype(np.float32)
        self.b1 = np.zeros(h1, dtype=np.float32)
        self.W2 = (rng.standard_normal((h1, h2)) * math.sqrt(2.0 / h1)).astype(np.float32)
        self.b2 = np.zeros(h2, dtype=np.float32)
        self.W3 = (rng.standard_normal((h2, out_dim)) * math.sqrt(2.0 / h2)).astype(np.float32)
        self.b3 = np.zeros(out_dim, dtype=np.float32)
        self.out_dim = out_dim

    def params(self):
        return [self.W1, self.b1, self.W2, self.b2, self.W3, self.b3]

    def set_params(self, state):
        self.W1, self.b1, self.W2, self.b2, self.W3, self.b3 = [x.copy() for x in state]

    def forward(self, X: np.ndarray, train: bool = False, drop_p: float = 0.14, rng=None):
        z1 = X @ self.W1 + self.b1
        a1 = np.maximum(0.0, z1)
        m1 = None
        if train and drop_p > 0.0:
            m1 = (rng.random(a1.shape, dtype=np.float32) >= drop_p).astype(np.float32) / (1.0 - drop_p)
            a1 = a1 * m1
        z2 = a1 @ self.W2 + self.b2
        a2 = np.maximum(0.0, z2)
        m2 = None
        if train and drop_p > 0.0:
            m2 = (rng.random(a2.shape, dtype=np.float32) >= drop_p).astype(np.float32) / (1.0 - drop_p)
            a2 = a2 * m2
        logits = a2 @ self.W3 + self.b3
        return logits, (X, z1, a1, m1, z2, a2, m2)

    @staticmethod
    def softmax(logits: np.ndarray) -> np.ndarray:
        mx = logits.max(axis=1, keepdims=True)
        e = np.exp(np.clip(logits - mx, -30.0, 30.0))
        return e / e.sum(axis=1, keepdims=True)

    def predict_proba(self, X: np.ndarray) -> np.ndarray:
        logits, _ = self.forward(X, train=False)
        return self.softmax(logits)


def train_mlp(
    X_tr, y_tr, sample_w, X_va, y_va, num_classes: int,
    h1: int, h2: int, seed: int = 42, epochs: int = 55, smooth: float = 0.03,
) -> NumpyMLP:
    rng = np.random.default_rng(seed)
    mlp = NumpyMLP(FEATURE_COUNT, h1, h2, num_classes, seed=seed)
    ps = mlp.params()
    m_adam = [np.zeros_like(p) for p in ps]
    v_adam = [np.zeros_like(p) for p in ps]
    step = 0
    best_score = -1.0
    best_state = [p.copy() for p in ps]

    probs_sample = sample_w / sample_w.sum()
    n = len(X_tr)
    batch_size = 256
    steps_per_epoch = max(60, min(320, n // batch_size))
    lr_max = 2.2e-3
    lr_min = 1.5e-4
    wd = 2.5e-4

    for ep in range(epochs):
        lr = lr_min + 0.5 * (lr_max - lr_min) * (1.0 + math.cos(math.pi * ep / epochs))
        for _ in range(steps_per_epoch):
            step += 1
            idx = rng.choice(n, size=batch_size, replace=True, p=probs_sample)
            xb = X_tr[idx]
            yb = y_tr[idx]
            logits, (x_in, z1, a1, d1, z2, a2, d2) = mlp.forward(xb, train=True, drop_p=0.14, rng=rng)
            pr = mlp.softmax(logits)
            target = np.full_like(pr, smooth / max(1, num_classes - 1))
            target[np.arange(batch_size), yb] = 1.0 - smooth
            dlogits = (pr - target) / batch_size

            gW3 = a2.T @ dlogits + wd * mlp.W3
            gb3 = dlogits.sum(axis=0)
            da2 = dlogits @ mlp.W3.T
            if d2 is not None:
                da2 = da2 * d2
            dz2 = da2 * (z2 > 0)
            gW2 = a1.T @ dz2 + wd * mlp.W2
            gb2 = dz2.sum(axis=0)
            da1 = dz2 @ mlp.W2.T
            if d1 is not None:
                da1 = da1 * d1
            dz1 = da1 * (z1 > 0)
            gW1 = x_in.T @ dz1 + wd * mlp.W1
            gb1 = dz1.sum(axis=0)

            for pi, (p, g) in enumerate(zip(ps, [gW1, gb1, gW2, gb2, gW3, gb3])):
                m_adam[pi] = 0.9 * m_adam[pi] + 0.1 * g
                v_adam[pi] = 0.999 * v_adam[pi] + 0.001 * (g * g)
                m_hat = m_adam[pi] / (1.0 - 0.9 ** step)
                v_hat = v_adam[pi] / (1.0 - 0.999 ** step)
                p -= lr * m_hat / (np.sqrt(v_hat) + 1e-8)

        vp = mlp.predict_proba(X_va)
        vpred = vp.argmax(axis=1)
        acc = float((vpred == y_va).mean())
        recalls = [float((vpred[y_va == c] == c).mean()) if (y_va == c).any() else 0.0 for c in range(num_classes)]
        bal_acc = float(np.mean(recalls))
        score = 0.50 * acc + 0.50 * bal_acc
        if score > best_score:
            best_score = score
            best_state = [p.copy() for p in ps]
        if (ep + 1) % 15 == 0 or ep == epochs - 1:
            print(f'  [MLP {num_classes}c seed={seed}] ep={ep+1:2d}/{epochs} acc={acc*100:.2f}% bal={bal_acc*100:.2f}%')

    mlp.set_params(best_state)
    return mlp


class ExtraTree:
    def __init__(self, num_classes: int, max_depth: int = 8, min_leaf: int = 8, seed: int = 0):
        self.num_classes = num_classes
        self.max_depth = max_depth
        self.min_leaf = min_leaf
        self.rng = np.random.default_rng(seed)

    def fit(self, X: np.ndarray, y: np.ndarray, w: np.ndarray):
        self.root = self._build(X, y, w, depth=0)

    def _build(self, X: np.ndarray, y: np.ndarray, w: np.ndarray, depth: int):
        counts = np.bincount(y, weights=w, minlength=self.num_classes).astype(np.float64)
        total_w = counts.sum()
        probs = (counts / max(1e-9, total_w)).astype(np.float32)
        if depth >= self.max_depth or len(y) < self.min_leaf or (counts > 0).sum() <= 1:
            return {'leaf': True, 'p': np.round(probs, 4).tolist()}

        gini_parent = 1.0 - float(((counts / max(1e-9, total_w)) ** 2).sum())
        best_gain = 0.0
        best_feat = -1
        best_thr = 0.0
        best_left_mask = None

        feats = self.rng.choice(FEATURE_COUNT, size=min(18, FEATURE_COUNT), replace=False)
        for fi in feats:
            col = X[:, fi]
            cmin, cmax = float(col.min()), float(col.max())
            if cmax - cmin < 1e-6:
                continue
            thrs = np.unique(np.quantile(col, [0.20, 0.40, 0.60, 0.80]))
            for thr in thrs:
                lm = col <= thr
                nl = int(lm.sum())
                nr = len(y) - nl
                if nl < 3 or nr < 3:
                    continue
                lc = np.bincount(y[lm], weights=w[lm], minlength=self.num_classes)
                rc = counts - lc
                lw, rw = lc.sum(), total_w - lc.sum()
                if lw <= 1e-9 or rw <= 1e-9:
                    continue
                gl = 1.0 - float(((lc / lw) ** 2).sum())
                gr = 1.0 - float(((rc / rw) ** 2).sum())
                gain = gini_parent - (lw * gl + rw * gr) / total_w
                if gain > best_gain:
                    best_gain = gain
                    best_feat = int(fi)
                    best_thr = float(thr)
                    best_left_mask = lm

        if best_feat < 0 or best_gain < 1e-5:
            return {'leaf': True, 'p': np.round(probs, 4).tolist()}

        left = self._build(X[best_left_mask], y[best_left_mask], w[best_left_mask], depth + 1)
        rm = ~best_left_mask
        right = self._build(X[rm], y[rm], w[rm], depth + 1)
        return {'leaf': False, 'f': best_feat, 't': round(best_thr, 5), 'l': left, 'r': right}

    def predict_proba(self, X: np.ndarray) -> np.ndarray:
        out = np.zeros((len(X), self.num_classes), dtype=np.float32)
        self._eval_batch(self.root, X, np.arange(len(X)), out)
        return out

    def _eval_batch(self, node, X, idx, out):
        if len(idx) == 0:
            return
        if node['leaf']:
            out[idx] = node['p']
            return
        lm = X[idx, node['f']] <= node['t']
        self._eval_batch(node['l'], X, idx[lm], out)
        self._eval_batch(node['r'], X, idx[~lm], out)


def build_forest(X_tr, y_tr, sample_w, num_classes: int, n_trees: int, max_depth: int, seed_base: int = 1000):
    t0 = time.time()
    rng = np.random.default_rng(seed_base)
    n = len(X_tr)
    p_samp = sample_w / sample_w.sum()
    trees = []
    boot_n = min(10000, max(4000, n))
    for ti in range(n_trees):
        bidx = rng.choice(n, size=boot_n, replace=True, p=p_samp)
        tree = ExtraTree(num_classes=num_classes, max_depth=max_depth, min_leaf=8, seed=seed_base + ti)
        tree.fit(X_tr[bidx], y_tr[bidx], np.ones(len(bidx), dtype=np.float32))
        trees.append(tree)
    print(f'  Built {n_trees} ExtraTrees ({num_classes}c depth={max_depth}) in {time.time()-t0:.1f}s')
    return trees


def flatten_tree(node) -> list:
    nodes = []
    def emit(nd):
        idx = len(nodes)
        if nd['leaf']:
            nodes.append([1] + nd['p'])
        else:
            nodes.append(None)
            li = emit(nd['l'])
            ri = emit(nd['r'])
            nodes[idx] = [0, nd['f'], nd['t'], li, ri]
        return idx
    emit(node)
    return nodes


def eval_cm(y_true, probs, names, label):
    pred = probs.argmax(axis=1)
    acc = float((pred == y_true).mean())
    nc = len(names)
    cm = np.zeros((nc, nc), dtype=np.int64)
    for yt, yp in zip(y_true, pred):
        cm[yt, yp] += 1
    print(f'\n=== {label} (N={len(y_true)}, Acc={acc*100:.2f}%) ===')
    f1s = []
    for c, cname in enumerate(names):
        tp = int(cm[c, c])
        fn = int(cm[c, :].sum() - tp)
        fp = int(cm[:, c].sum() - tp)
        prec = tp / max(1, tp + fp)
        rec = tp / max(1, tp + fn)
        f1 = 2 * prec * rec / max(1e-9, prec + rec)
        f1s.append(f1)
        print(f'  {cname:16s} | n={int(cm[c,:].sum()):4d} | Prec={prec*100:5.1f}% | Rec={rec*100:5.1f}% | F1={f1*100:5.1f}%')
    mf1 = float(np.mean(f1s))
    print(f'Macro-F1: {mf1*100:.2f}%\nConfusion Matrix:\n{cm}')
    return acc, mf1


def main():
    X_tr, y_tr, s_tr, X_va, y_va, s_va = load_or_extract_dataset(force_rebuild=True)

    mean = X_tr.mean(axis=0)
    std = np.maximum(X_tr.std(axis=0), 1e-4)
    X_tr_z = ((X_tr - mean) / std).astype(np.float32)
    X_va_z = ((X_va - mean) / std).astype(np.float32)

    # ==========================================================================
    # HEAD A: BINARY SOLDER GATE (0 = NON_SOLDER, 1 = REAL_SOLDER)
    # ==========================================================================
    print('\n>>> TRAINING HEAD A: Binary Solder Gate (Non-Solder vs Real Solder) <<<')
    yg_tr = (y_tr != 6).astype(np.int64)
    yg_va = (y_va != 6).astype(np.int64)

    g_cnt = np.bincount(yg_tr, minlength=2).astype(np.float64)
    gw = (g_cnt.max() / np.maximum(1.0, g_cnt))[yg_tr]
    for i, src in enumerate(s_tr):
        if yg_tr[i] == 0:
            if 'hn_trace_via' in src or 'hn_bare_pcb' in src:
                gw[i] *= 1.95
            elif any(k in src for k in ('hn_dtd_surface', 'pcbsp_empty_hole', 'clean_uncut_wire', 'flat_surface')):
                gw[i] *= 1.75
        else:
            if any(k in src for k in ('zhouyongbing', 'pcbsp_', 'kb_')):
                gw[i] *= 1.50

    g_mlp1 = train_mlp(X_tr_z, yg_tr, gw, X_va_z, yg_va, num_classes=2, h1=128, h2=64, seed=101, epochs=45)
    g_mlp2 = train_mlp(X_tr_z, yg_tr, gw, X_va_z, yg_va, num_classes=2, h1=128, h2=64, seed=202, epochs=45)
    pg_mlp = 0.5 * g_mlp1.predict_proba(X_va_z) + 0.5 * g_mlp2.predict_proba(X_va_z)
    g_forest = build_forest(X_tr, yg_tr, gw, num_classes=2, n_trees=28, max_depth=7, seed_base=500)
    pg_rf = np.mean([t.predict_proba(X_va) for t in g_forest], axis=0)

    best_gw, best_gf1, best_gthr = 0.72, -1.0, 0.45
    for w_g in (0.60, 0.72, 0.80):
        blend = w_g * pg_mlp + (1.0 - w_g) * pg_rf
        for thr in np.linspace(0.42, 0.54, 7):
            pr_pos = blend[:, 1] >= thr
            tp = int(((yg_va == 1) & pr_pos).sum())
            fp = int(((yg_va == 0) & pr_pos).sum())
            fn = int(((yg_va == 1) & (~pr_pos)).sum())
            prec = tp / max(1, tp + fp)
            rec = tp / max(1, tp + fn)
            f1 = 2 * prec * rec / max(1e-9, prec + rec)
            # Balance VAL gate precision and real-board recall (~0.45 avoids missing tight low-contrast cones)
            obj = f1 - 0.12 * (fp / max(1, int((yg_va == 0).sum()))) - 0.15 * max(0.0, thr - 0.46)
            if obj > best_gf1:
                best_gf1 = obj
                best_gw = w_g
                best_gthr = float(thr)

    pg_final = best_gw * pg_mlp + (1.0 - best_gw) * pg_rf
    eval_cm(yg_va, np.stack([1.0 - (pg_final[:, 1] >= best_gthr), pg_final[:, 1] >= best_gthr], axis=1), ['NON_SOLDER', 'SOLDER'], f'HEAD A SOLDER GATE (w={best_gw:.2f}, thr={best_gthr:.2f})')

    # Breakdown of Non-Solder False-Positive rate per hard-negative domain on VAL
    ns_idx = np.where(yg_va == 0)[0]
    for src in sorted(set(s_va[i] for i in ns_idx)):
        sub = [i for i in ns_idx if s_va[i] == src]
        fp_rate = float((pg_final[sub, 1] >= best_gthr).mean())
        print(f'  Non-Solder VAL [{src:22s}] n={len(sub):4d} -> Reject={(1-fp_rate)*100:5.1f}% (FP={fp_rate*100:4.1f}%)')

    # ==========================================================================
    # HEAD B: 6-CLASS SOLDER DEFECT CLASSIFIER (ONLY SOLDER JOINTS 0..5)
    # ==========================================================================
    print('\n>>> TRAINING HEAD B: 6-Class Solder Defect Classifier <<<')
    s_mask_tr = y_tr < 6
    s_mask_va = y_va < 6
    Xc_tr, yc_tr, sc_tr = X_tr[s_mask_tr], y_tr[s_mask_tr], [s_tr[i] for i in np.where(s_mask_tr)[0]]
    Xc_va, yc_va = X_va[s_mask_va], y_va[s_mask_va]

    mean_c = Xc_tr.mean(axis=0)
    std_c = np.maximum(Xc_tr.std(axis=0), 1e-4)
    Xc_tr_z = ((Xc_tr - mean_c) / std_c).astype(np.float32)
    Xc_va_z = ((Xc_va - mean_c) / std_c).astype(np.float32)

    cnt_c = np.bincount(yc_tr, minlength=NUM_DEFECT_CLASSES).astype(np.float64)
    w_cls = (cnt_c.max() / np.maximum(1.0, cnt_c)) ** 0.58
    cw = w_cls[yc_tr].astype(np.float64)
    for i, src in enumerate(sc_tr):
        if any(k in src for k in ('zhouyongbing', 'kb_')):
            cw[i] *= 1.85  # Protect crisp multi-joint real boards from giant single pools
        if yc_tr[i] == 0 and any(k in src for k in ('pcbsp_', 'zhouyongbing')):
            cw[i] *= 1.35

    c_mlp1 = train_mlp(Xc_tr_z, yc_tr, cw, Xc_va_z, yc_va, num_classes=NUM_DEFECT_CLASSES, h1=160, h2=80, seed=42, epochs=60)
    c_mlp2 = train_mlp(Xc_tr_z, yc_tr, cw, Xc_va_z, yc_va, num_classes=NUM_DEFECT_CLASSES, h1=160, h2=80, seed=1337, epochs=60)
    pc_mlp = 0.5 * c_mlp1.predict_proba(Xc_va_z) + 0.5 * c_mlp2.predict_proba(Xc_va_z)
    c_forest = build_forest(Xc_tr, yc_tr, cw, num_classes=NUM_DEFECT_CLASSES, n_trees=40, max_depth=8, seed_base=1000)
    pc_rf = np.mean([t.predict_proba(Xc_va) for t in c_forest], axis=0)

    best_cw, best_cmf1, best_cacc = 0.72, -1.0, 0.0
    for w_c in (0.55, 0.65, 0.72, 0.80):
        bl = w_c * pc_mlp + (1.0 - w_c) * pc_rf
        pred = bl.argmax(axis=1)
        acc = float((pred == yc_va).mean())
        f1s = []
        for c in range(NUM_DEFECT_CLASSES):
            tp = int(((yc_va == c) & (pred == c)).sum())
            fp = int(((yc_va != c) & (pred == c)).sum())
            fn = int(((yc_va == c) & (pred != c)).sum())
            pr = tp / max(1, tp + fp)
            rc = tp / max(1, tp + fn)
            f1s.append(2 * pr * rc / max(1e-9, pr + rc))
        mf1 = float(np.mean(f1s))
        if 0.5 * acc + 0.5 * mf1 > 0.5 * best_cacc + 0.5 * best_cmf1:
            best_cw, best_cacc, best_cmf1 = w_c, acc, mf1

    pc_final = best_cw * pc_mlp + (1.0 - best_cw) * pc_rf
    c_acc, c_mf1 = eval_cm(yc_va, pc_final, DEFECT_CLASSES, f'HEAD B DEFECT CLASSIFIER (w_mlp={best_cw:.2f})')

    # Save 32x32 parity probe vector from first real VAL sample for Dart bit-parity test
    val_rows = [r for r in csv.DictReader(open(os.path.join(CURATED_ROOT, 'manifest.csv'), 'r', encoding='utf-8')) if r['split'] == 'val']
    probe_im = Image.open(val_rows[0]['path']).convert('RGB')
    probe_feat = extract_features_from_pil(probe_im)
    probe_gate = float((best_gw * (0.5 * g_mlp1.predict_proba(((probe_feat - mean) / std)[None, :]) + 0.5 * g_mlp2.predict_proba(((probe_feat - mean) / std)[None, :])) + (1.0 - best_gw) * np.mean([t.predict_proba(probe_feat[None, :]) for t in g_forest], axis=0))[0, 1])

    os.makedirs(APP_MODELS, exist_ok=True)
    artifact = {
        'model_name': 'Soldy-Net-V7',
        'version': '7.0.0',
        'feature_count': FEATURE_COUNT,
        'classes': CLASSES_7,
        'defect_classes': DEFECT_CLASSES,
        'gate': {
            'classes': ['NON_SOLDER', 'SOLDER'],
            'mlp_weight': round(float(best_gw), 4),
            'threshold': round(float(best_gthr), 4),
            'scaler_mean': np.round(mean, 6).tolist(),
            'scaler_std': np.round(std, 6).tolist(),
            'mlps': [
                {
                    'W1': np.round(m.W1, 5).tolist(), 'b1': np.round(m.b1, 5).tolist(),
                    'W2': np.round(m.W2, 5).tolist(), 'b2': np.round(m.b2, 5).tolist(),
                    'W3': np.round(m.W3, 5).tolist(), 'b3': np.round(m.b3, 5).tolist(),
                }
                for m in (g_mlp1, g_mlp2)
            ],
            'trees': [flatten_tree(t.root) for t in g_forest],
        },
        'classifier': {
            'classes': DEFECT_CLASSES,
            'mlp_weight': round(float(best_cw), 4),
            'scaler_mean': np.round(mean_c, 6).tolist(),
            'scaler_std': np.round(std_c, 6).tolist(),
            'mlps': [
                {
                    'W1': np.round(m.W1, 5).tolist(), 'b1': np.round(m.b1, 5).tolist(),
                    'W2': np.round(m.W2, 5).tolist(), 'b2': np.round(m.b2, 5).tolist(),
                    'W3': np.round(m.W3, 5).tolist(), 'b3': np.round(m.b3, 5).tolist(),
                }
                for m in (c_mlp1, c_mlp2)
            ],
            'trees': [flatten_tree(t.root) for t in c_forest],
        },
    }

    v7_path = os.path.join(APP_MODELS, 'soldy_v7_model.json')
    with open(v7_path, 'w', encoding='utf-8') as f:
        json.dump(artifact, f, separators=(',', ':'))
    print(f'\nExported Soldy-Net-V7 model to {v7_path} ({os.path.getsize(v7_path)/1024:.1f} KB)')

    with open(os.path.join(APP_MODELS, 'labels.txt'), 'w', encoding='utf-8') as f:
        for c in CLASSES_7:
            f.write(c + '\n')

    meta = {
        'model_name': 'Soldy-Net-V7',
        'model_version': '7.0.0',
        'architecture': 'Two-Head Soldy-Net-V7: Gate (80->128->64->2 + 28 ET) + Classifier (80->160->80->6 + 40 ET)',
        'classes': CLASSES_7,
        'feature_count': FEATURE_COUNT,
        'gate_threshold': round(float(best_gthr), 4),
        'held_out_defect_accuracy': round(c_acc * 100.0, 2),
        'held_out_defect_macro_f1': round(c_mf1 * 100.0, 2),
        'train_samples': int(len(X_tr)),
        'val_samples': int(len(X_va)),
        'artifact_file': 'assets/models/soldy_v7_model.json',
        'parity_probe': {
            'solder_gate_prob': round(probe_gate, 5),
            'first_8_features': np.round(probe_feat[:8], 5).tolist(),
        },
    }
    with open(os.path.join(APP_MODELS, 'model_metadata.json'), 'w', encoding='utf-8') as f:
        json.dump(meta, f, indent=2)


if __name__ == '__main__':
    main()
