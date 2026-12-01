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
   * @param {nsIPropertyBag2} aSubject - Describes the PWA process:
   * `remoteId`, its connection ID, which window features refer to;
   * `taskbarTabId`, the ID of the Taskbar Tab it shows, or empty; and `url`,
   * the URL of the web app it shows, or empty.
   * @param {string} aTopic - "pwa-connected".
   */
  observe(aSubject, aTopic) {
    if (aTopic !== "pwa-connected") {
      return;
    }
    let details = aSubject.QueryInterface(Ci.nsIPropertyBag2);
    let remoteId = details.getPropertyAsUint32("remoteId");
    let taskbarTabId = details.getPropertyAsACString("taskbarTabId");
    let url = details.getPropertyAsAUTF8String("url");
    openWindowForPWA(taskbarTabId, url, remoteId).catch(e =>
      lazy.logConsole.error(
        `Failed to open a window for PWA ${taskbarTabId || url}:`,
        e
      )
    );
  }
}

/**
 * Finds the Taskbar Tab for a PWA process, by its ID or else by its URL. A URL
 * that no Taskbar Tab covers gets a new one, starting at that URL.
 *
 * @param {string} aTaskbarTabId - The Taskbar Tab ID, or empty.
 * @param {string} aUrl - The web app's URL, or empty.
 * @returns {Promise<?TaskbarTab>} The Taskbar Tab, or null without an ID or
 * URL to go on.
 */
async function findTaskbarTabForPWA(aTaskbarTabId, aUrl) {
  if (aTaskbarTabId) {
    let taskbarTab = await lazy.TaskbarTabs.getTaskbarTab(aTaskbarTabId);
    if (taskbarTab) {
      return taskbarTab;
    }
  }
  if (!aUrl) {
    return null;
  }

  let uri = Services.io.newURI(aUrl);
  if (!uri.schemeIs("https") && !uri.schemeIs("http")) {
    throw new Error(`PWA URL "${aUrl}" isn't http or https.`);
  }
  let { taskbarTab } = await lazy.TaskbarTabs.findOrCreateTaskbarTab(uri, 0, {
    manifest: { start_url: aUrl },
  });
  return taskbarTab;
}

async function openWindowForPWA(aTaskbarTabId, aUrl, aRemoteId) {
  let taskbarTab = await findTaskbarTabForPWA(aTaskbarTabId, aUrl);
  if (taskbarTab) {
    return lazy.TaskbarTabs.openWindow(taskbarTab, aRemoteId);
  }

  // With nothing to go on, show a regular browser window so that the PWA
  // process can still be tried out.
  lazy.logConsole.warn(
    "PWA has no Taskbar Tab or URL, opening a browser window."
  );
  return lazy.BrowserWindowTracker.promiseOpenWindow({
    features: `remoteid=${aRemoteId}`,
  });
}
