'use strict';

const { contextBridge, ipcRenderer } = require('electron');

// Sandboxed preload scripts can only require('electron'), so app metadata comes from main via IPC.
const info = ipcRenderer.sendSync('starter-info:get');
contextBridge.exposeInMainWorld('starterInfo', info);
