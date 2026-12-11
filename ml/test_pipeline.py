import json
from pathlib import Path
import tempfile
import unittest
from pipeline import CLASSES, SCHEMA, build_dataset, box_row, digest, read_session, shape_row, validate_polygon, write_json

class DatasetTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def session(self, name, source, status='reviewed', content=None):
        directory = self.root / name
        (directory / 'images').mkdir(parents=True)
        image = directory / 'images/frame_00000.jpg'
        image.write_bytes(content or name.encode())
        write_json(directory / 'manifest.json', {'source_sha256': source, 'frames': [{'file': image.name, 'sha256': digest(image)}]})
        boxes = [{'class_id': c, 'xyxy': [0.1, 0.1, 0.8, 0.9]} for c in CLASSES]
        write_json(directory / 'annotations.json', {'schema': SCHEMA, 'source_sha256': source, 'frames': {image.name: {'status': status, 'boxes': boxes}}})
        return directory

    def test_build_writes_three_class_detection_labels(self):
        a, b = self.session('a', 'a'*64), self.session('b', 'b'*64)
        output = self.root/'dataset'
        build_dataset({'train': [a], 'val': [b]}, output)
        config = json.loads((output/'dataset.yaml').read_text())
        self.assertEqual(config['names'], {'0': 'empty_belt', '1': 'load', '2': 'partial_load'})
        rows = next((output/'labels/train').glob('*.txt')).read_text().splitlines()
        self.assertEqual(len(rows), 3)
        self.assertTrue(all(len(row.split()) == 5 for row in rows))

    def test_box_conversion_preserves_center_and_dimensions(self):
        row = box_row({'class_id': 2, 'xyxy': [0.1, 0.2, 0.7, 0.8]}).split()
        self.assertEqual(row[0], '2')
        for actual, expected in zip(map(float, row[1:]), [0.4, 0.5, 0.6, 0.6]):
            self.assertAlmostEqual(actual, expected)

    def test_polygon_export_preserves_contour_and_recalculates_detection_bounds(self):
        shape = {'class_id': 2, 'xyxy': [0, 0, 1, 1],
                 'polygon': [[0.1, 0.1], [0.8, 0.1], [0.7, 0.6], [0.2, 0.9]]}
        row = shape_row(shape, 'segment').split()
        self.assertEqual(len(row), 9)
        self.assertEqual(row[0], '2')
        self.assertAlmostEqual(float(box_row(shape).split()[1]), 0.45)
        with self.assertRaisesRegex(ValueError, 'polygon for every shape'):
            shape_row({'class_id': 1, 'xyxy': [0, 0, 1, 1]}, 'segment')

    def test_segmentation_dataset_records_task_and_writes_polygons(self):
        a, b = self.session('a', 'a'*64), self.session('b', 'b'*64)
        for directory in [a, b]:
            path = directory/'annotations.json'
            labels = json.loads(path.read_text())
            for shape in labels['frames']['frame_00000.jpg']['boxes']:
                shape['polygon'] = [[0.1, 0.1], [0.8, 0.1], [0.4, 0.9]]
            write_json(path, labels)
        output = self.root/'segmentation'
        build_dataset({'train': [a], 'val': [b]}, output, 'segment')
        self.assertEqual(json.loads((output/'provenance.json').read_text())['task'], 'segment')
        self.assertTrue(all(len(row.split()) == 7 for row in
            next((output/'labels/train').glob('*.txt')).read_text().splitlines()))

    def test_invalid_polygons_are_rejected(self):
        for points in [[], [[0, 0], [1, 1], [0, 0]],
                       [[0, 0], [1, 1], [0, 1], [0.8, 0]],
                       [[0, 0], [1, 0], [0, float('nan')]]]:
            with self.subTest(points=points), self.assertRaises(ValueError):
                validate_polygon(points)

    def test_recording_cannot_cross_splits(self):
        a, b = self.session('a', 'a'*64), self.session('b', 'a'*64)
        with self.assertRaisesRegex(ValueError, 'source recording'):
            build_dataset({'train': [a], 'val': [b]}, self.root/'dataset')
        self.assertFalse((self.root/'dataset').exists())

    def test_duplicate_images_rejected(self):
        a, b = self.session('a', 'a'*64, content=b'same'), self.session('b', 'b'*64, content=b'same')
        with self.assertRaisesRegex(ValueError, 'Duplicate'):
            build_dataset({'train': [a], 'val': [b]}, self.root/'dataset')

    def test_pending_and_modified_images_rejected(self):
        directory = self.session('a', 'a'*64, status='pending')
        with self.assertRaisesRegex(ValueError, 'not been reviewed'): read_session(directory)
        (directory/'images/frame_00000.jpg').write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'Image changed'): read_session(directory)

    def test_old_polygon_schema_rejected(self):
        directory = self.session('a', 'a'*64)
        path = directory/'annotations.json'
        labels = json.loads(path.read_text()); labels.pop('schema'); write_json(path, labels)
        with self.assertRaisesRegex(ValueError, 'new bounding-box'): read_session(directory)

    def test_all_classes_required_in_training_and_validation(self):
        a, b = self.session('a', 'a'*64), self.session('b', 'b'*64)
        path = b/'annotations.json'; labels = json.loads(path.read_text())
        labels['frames']['frame_00000.jpg']['boxes'] = [{'class_id': 0, 'xyxy': [0, 0, 1, 1]}]
        write_json(path, labels)
        with self.assertRaisesRegex(ValueError, 'all three classes'):
            build_dataset({'train': [a], 'val': [b]}, self.root/'dataset')

    def test_invalid_boxes_rejected(self):
        invalid = [(-1,[0,0,1,1]),(True,[0,0,1,1]),(3,[0,0,1,1]),(1,[0,0,0,1]),(1,[0.8,0,0.2,1]),(1,[0,0,float('nan'),1]),(1,[0,0,2,1]),(1,[0,0,1])]
        for class_id, coords in invalid:
            with self.subTest(coords=coords), self.assertRaises(ValueError):
                box_row({'class_id': class_id, 'xyxy': coords})

if __name__ == '__main__': unittest.main()
