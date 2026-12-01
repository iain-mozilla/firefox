/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

const lazy = {};

ChromeUtils.defineESModuleGetters(lazy, {
  BrowserWindowTracker: "resource:///modules/BrowserWindowTracker.sys.mjs",
  TaskbarTabs: "moz-src:///browser/components/taskbartabs/TaskbarTabs.sys.mjs",
});

ChromeUtils.defineLazyGetter(lazy, "logConsole", () => {
  return console.createInstance({
    logModule: "TaskbarTabs",
    maxLogLevel: "Warn",
  });
});

/**
 * Opens windows for the PWA processes that connect to Firefox on macOS. Each
 * PWA process displays the windows of one Taskbar Tab.
 */
export class TaskbarTabsPWA {
  QueryInterface = ChromeUtils.generateQI(["nsIObserver"]);

  /**
   * @param {nsISupportsPRUint32} aSubject - The connection ID of the PWA
   * process, which window features refer to as `remoteid`.
   * @param {string} aTopic - "pwa-connected".
   * @param {string} aData - The ID of the Taskbar Tab that the PWA process
   * displays.
   */
  observe(aSubject, aTopic, aData) {
    if (aTopic !== "pwa-connected") {
      return;
    }
    let remoteId = aSubject.QueryInterface(Ci.nsISupportsPRUint32).data;
    openWindowForPWA(aData, remoteId).catch(e =>
      lazy.logConsole.error(`Failed to open a window for PWA ${aData}:`, e)
    );
  }
}

async function openWindowForPWA(aTaskbarTabId, aRemoteId) {
  let taskbarTab = aTaskbarTabId
    ? await lazy.TaskbarTabs.getTaskbarTab(aTaskbarTabId)
    : null;
  if (taskbarTab) {
    return lazy.TaskbarTabs.openWindow(taskbarTab, aRemoteId);
  }

  // Without a Taskbar Tab, show a regular browser window so that the PWA
  // process can still be tried out.
  lazy.logConsole.warn(
    `No Taskbar Tab with ID "${aTaskbarTabId}", opening a browser window.`
  );
  return lazy.BrowserWindowTracker.promiseOpenWindow({
    features: `remoteid=${aRemoteId}`,
  });
}
