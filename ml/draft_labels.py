"""Create unapproved starter polygons, never training ground truth.

Registers a manually outlined reference belt into other frames. For ore clips,
brightness inside that region proposes ore contours; it cannot judge pile height
or distinguish load from partial load. Review every proposed shape.
"""
import argparse
import json
from pathlib import Path

from pipeline import SCHEMA, validate_polygon, write_json


def generate(session, reference, belt_polygon, kind):
    import cv2
    import numpy as np
    session = Path(session)
    destination = session / 'draft-annotations.json'
    if destination.exists():
        raise ValueError('Draft labels already exist; do not overwrite reviewed work.')
    manifest = json.loads((session / 'manifest.json').read_text(encoding='utf-8'))
    reference_image = cv2.imread(str(session / 'images' / reference))
    if reference_image is None:
        raise ValueError('Cannot read the reference frame.')
    validate_polygon(belt_polygon)
    height, width = reference_image.shape[:2]
    roi = np.zeros((height, width), dtype=np.uint8)
    pixels = np.array([[x * (width-1), y * (height-1)] for x, y in belt_polygon], dtype=np.int32)
    cv2.fillPoly(roi, [pixels], 255)
    feature_mask = cv2.bitwise_not(cv2.dilate(roi, np.ones((9, 9), np.uint8)))
    sift = cv2.SIFT_create(nfeatures=2000)
    reference_gray = cv2.cvtColor(reference_image, cv2.COLOR_BGR2GRAY)
    keypoints, descriptors = sift.detectAndCompute(reference_gray, feature_mask)
    result = {'schema': SCHEMA, 'source_sha256': manifest['source_sha256'],
              'draft_only': True, 'method': 'Static-scene registration plus brightness contours; not a trained model',
              'review_notes': 'All frames are pending. Correct outlines and assign load vs partial_load yourself. No partial-load labels were inferred.',
              'frames': {}}
    for frame in manifest['frames']:
        image = cv2.imread(str(session / 'images' / frame['file']))
        if image is None:
            raise ValueError(f"Cannot read {frame['file']}")
        gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
        current_points, current_descriptors = sift.detectAndCompute(gray, None)
        record = {'status': 'pending', 'boxes': [], 'label_source': 'unapproved_automatic_draft'}
        if frame['file'] == reference:
            transform, inliers = np.eye(3), len(keypoints)
        else:
            matches = [] if descriptors is None or current_descriptors is None else cv2.BFMatcher().knnMatch(descriptors, current_descriptors, k=2)
            good = [pair[0] for pair in matches if len(pair) == 2 and pair[0].distance < 0.7 * pair[1].distance]
            transform, keep = (None, None) if len(good) < 12 else cv2.findHomography(
                np.float32([keypoints[m.queryIdx].pt for m in good]),
                np.float32([current_points[m.trainIdx].pt for m in good]), cv2.RANSAC, 2.5)
            inliers = int(keep.sum()) if keep is not None else 0
        record['registration_inliers'] = inliers
        if transform is None or inliers < 12:
            record['draft_note'] = 'Could not align belt reliably. Draw labels manually.'
            result['frames'][frame['file']] = record
            continue
        warped = cv2.warpPerspective(roi, transform, (image.shape[1], image.shape[0]), flags=cv2.INTER_NEAREST)
        warped = cv2.erode(warped, np.ones((3, 3), np.uint8))
        if kind == 'load':
            values = gray[warped > 0]
            if len(values) < 100:
                record['draft_note'] = 'Too little belt area visible. Draw manually or exclude.'
                result['frames'][frame['file']] = record
                continue
            threshold, _ = cv2.threshold(values.reshape(-1, 1), 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
            mask = cv2.bitwise_and((gray > max(90, threshold)).astype(np.uint8)*255, warped)
            mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
            mask = cv2.bitwise_and(mask, warped)
            record['draft_note'] = 'Brightness-based ore candidates. Shadows, glare and residue can be wrong. Reclassify sparse material as partial load.'
        else:
            mask = warped
            record['draft_note'] = 'Suggested empty belt region. Verify no meaningful ore is present.'
        contours, _ = cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        for contour in sorted(contours, key=cv2.contourArea, reverse=True)[:5]:
            if cv2.contourArea(contour) < 100:
                continue
            approx = cv2.approxPolyDP(contour, 2, True).reshape(-1, 2)
            points = [[float(x) / (image.shape[1]-1), float(y) / (image.shape[0]-1)] for x, y in approx]
            try:
                validate_polygon(points)
            except ValueError:
                continue
            record['boxes'].append({'class_id': 0 if kind == 'empty' else 1,
                'xyxy': [min(p[0] for p in points), min(p[1] for p in points), max(p[0] for p in points), max(p[1] for p in points)],
                'polygon': points})
        result['frames'][frame['file']] = record
    write_json(destination, result)
    print(f"Drafted {sum(bool(v['boxes']) for v in result['frames'].values())}/{len(result['frames'])} frames. All remain pending review: {destination}")
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--session', required=True)
    parser.add_argument('--reference', required=True)
    parser.add_argument('--belt-polygon', required=True, help='JSON list of normalized [x,y] points')
    parser.add_argument('--kind', required=True, choices=['load', 'empty'])
    args = parser.parse_args()
    generate(args.session, args.reference, json.loads(args.belt_polygon), args.kind)
