'use strict';

function buildStarterInfo(pkg, proc) {
  const build = (pkg && pkg.build) || {};
  const versions = (proc && proc.versions) || {};
  return {
    productName: build.productName || (pkg && pkg.name) || 'Electron App',
    version: (pkg && pkg.version) || '0.0.0',
    platform: (proc && proc.platform) || 'unknown',
    arch: (proc && proc.arch) || 'unknown',
    electron: versions.electron || 'unknown',
    node: versions.node || 'unknown',
    chrome: versions.chrome || 'unknown',
  };
}

function formatRuntimeSummary(info) {
  const name = info.productName || info.appName || 'Electron App';
  const version = info.version || '0.0.0';
  const platform = info.platform || 'unknown';
  const arch = info.arch || 'unknown';
  const electron = info.electron || 'unknown';
  return `${name} ${version} (${platform} ${arch}, Electron ${electron})`;
}

function nextCount(current) {
  const value = Number.isFinite(current) ? Math.trunc(current) : 0;
  return value + 1;
}

function parseSmokeOut(argv, env) {
  if (Array.isArray(argv)) {
    for (const arg of argv) {
      if (typeof arg === 'string' && arg.startsWith('--smoke-out=')) {
        const value = arg.slice('--smoke-out='.length).trim();
        if (value) return value;
      }
    }
  }
  if (env && typeof env.ELECTRON_SMOKE_OUT === 'string') {
    const value = env.ELECTRON_SMOKE_OUT.trim();
    if (value) return value;
  }
  return '';
}

function hasMultipleColors(buffer) {
  if (!buffer || buffer.length < 8) return false;
  const firstB = buffer[0];
  const firstG = buffer[1];
  const firstR = buffer[2];
  const pixelCount = Math.floor(buffer.length / 4);
  const step = Math.max(1, Math.floor(pixelCount / 4096));
  for (let px = 1; px < pixelCount; px += step) {
    const idx = px * 4;
    if (buffer[idx] !== firstB || buffer[idx + 1] !== firstG || buffer[idx + 2] !== firstR) {
      return true;
    }
  }
  return false;
}

module.exports = {
  buildStarterInfo,
  formatRuntimeSummary,
  nextCount,
  parseSmokeOut,
  hasMultipleColors,
};
