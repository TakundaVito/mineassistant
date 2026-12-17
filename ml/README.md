# Pendulum feeder: polygon and box annotation

## Kamativi measurements

The operator's current measurements are recorded in [config/kamativi.json](../config/kamativi.json). Roller centres are 1.20 m apart. The reported platform width is 88.5 with unit unconfirmed; the actual belt is narrower. Belt speed, belt width, density and camera calibration remain unset. This reference profile is not yet loaded by the Flutter app and does not enable video-derived throughput.

A local inspection of the supplied 368 × 496 loaded-belt recording around 8–10 seconds confirms phone/screen framing movement as well as ore movement. No reliable numerical transit time was established between confirmed roller reference lines. Do not substitute screen motion or feeder frequency for measured belt speed. To calibrate from a later video, identify two corresponding belt cross-sections at roller centres and track the same material feature crossing both. Verify that playback is real-time before using its timestamps. Belt speed is 1.20 m divided by that measured transit time, subject to tracking and perspective uncertainty.

Annotations support both YOLO object detection and segmentation, with fixed class IDs:

| ID | Class | What to box |
|---|---|---|
| 0 | empty_belt | Bare belt sections with no meaningful ore, including completely empty local gaps. If the entire visible belt is empty, box the visible belt surface once. |
| 1 | load | Each clearly loaded ore pile, tightly bounded. |
| 2 | partial_load | Sparse/low ore patches or residue between piles. |

Different classes can appear in separate belt sections in one frame. Do not box the same region twice with conflicting labels. Keep the distinction between load and partial load consistent; decide an operational threshold from site examples before labelling a large dataset. Boxes represent visible regions, not the hidden volume beneath them.

## Offline annotation

Use Polygon mode to click as many boundary points as needed, then Finish polygon. Drag existing vertices to resize/reshape the outline. Add/remove selected vertices with the buttons. Self-crossing or zero-area outlines are rejected. Box mode remains available for dragging rectangles. Select/edit a shape using its row below the image. Approve only after every visible target region has been reviewed; exclude ambiguous frames. Download annotations.json regularly and put it beside that recording's manifest.json. The backward-compatible `beltflow-boxes-v2` JSON stores optional polygon vertices and their bounding box. Previous three-class box labels can be resumed. The original single-class polygon format remains incompatible because its classes differ.

The first sample has 23 frames and the empty-belt sample has 28, sampled every two seconds at their original resolution. These are starting samples, not a representative training set. Two-second sampling can miss short feeder gaps; collect direct high-quality continuous footage and sample more densely around transitions. Source videos remain local.

## Environment and frame extraction

Use Python 3.11:

```powershell
py -3.11 -m venv .venv-ml
.venv-ml\Scripts\python -m pip install -r ml/requirements.txt
.venv-ml\Scripts\python ml/pipeline.py extract --video "C:\path\belt.mp4" --output ml/data/session-01 --every 0.5
```

Open the generated annotate.html. It embeds the images and requires no server, account or internet. Existing output folders are not overwritten.

## Dataset preparation

Collect multiple runs covering all three classes in both training and validation. An empty-only recording is useful, but cannot alone validate detection of loaded or partially loaded ore. Keep frames from a recording in one split. Source hashing rejects the same video across splits and image hashing rejects exact duplicate frames. Manually keep re-encoded/cut copies of one run in the same split too.

```powershell
.venv-ml\Scripts\python ml/pipeline.py build --train ml/data/run-a ml/data/run-b --val ml/data/run-c ml/data/run-d --output ml/data/dataset-v2
```

Optional: `--test ml/data/run-e` reserves an independent test recording. The builder checks source provenance, image hashes, explicit reviews, valid classes and normalized boxes. Both train and validation must contain all three classes. YOLO labels are `class_id center_x center_y width height`, normalized to the image. Keep manifests with datasets for reproducibility.

## Fine-tuning

```powershell
.venv-ml\Scripts\python ml/pipeline.py train --data ml/data/dataset-v2/dataset.yaml --output ml/runs/feeder-v2 --model yolo26n.pt --device cpu --epochs 100 --batch 4
```

