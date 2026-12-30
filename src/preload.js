'use strict';

const { contextBridge } = require('electron');
const pkg = require('../package.json');

contextBridge.exposeInMainWorld('starterInfo', {
  productName: (pkg.build && pkg.build.productName) || pkg.name,
  version: pkg.version,
  platform: process.platform,
  arch: process.arch,
  electron: process.versions.electron || 'unknown',
  node: process.versions.node || 'unknown',
  chrome: process.versions.chrome || 'unknown',
});
