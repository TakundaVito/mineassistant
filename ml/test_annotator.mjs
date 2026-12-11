import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {test} from 'node:test';

test('annotation requires explicit polygons or empty review and exports resumable labels', async () => {
  const elements = new Map();
  const drawing = new Proxy({}, {get: () => () => {}});
  const element = id => {
    if (!elements.has(id)) elements.set(id, {
      textContent: '', disabled: false, onclick: null,
      getContext: () => drawing,
      getBoundingClientRect: () => ({left: 0, top: 0, width: 100, height: 100}),
      addEventListener(name, callback) { this[name] = callback; },
      click() {},
    });
    return elements.get(id);
  };
  let downloaded;
  const context = vm.createContext({
    document: {getElementById: element, createElement: () => element('download')},
    Image: class {
      naturalWidth = 100;
      naturalHeight = 100;
      set src(value) { this.onload(); }
    },
    Blob,
    URL: {createObjectURL(blob) {downloaded = blob; return 'blob:test';}, revokeObjectURL() {}},
    setTimeout: fn => fn(),
    confirm: () => true,
  });
  const data = {source_sha256: 'test-source', frames: [
    {file: 'frame_00000.jpg', seconds: 0, image: 'data:image/jpeg;base64,'},
  ]};
  const template = readFileSync(new URL('./annotator.html', import.meta.url), 'utf8');
  const script = template.split('<script>')[1].split('</script>')[0]
    .replace('/*FRAME_DATA*/null', JSON.stringify(data));
  vm.runInContext(script, context);
  element('material').onclick();
  assert.match(element('status').textContent, /Finish at least one polygon/);
  for (const [x, y] of [[10, 10], [80, 10], [40, 90]]) {
    element('canvas').pointerdown({clientX: x, clientY: y});
  }
  element('finish').onclick();
  element('material').onclick();
  assert.match(element('status').textContent, /material.*1\/1 reviewed/);
  element('save').onclick();
  const labels = JSON.parse(await downloaded.text());
  assert.equal(labels.source_sha256, 'test-source');
  assert.equal(labels.frames['frame_00000.jpg'].polygons.length, 1);
  assert.deepEqual(labels.frames['frame_00000.jpg'].polygons[0][0], [0.1, 0.1]);
  element('empty').onclick();
  assert.match(element('status').textContent, /Clear polygons/);
  element('clear').onclick();
  element('empty').onclick();
  element('save').onclick();
  assert.equal(JSON.parse(await downloaded.text()).frames['frame_00000.jpg'].status, 'empty');
  await element('resume').onchange({target: {files: [{text: async () => JSON.stringify(labels)}]}});
  assert.match(element('status').textContent, /material/);
});
