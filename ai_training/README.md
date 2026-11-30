# Soldy AI Training Pipeline (`Soldy-Net-V7`)

Offline Python pipeline used to curate verified open-source THT/SMD solder joint patches (`PCBSPDefect`, `zhouyongbing`, `keremberke`, filtered `ParsaVictor`, purified `AndyLiu`, crisp `furkanulger`, `rltjr_bare_pcb`, and `dtd_negatives`), train the Two-Head Gate (`80->128->64->2` + 28 ExtraTrees) & 6-Class Classifier (`80->160->80->6` + 40 ExtraTrees), and export pure-Dart JSON weights to `assets/models/soldy_v7_model.json`.

## Scripts

- `soldy_features.py`: 80-dimensional domain-invariant extractor (synced with `SoldyV6FeatureExtractor` in `lib/services/ai/solder_model_engine.dart`).
- `soldy_proposal.py`: 7-channel Multi-Scale Integral Image Stage-1 proposal generator & chromatic PCB plausibility check (synced with `lib/services/ai/solder_localizer_service.dart`).
- `build_soldy_dataset.py`: Curates leak-free 7-class train/val splits strictly from verified sharp open-source datasets plus green copper trace/via & non-PCB hard negatives.
- `train_soldy_v7.py`: Trains the standardized Two-Head ensemble with multi-color mask hue augmentation (`red`/`blue`/`black`), exports JSON weights, and emits self-contained parity probe metadata.
- `test_v7_real_boards.py`: Evaluates end-to-end recall, defect match, bare-PCB false positives, and DTD non-PCB live/capture rejection across unseen held-out boards.

## Quick Run

```bash
pip install numpy pandas pillow scipy pyarrow
python build_soldy_dataset.py
python train_soldy_v7.py
python test_v7_real_boards.py
```
