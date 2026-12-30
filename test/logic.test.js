'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  buildStarterInfo,
  formatRuntimeSummary,
  nextCount,
  parseSmokeOut,
  hasMultipleColors,
} = require('../src/logic');

test('buildStarterInfo merges package metadata with process versions', () => {
  const info = buildStarterInfo(
    { name: 'starter', version: '1.2.3', build: { productName: 'My App' } },
    { platform: 'darwin', arch: 'arm64', versions: { electron: '45.8.3', node: '24.0.0', chrome: '140.0' } }
  );
  assert.deepEqual(info, {
    productName: 'My App',
    version: '1.2.3',
    platform: 'darwin',
    arch: 'arm64',
    electron: '45.8.3',
    node: '24.0.0',
    chrome: '140.0',
  });
});

test('formatRuntimeSummary formats app metadata cleanly', () => {
  const out = formatRuntimeSummary({
    productName: 'Electron Mac Starter',
    version: '0.1.0',
    platform: 'darwin',
    arch: 'arm64',
    electron: '45.8.3',
  });
  assert.equal(out, 'Electron Mac Starter 0.1.0 (darwin arm64, Electron 45.8.3)');
});

test('nextCount increments integer counts and handles non-numeric input', () => {
  assert.equal(nextCount(0), 1);
  assert.equal(nextCount(41), 42);
  assert.equal(nextCount(NaN), 1);
});

test('parseSmokeOut prefers CLI flag and falls back to ELECTRON_SMOKE_OUT', () => {
  assert.equal(
    parseSmokeOut(['app', '--smoke-out=/tmp/a.png'], { ELECTRON_SMOKE_OUT: '/tmp/b.png' }),
    '/tmp/a.png'
  );
  assert.equal(parseSmokeOut(['app'], { ELECTRON_SMOKE_OUT: 'ci-out/window.png' }), 'ci-out/window.png');
  assert.equal(parseSmokeOut(['app'], {}), '');
});

test('hasMultipleColors distinguishes painted UI from solid frames', () => {
  const solid = Buffer.from([15, 23, 42, 255, 15, 23, 42, 255, 15, 23, 42, 255]);
  const painted = Buffer.from([15, 23, 42, 255, 56, 189, 248, 255, 15, 23, 42, 255]);
  assert.equal(hasMultipleColors(solid), false);
  assert.equal(hasMultipleColors(painted), true);
  assert.equal(hasMultipleColors(Buffer.alloc(0)), false);
});
