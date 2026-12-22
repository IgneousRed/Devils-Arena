import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';

// Exercise the shipped host scripts with in-memory events, not a window or browser.
const html = readFileSync(new URL('../web/index.html', import.meta.url), 'utf8');
const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(match => match[1]);

function host(scriptError) {
  const status = {hidden:true};
  const errors = [], frames = [], loads = [];
  const events = {};
  const canvas = {
    clientWidth:480, clientHeight:360, focus() {},
    addEventListener(name, handler) {events[name] = handler;},
  };
  const context = {
    document:{
      getElementById:id => ({status, canvas})[id],
      createElement:() => ({}), body:{append:script => loads.push(script.src)},
    },
    window:{
      devicePixelRatio:2, addEventListener(name, handler) {events[name] = handler;},
      devilRecording:{attach() {}, showTools() {}},
    },
    console:{error:error => errors.push(error)},
    odin:{WasmMemoryInterface:class {setIntSize() {}}, setupDefaultImports() {}},
    wasmExports:{
      _start() {}, web_start() {}, web_recording_menu_open() {return false;},
      web_frame(...args) {frames.push(args);},
    },
    WheelEvent:{DOM_DELTA_LINE:1, DOM_DELTA_PAGE:2},
    requestAnimationFrame(callback) {events.frame = callback;},
  };
  runInNewContext(scripts[0], context);
  if (scriptError) events.error(scriptError);
  for (const script of scripts.slice(1)) runInNewContext(script, context);
  return {status, errors, frames, loads, events, module:context.Module};
}

test('early script failures report once and prevent runtime startup', () => {
  for (const event of [{target:{tagName:'SCRIPT', src:'odin.js'}}, {target:{}, message:'script failed'}]) {
    const game = host(event);
    assert.deepEqual(game.loads, []);
    assert.equal(game.status.hidden, false);
    assert.match(game.status.textContent, /Unable to run/);
    assert.equal(game.errors.length, 1);
  }
});

test('the host scales frames for HiDPI and consumes accumulated wheel input once', () => {
  const game = host();
  assert.deepEqual(game.loads, ['game.js']);
  game.module.onRuntimeInitialized();
  const wheel = {deltaMode:1, deltaY:2, preventDefault() {}};
  game.events.wheel(wheel);
  game.events.wheel({...wheel, deltaMode:0, deltaY:-3});
  game.events.wheel({...wheel, ctrlKey:true});
  game.events.frame();
  game.events.frame();
  assert.deepEqual(game.frames, [[960, 720, 2, 45], [960, 720, 2, 0]]);
  assert.deepEqual(game.errors, []);
});
