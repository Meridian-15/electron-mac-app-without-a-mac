'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { app, BrowserWindow, ipcMain } = require('electron');
const pkg = require('../package.json');
const { buildStarterInfo, formatRuntimeSummary, parseSmokeOut, hasMultipleColors } = require('./logic');

const smokeOut = parseSmokeOut(process.argv, process.env);
const starterInfo = buildStarterInfo(pkg, process);

ipcMain.on('starter-info:get', (event) => {
  event.returnValue = starterInfo;
});

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function createWindow() {
  const win = new BrowserWindow({
    width: 720,
    height: 560,
    minWidth: 540,
    minHeight: 360,
    backgroundColor: '#0f172a',
    title: starterInfo.productName,
    show: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      sandbox: true,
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

        const rendered = await win.webContents.executeJavaScript(
          `({
            status: document.getElementById('status')?.textContent || '',
            platform: document.getElementById('platform')?.textContent || '',
            arch: document.getElementById('arch')?.textContent || '',
            electron: document.getElementById('electron')?.textContent || ''
          })`
        );
        if (
          rendered.status !== 'Window ready' ||
          rendered.platform !== starterInfo.platform ||
          rendered.arch !== starterInfo.arch ||
          rendered.electron !== starterInfo.electron
        ) {
          throw new Error(`preload bridge did not populate UI: ${JSON.stringify(rendered)}`);
        }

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

        const summary = formatRuntimeSummary(starterInfo);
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
