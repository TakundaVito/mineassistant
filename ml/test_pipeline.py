import json
from pathlib import Path
import tempfile
import unittest

from pipeline import build_dataset, digest, polygon_row, read_session, write_json


class DatasetTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def session(self, name, source, status='material', content=None):
        directory = self.root / name
        (directory / 'images').mkdir(parents=True)
        image = directory / 'images' / 'frame_00000.jpg'
        image.write_bytes(content or name.encode())
        write_json(directory / 'manifest.json', {
            'source_sha256': source, 'frames': [{'file': image.name, 'sha256': digest(image)}]})
        write_json(directory / 'annotations.json', {
            'source_sha256': source, 'frames': {image.name: {
                'status': status, 'polygons': [[[0.1, 0.1], [0.8, 0.1], [0.4, 0.9]]]}}})
        return directory

    def test_build_writes_yolo_labels_and_independent_provenance(self):
        a = self.session('a', 'a' * 64)
        b = self.session('b', 'b' * 64)
        output = self.root / 'dataset'
        build_dataset({'train': [a], 'val': [b]}, output)
        self.assertEqual(len(list((output / 'labels/train').glob('*.txt'))), 1)
        config = json.loads((output / 'dataset.yaml').read_text())
        self.assertEqual(config['names'], {'0': 'material'})
        self.assertTrue(next((output / 'labels/train').glob('*.txt')).read_text().startswith('0 '))

    def test_same_recording_cannot_cross_splits_even_with_different_session_name(self):
        a = self.session('a', 'a' * 64)
        b = self.session('b', 'a' * 64)
        with self.assertRaisesRegex(ValueError, 'source recording'):
            build_dataset({'train': [a], 'val': [b]}, self.root / 'dataset')
        self.assertFalse((self.root / 'dataset').exists())

    def test_duplicate_images_cannot_cross_splits(self):
        a = self.session('a', 'a' * 64, content=b'same')
        b = self.session('b', 'b' * 64, content=b'same')
        with self.assertRaisesRegex(ValueError, 'Duplicate'):
            build_dataset({'train': [a], 'val': [b]}, self.root / 'dataset')

    def test_pending_labels_and_modified_images_are_rejected(self):
        directory = self.session('a', 'a' * 64, status='pending')
        with self.assertRaisesRegex(ValueError, 'not been reviewed'):
            read_session(directory)
        (directory / 'images/frame_00000.jpg').write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'Image changed'):
            read_session(directory)

    def test_invalid_segmentation_cannot_become_training_labels(self):
        for polygon in [[], [[0, 0], [1, 1]], [[0, 0], [1, 1], [0.5, 0.5]],
                        [[0, 0], [1, 0], [0, float('nan')]],
                        [[0, 0], [1, 0], [0, 2]]]:
            with self.subTest(polygon=polygon), self.assertRaises(ValueError):
                polygon_row(polygon)


if __name__ == '__main__':
    unittest.main()