Use a compatible CUDA PyTorch installation and `--device 0` for an NVIDIA GPU. Initial dependencies and pretrained weights need downloading; cached/local weights can be used afterwards. Training is local and is not launched on every GitHub push. No trained weights are supplied yet. The code records validation metrics, training settings and provenance. Evaluate each class and specifically examine load/partial confusion and false empty detections. Keep the final test split separate from tuning.

## Live sources

The app has three input paths:

- Imported/recorded video.
- Rear-camera live preview, either looking directly at the belt or at a CCTV monitor.
- Local CCTV RTSP/RTSPS or direct HTTP/HTTPS video-stream preview. Connect the phone to the same network and obtain the actual video URL from the recorder, not its login webpage. URL paths, authentication and supported codecs vary by recorder; this has not been validated against your hardware. The address is not saved by the app. Android cleartext access is enabled for local RTSP/HTTP equipment.

Camera and file use need no network. Local CCTV streaming needs a local network but not internet. Stop/disconnect and reconnect after changing apps. Use a fixed camera position, avoid monitor glare/flicker and include screen recordings in training if that is a deployment mode.

All live views are preview-only until a validated model is integrated. The app does not yet extract model input frames or run YOLO on these sources. No weight estimate is produced. Bounding boxes support load-state/occupancy estimation, but cannot directly establish volume or mass. Later stages need temporal tracking of feeder pulses, a consistent belt ROI, belt speed, and measured mass/volume calibration. Do not count the same moving pile in successive frames as new material.

## Mobile export

In a supported Linux/Python environment:

```sh
python -m pip install 'ultralytics[export-litert]==8.4.234'
python ml/pipeline.py export --weights ml/runs/feeder-v2/weights/best.pt
```

Validate exported-model parity and phone latency, then implement preprocessing, detection output decoding and coordinate mapping for each video source. Model deployment and throughput calibration remain separate steps. Check the Ultralytics distribution license for your intended use.

## Checks

```sh
python -m unittest discover -s ml -p 'test_*.py' -v
node --test ml/test_annotator.mjs
```

GitHub runs these checks without a GPU, weights or private footage. Data, annotations, runs and exports are ignored by Git.

References: [YOLO detection labels](https://docs.ultralytics.com/datasets/detect/), [object detection](https://docs.ultralytics.com/tasks/detect/), [LiteRT export](https://docs.ultralytics.com/integrations/litert).


## Choose polygon segmentation or box detection

Polygons retain the actual contour. Detection uses the tight enclosing box; segmentation uses the saved vertices. For segmentation, label every included shape as a polygon: the builder refuses to silently turn a box into a segmentation mask.

```powershell
.venv-ml\Scripts\python ml/pipeline.py build --train ml/data/run-a ml/data/run-b --val ml/data/run-c ml/data/run-d --output ml/data/segmentation-v1 --task segment
.venv-ml\Scripts\python ml/pipeline.py train --data ml/data/segmentation-v1/dataset.yaml --output ml/runs/segmentation-v1
```

Training selects pretrained `yolo26n-seg.pt` for segmentation datasets and `yolo26n.pt` for detection datasets when --model is omitted. An explicit checkpoint must match the dataset task. Use `--task detect` (the default) to train a detector from either polygons or boxes. Neither annotation type measures height or weight.

## Optional unapproved draft labels

`ml/draft_labels.py` can suggest starter polygons from a manually outlined reference belt. It registers the static scene across a session; on ore clips it proposes contours from brightness within the belt. These are geometric/brightness suggestions, not YOLO predictions or ground truth. They can miss ore, include glare/residue and cannot infer pile height or decide load versus partial load. Failed alignments remain blank. No partial-load labels are assigned automatically.

The draft file is `draft-annotations.json`. The offline editor can embed these proposals, shows a DRAFT notice and forces every frame to pending. Correct geometry, use each shape's class selector to relabel sparse material, and approve or exclude every frame. Download reviewed annotations as `annotations.json`. Dataset preparation rejects pending frames. Camera/site validation and independent class coverage are still required before training.
