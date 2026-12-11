"""Offline annotation preparation and guarded YOLO bounding-box detection fine-tuning."""
import argparse
import base64
import hashlib
import json
import math
from pathlib import Path
import shutil


def digest(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def write_json(path, value):
    Path(path).write_text(json.dumps(value, indent=2), encoding='utf-8')


def extract(video, output, every=2.0):
    import cv2
    video, output = Path(video), Path(output)
    if not math.isfinite(every) or every <= 0:
        raise ValueError('Sampling interval must be positive.')
    if output.exists():
        raise ValueError('Choose a new output directory; existing data is never overwritten.')
    capture = cv2.VideoCapture(str(video))
    try:
        fps = capture.get(cv2.CAP_PROP_FPS)
        count = capture.get(cv2.CAP_PROP_FRAME_COUNT)
        if not capture.isOpened() or fps <= 0 or count <= 0:
            raise ValueError('Cannot decode this video.')
        source_hash = digest(video)
        output.mkdir(parents=True)
        (output / 'images').mkdir()
        manifest = {'source_sha256': source_hash, 'source_name': video.name,
                    'session': source_hash[:16], 'frames': []}
        index = 0
        while index * every < count / fps:
            timestamp = index * every
            capture.set(cv2.CAP_PROP_POS_MSEC, timestamp * 1000)
            ok, frame = capture.read()
            if not ok:
                break
            name = f'frame_{index:05d}.jpg'
            image = output / 'images' / name
            if not cv2.imwrite(str(image), frame):
                raise ValueError(f'Could not write {image}')
            manifest['frames'].append({'file': name, 'seconds': timestamp,
                                       'sha256': digest(image), 'width': frame.shape[1],
                                       'height': frame.shape[0]})
            index += 1
        if not manifest['frames']:
            raise ValueError('No frames decoded.')
        write_json(output / 'manifest.json', manifest)
        editor_data = dict(manifest)
        editor_data['frames'] = [dict(frame, image='data:image/jpeg;base64,' +
            base64.b64encode((output / 'images' / frame['file']).read_bytes()).decode())
            for frame in manifest['frames']]
        template = Path(__file__).with_name('annotator.html').read_text(encoding='utf-8')
        (output / 'annotate.html').write_text(
            template.replace('/*FRAME_DATA*/null', json.dumps(editor_data).replace('<', '\\u003c')),
            encoding='utf-8')
        print(f"Prepared {len(manifest['frames'])} unlabelled frames in {output}")
    finally:
        capture.release()


CLASSES = {0: 'empty_belt', 1: 'load', 2: 'partial_load'}
SCHEMA = 'beltflow-boxes-v2'


def box_row(box):
    if 'polygon' in box:
        points = validate_polygon(box['polygon'])
        box = dict(box, xyxy=[min(p[0] for p in points), min(p[1] for p in points),
                             max(p[0] for p in points), max(p[1] for p in points)])
    class_id = box.get('class_id')
    coords = box.get('xyxy', [])
    if isinstance(class_id, bool) or not isinstance(class_id, int) or class_id not in CLASSES:
        raise ValueError('Unknown bounding-box class.')
    if len(coords) != 4 or any(isinstance(v, bool) or not isinstance(v, (int, float))
                              or not math.isfinite(v) or not 0 <= v <= 1 for v in coords):
        raise ValueError('Box corners must be finite normalized coordinates in [0, 1].')
    x1, y1, x2, y2 = coords
    if x2 - x1 <= 1e-6 or y2 - y1 <= 1e-6:
        raise ValueError('Bounding boxes must have positive width and height.')
    return f'{class_id} ' + ' '.join(f'{v:.8f}' for v in
        [(x1+x2)/2, (y1+y2)/2, x2-x1, y2-y1])


def validate_polygon(points):
    if not isinstance(points, list) or len(points) < 3:
        raise ValueError('Polygon needs at least three points.')
    for pair in points:
        if not isinstance(pair, list) or len(pair) != 2 or any(
                isinstance(v, bool) or not isinstance(v, (int, float)) or
                not math.isfinite(v) or not 0 <= v <= 1 for v in pair):
            raise ValueError('Polygon points must be normalized finite coordinates.')
    if len({tuple(p) for p in points}) != len(points):
        raise ValueError('Polygon vertices must be distinct.')
    area = abs(sum(p[0]*points[(i+1) % len(points)][1] -
                   points[(i+1) % len(points)][0]*p[1] for i, p in enumerate(points))) / 2
    if area < 1e-8:
        raise ValueError('Polygon needs positive area.')
    def orient(a, b, c):
        return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    def on(a, b, c):
        return abs(orient(a, b, c)) < 1e-12 and min(a[0], b[0]) <= c[0] <= max(a[0], b[0]) and min(a[1], b[1]) <= c[1] <= max(a[1], b[1])
    for i, a in enumerate(points):
        b = points[(i+1) % len(points)]
        for j in range(i+1, len(points)):
            if j == i+1 or (i == 0 and j == len(points)-1):
                continue
            c, d = points[j], points[(j+1) % len(points)]
            if (orient(a,b,c)*orient(a,b,d) < 0 and orient(c,d,a)*orient(c,d,b) < 0) or on(a,b,c) or on(a,b,d) or on(c,d,a) or on(c,d,b):
                raise ValueError('Polygon edges cannot intersect.')
    return points


def shape_row(shape, task):
    # Validate class and bounds for both formats.
    detection = box_row(shape)
    if task == 'detect':
        return detection
    if 'polygon' not in shape:
        raise ValueError('Segmentation requires a polygon for every shape; redraw box-only labels.')
    points = validate_polygon(shape['polygon'])
    return f"{shape['class_id']} " + ' '.join(f'{v:.8f}' for pair in points for v in pair)


def read_session(directory, task='detect'):
    directory = Path(directory)
    manifest = json.loads((directory / 'manifest.json').read_text(encoding='utf-8'))
    labels = json.loads((directory / 'annotations.json').read_text(encoding='utf-8'))
    if labels.get('schema') != SCHEMA:
        raise ValueError('Use the new bounding-box annotator; polygon labels cannot be reused.')
    if labels.get('source_sha256') != manifest['source_sha256']:
        raise ValueError('Annotations belong to a different source video.')
    frames = manifest['frames']
    if not frames or len({f['file'] for f in frames}) != len(frames):
        raise ValueError('Manifest must contain unique frames.')
    if set(labels.get('frames', {})) != {f['file'] for f in frames}:
        raise ValueError('Annotations must account for every manifest frame.')
    records = []
    for frame in frames:
        name = frame['file']
        if Path(name).name != name or Path(name).suffix.lower() not in {'.jpg', '.png'}:
            raise ValueError('Unsafe or unsupported image name.')
        image = directory / 'images' / name
        if digest(image) != frame['sha256']:
            raise ValueError(f'Image changed after extraction: {name}')
        annotation = labels['frames'][name]
        if annotation.get('status') not in {'reviewed', 'exclude'}:
            raise ValueError(f'{name} has not been reviewed.')
        if annotation['status'] == 'exclude':
            continue
        boxes = annotation.get('boxes', [])
        if not boxes:
            raise ValueError('Reviewed belt frames need at least one labelled box.')
        rows = [shape_row(box, task) for box in boxes]
        records.append((image, frame['sha256'], rows))
    if not records:
        raise ValueError('Session has no included reviewed frames.')
    return manifest['source_sha256'], records


def build_dataset(splits, output, task='detect'):
    if task not in {'detect', 'segment'}:
        raise ValueError('Choose detect or segment.')
    output = Path(output).resolve()
    if output.exists():
        raise ValueError('Dataset output already exists. Choose a new directory.')
    sources, hashes, prepared = {}, {}, {}
    for split, directories in splits.items():
        if not directories:
            continue
        prepared[split] = []
        for directory in directories:
            source, records = read_session(directory, task)
            if source in sources:
                raise ValueError('A source recording cannot appear twice or cross dataset splits.')
            sources[source] = split
            for image, sha, rows in records:
                if sha in hashes:
                    raise ValueError('Duplicate images detected. Remove duplicates before training.')
                hashes[sha] = split
                prepared[split].append((source, image, rows))
    if not prepared.get('train') or not prepared.get('val'):
        raise ValueError('Provide separate labelled train and validation recordings.')
    for split in ('train', 'val'):
        present = {int(row.split()[0]) for _, _, rows in prepared[split] for row in rows}
        if present != set(CLASSES):
            raise ValueError(f'{split} needs reviewed examples of all three classes: empty_belt, load, partial_load.')
    for split, records in prepared.items():
        images = output / 'images' / split
        labels = output / 'labels' / split
        images.mkdir(parents=True)
        labels.mkdir(parents=True)
        for source, image, rows in records:
            name = f'{source[:16]}_{image.stem}'
            shutil.copyfile(image, images / (name + image.suffix))
            (labels / (name + '.txt')).write_text('\n'.join(rows), encoding='utf-8')
    config = {'path': output.as_posix(), 'train': 'images/train',
              'val': 'images/val', 'names': CLASSES}
    if 'test' in prepared:
        config['test'] = 'images/test'
    # JSON is a YAML subset and avoids a YAML dependency in preparation/tests.
    write_json(output / 'dataset.yaml', config)
    write_json(output / 'provenance.json', {'sources': sources, 'images': hashes, 'task': task})
    print(f'Dataset ready: {output / "dataset.yaml"}')


def train(args):
    from ultralytics import YOLO
    data = Path(args.data).resolve()
    provenance = json.loads(data.with_name('provenance.json').read_text(encoding='utf-8'))
    if len(provenance['sources']) < 2:
        raise ValueError('Independent recordings are required before training.')
    output = Path(args.output).resolve()
    if output.exists():
        raise ValueError('Training output exists. Choose a new run name.')
    task = provenance.get('task', 'detect')
    model = YOLO(args.model or ('yolo26n-seg.pt' if task == 'segment' else 'yolo26n.pt'))
    if model.task != task:
        raise ValueError(f'Checkpoint task must match dataset task: {task}.')
    model.train(data=str(data), epochs=args.epochs, imgsz=args.imgsz,
                batch=args.batch, device=args.device, seed=42, deterministic=True,
                workers=0, project=str(output.parent), name=output.name,
                exist_ok=False, patience=20, fliplr=0.0, flipud=0.0, mosaic=0.0)
    best = output / 'weights' / 'best.pt'
    validation = YOLO(str(best)).val(data=str(data), split='val', device=args.device)
    write_json(output / 'validation.json', validation.results_dict)
    write_json(output / 'training_manifest.json', {
        'arguments': vars(args), 'data_sha256': digest(data),
        'provenance': provenance, 'weights_sha256': digest(best),
        'task': task,
        'purpose': 'Empty belt, load and partial-load regions only; volume and weight are not measured.'})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    sample = commands.add_parser('extract')
    sample.add_argument('--video', required=True)
    sample.add_argument('--output', required=True)
    sample.add_argument('--every', type=float, default=2.0)
    build = commands.add_parser('build')
    build.add_argument('--train', nargs='+', required=True)
    build.add_argument('--val', nargs='+', required=True)
    build.add_argument('--test', nargs='*')
    build.add_argument('--output', required=True)
    build.add_argument('--task', choices=['detect', 'segment'], default='detect')
    fit = commands.add_parser('train')
    fit.add_argument('--data', required=True)
    fit.add_argument('--model', help='Defaults to pretrained YOLO26 nano for the dataset task.')
    fit.add_argument('--output', required=True)
    fit.add_argument('--epochs', type=int, default=100)
    fit.add_argument('--imgsz', type=int, default=640)
    fit.add_argument('--batch', type=int, default=4)
    fit.add_argument('--device', default='cpu')
    export = commands.add_parser('export')
    export.add_argument('--weights', required=True)
    export.add_argument('--imgsz', type=int, default=640)
    args = parser.parse_args()
    try:
        if args.command == 'extract':
            extract(args.video, args.output, args.every)
        elif args.command == 'build':
            build_dataset({'train': args.train, 'val': args.val, 'test': args.test}, args.output, args.task)
        elif args.command == 'train':
            if min(args.epochs, args.imgsz, args.batch) <= 0:
                raise ValueError('Epochs, image size and batch must be positive.')
            train(args)
        else:
            from ultralytics import YOLO
            model = YOLO(args.weights)
            if model.task not in {'detect', 'segment'}:
                raise ValueError('Export requires a detection or segmentation model.')
            print(model.export(format='litert', imgsz=args.imgsz, device='cpu'))
    except (ValueError, OSError, KeyError) as error:
        parser.exit(1, f'{error}\n')


if __name__ == '__main__':
    main()
