# Material segmentation training

Status: dataset preparation is implemented; no fine-tuned model or accuracy claim exists yet. The Flutter app still performs no video inference. YOLO segmentation outlines material; volume, density and weight calibration are separate work.

## 1. Prepare and label footage

Use Python 3.11 in an isolated environment. Training dependencies are intentionally separate from Flutter:

```powershell
py -3.11 -m venv .venv-ml
.venv-ml\Scripts\python -m pip install -r ml/requirements.txt
.venv-ml\Scripts\python ml/pipeline.py extract --video "C:\path\belt.mp4" --output ml/data/session-01 --every 2
```

Open `ml/data/session-01/annotate.html` in a browser. Images are embedded in this page, so it works without a server or internet. Click vertices around the visible material boundary, finish each polygon, then approve the frame. Use separate polygons for disconnected regions. Outline the material, not the belt edges, machinery or the entire camera image. Distinguish residue from the target load consistently. Exclude frames whose boundary cannot be identified; do not guess hidden material height.

Every sampled frame needs an explicit decision: material polygons, empty belt, or exclude. Empty labels are valid only when no target material is visible. Download regularly to avoid losing edits. Resume from a downloaded JSON if needed. Save the finished file as `annotations.json` beside that session's `manifest.json`; leave the `images` folder intact. Downloading into a different folder does not automatically update the session.

Preparation only needs OpenCV. The initial local sample contains 23 unlabelled frames sampled every two seconds from the supplied 44.4-second clip. It remains a low-resolution phone recording of a monitor; direct fixed-camera video is preferable for training.

## 2. Collect independent runs

At least one separately recorded and labelled validation run is required. Multiple representative training runs and a third held-out test run are preferable. Include different load levels, empty belt, relevant lighting and material conditions. Keep camera setup consistent with the app's intended use.

Do not split neighboring frames from one recording between training and validation. The pipeline groups by source video SHA-256 and rejects repeated recordings or duplicate extracted images. Splitting one source video into multiple files can bypass source-file hashing; manually keep those files in the same split.

```powershell
.venv-ml\Scripts\python ml/pipeline.py build --train ml/data/session-01 --val ml/data/session-02 --output ml/data/dataset-v1
```

You can pass multiple session folders after each split option and optionally add `--test ml/data/session-03`. The builder validates reviews, class-0 segmentation polygons, normalized coordinates, image integrity and split separation before writing YOLO images/labels, dataset.yaml and provenance.json. Existing output folders are never overwritten. The only class is `material`.

## 3. Fine-tune pretrained YOLO

```powershell
.venv-ml\Scripts\python ml/pipeline.py train --data ml/data/dataset-v1/dataset.yaml --output ml/runs/material-v1 --device cpu --epochs 100 --batch 4
```

Default pretrained checkpoint: `yolo26n-seg.pt`. Initial weight/dependency downloads need internet; subsequent local training can use cached weights or a local `--model` path. Use `--device 0` with a compatible CUDA PyTorch installation for an NVIDIA GPU. CPU training works but may be slow. This pipeline does not launch a paid cloud training job.

It records a seeded training run, best weights, validation segmentation metrics and a provenance manifest. Augmentation that creates artificial pile layouts is disabled by default (mosaic and flips). Evaluate mask precision/recall and mAP on independent runs and visually inspect masks, especially empty-belt false positives. Do not equate segmentation mAP with weight accuracy. The held-out test split is reserved for final evaluation and is not automatically used for tuning.

## 4. Mobile export after validation

On a supported Linux/Python environment install the LiteRT export dependencies:

```sh
python -m pip install 'ultralytics[export-litert]==8.4.234'
python ml/pipeline.py export --weights ml/runs/material-v1/weights/best.pt
```

This exports a segmentation `.tflite` file. Validate exported-model parity and target-phone latency before bundling it into Flutter. Preprocessing, output decoding, masks, camera calibration and flow integration still need app implementation. Material height cannot be recovered from a segmentation mask alone. A depth/profile method or independently calibrated load estimator is required before estimating tonnes/hour from video.

## Checks

```sh
python -m unittest discover -s ml -p 'test_*.py' -v
```

GitHub runs these dataset tests without GPU, model downloads or private footage. It does not retrain on each push. Footage, annotations, generated datasets, checkpoints and exports remain local and are ignored by Git. The ML dependency uses Ultralytics licensing; select the appropriate distribution license before bundling trained weights in a distributed app.

References: [segmentation format](https://docs.ultralytics.com/datasets/segment/), [segmentation training](https://docs.ultralytics.com/reference/models/yolo/segment/train/), [LiteRT export](https://docs.ultralytics.com/integrations/litert).
