import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {test} from 'node:test';

test('drag boxes, approve, delete, export and resume three-class detection labels', async () => {
  const elements = new Map();
  const drawing = new Proxy({}, {get: () => () => {}});
  function fresh() { return {
    textContent: '', disabled: false, value: '1', children: [],
    getContext: () => drawing,
    getBoundingClientRect: () => ({left: 0, top: 0, width: 100, height: 100}),
    addEventListener(name, callback) {this[name] = callback;},
    setPointerCapture() {}, replaceChildren() {this.children=[];},
    append(...children) {this.children.push(...children);}, click() {},
  }; }
  const element = id => { if (!elements.has(id)) elements.set(id,fresh()); return elements.get(id); };
  let downloaded;
  const context = vm.createContext({document: {getElementById: element, createElement: fresh},
    Image: class {naturalWidth=100; naturalHeight=100; set src(value) {this.onload();}},
    Blob, URL: {createObjectURL(blob) {downloaded=blob;return 'blob:test';},revokeObjectURL() {}},
    setTimeout: fn=>fn(), confirm:()=>true,
  });
  const data = {source_sha256:'test-source',frames:[{file:'frame_00000.jpg',seconds:0,image:'data:image/jpeg;base64,'}]};
  const template = readFileSync(new URL('./annotator.html',import.meta.url),'utf8');
  vm.runInContext(template.split('<script>')[1].split('</script>')[0].replace('/*FRAME_DATA*/null',JSON.stringify(data)),context);
  element('approve').onclick();
  assert.match(element('status').textContent,/Draw at least one/);
  for(const id of [0,1,2]) {
    element('class').value=String(id);
    // Reverse drag must normalize corners correctly.
    element('canvas').pointerdown({clientX:80,clientY:90,pointerId:1});
    element('canvas').pointerup({clientX:10,clientY:10,pointerId:1});
  }
  element('approve').onclick();
  assert.match(element('status').textContent,/reviewed.*3 boxes/);
  element('save').onclick();
  const labels=JSON.parse(await downloaded.text());
  assert.equal(labels.schema,'beltflow-boxes-v2');
  assert.deepEqual(labels.frames['frame_00000.jpg'].boxes.map(b=>b.class_id),[0,1,2]);
  assert.deepEqual(labels.frames['frame_00000.jpg'].boxes[0].xyxy,[0.1,0.1,0.8,0.9]);
  element('undo').onclick();
  assert.match(element('status').textContent,/pending.*2 boxes/);
  await element('resume').onchange({target:{files:[{text:async()=>JSON.stringify(labels)}]}});
  assert.match(element('status').textContent,/reviewed.*3 boxes/);
  element('boxes').children[0].children[1].onclick();
  assert.match(element('status').textContent,/pending.*2 boxes/);
  element('clear').onclick();
  element('approve').onclick();
  assert.match(element('status').textContent,/Draw at least one/);
});
