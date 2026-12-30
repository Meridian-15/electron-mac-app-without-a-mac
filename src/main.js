'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { app, BrowserWindow } = require('electron');
const pkg = require('../package.json');
const { formatRuntimeSummary, parseSmokeOut, hasMultipleColors } = require('./logic');

const smokeOut = parseSmokeOut(process.argv, process.env);

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function createWindow() {
  const win = new BrowserWindow({
    width: 720,
    height: 460,
    minWidth: 540,
    minHeight: 360,
    backgroundColor: '#0f172a',
    title: (pkg.build && pkg.build.productName) || pkg.name,
    show: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      backgroundThrottling: false,
    },
  });

  if (smokeOut) {
    const watchdog = setTimeout(() => {
      console.error('SMOKE_FAIL timed out waiting for window capture');
      app.exit(1);
    }, 25000);
    watchdog.unref();

    win.webContents.on('did-fail-load', (_event, code, desc) => {
      clearTimeout(watchdog);
      console.error(`SMOKE_FAIL did-fail-load (${code}): ${desc}`);
      app.exit(1);
    });

    win.webContents.on('render-process-gone', (_event, details) => {
      clearTimeout(watchdog);
      console.error(`SMOKE_FAIL render-process-gone: ${details.reason}`);
      app.exit(1);
    });

    win.webContents.once('did-finish-load', async () => {
      try {
        await win.webContents.executeJavaScript(
          'new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)))'
        );
        await sleep(350);

        const image = await win.webContents.capturePage();
        const size = image.getSize();
        if (image.isEmpty() || size.width <= 0 || size.height <= 0) {
          throw new Error(`capturePage returned empty image (${size.width}x${size.height})`);
        }
        if (!hasMultipleColors(image.toBitmap())) {
          throw new Error('capturePage image appears to be a single solid color');
        }

        const png = image.toPNG();
        fs.mkdirSync(path.dirname(path.resolve(smokeOut)), { recursive: true });
        fs.writeFileSync(smokeOut, png);

        const summary = formatRuntimeSummary({
          productName: (pkg.build && pkg.build.productName) || pkg.name,
          version: pkg.version,
          platform: process.platform,
          arch: process.arch,
          electron: process.versions.electron,
        });
        console.log(`SMOKE_OK ${summary} size=${size.width}x${size.height} bytes=${png.length}`);
        clearTimeout(watchdog);
        app.exit(0);
      } catch (err) {
        clearTimeout(watchdog);
        console.error(`SMOKE_FAIL ${err && err.stack ? err.stack : String(err)}`);
        app.exit(1);
      }
    });
  }

  win.loadFile(path.join(__dirname, 'index.html'));
  return win;
}

app.whenReady().then(() => {
  createWindow();

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) {
      createWindow();
    }
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin' || smokeOut) {
    app.quit();
  }
});
