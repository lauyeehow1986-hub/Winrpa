'use strict';
const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('cis', {
  config: () => ipcRenderer.invoke('cis:config'),
  rand: () => ipcRenderer.invoke('cis:rand'),
  log: (event, extra) => ipcRenderer.invoke('cis:log', event, extra),
  find: (procNo) => ipcRenderer.invoke('cis:find', procNo),
  login: (user, pass) => ipcRenderer.invoke('cis:login', user, pass),
  message: (text, buttons) => ipcRenderer.invoke('cis:message', text, buttons),
  save: (procNo) => ipcRenderer.invoke('cis:save', procNo),
});
