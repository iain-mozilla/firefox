/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "mozilla/Bootstrap.h"
#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>

using namespace mozilla;

Bootstrap::UniquePtr gBootstrap;

int main(int argc, char* argv[]) {
  NSString* bundlePath = [[[NSBundle mainBundle] bundleURL] path];
  NSString* parentPath = [bundlePath stringByDeletingLastPathComponent];
  NSString* firefoxPath =
      [parentPath stringByAppendingPathComponent:
                      @"NightlyDebug.app/Contents/MacOS/firefox"];

  const char* firefoxCStr =
      [firefoxPath cStringUsingEncoding:NSASCIIStringEncoding];

  NSLog(@"Using firefox at %s", firefoxCStr);
  auto bootstrapResult = GetBootstrap(firefoxCStr);
  if (bootstrapResult.isErr()) {
    fprintf(stderr, "Error bootstrapping");
    return -1;
  }

  gBootstrap = bootstrapResult.unwrap();

  // The Taskbar Tab to show: -taskbar-tab <id>, or MozTaskbarTabID in
  // Info.plist for a bundle made for one Taskbar Tab.
  NSString* taskbarTabId =
      [[NSBundle mainBundle] objectForInfoDictionaryKey:@"MozTaskbarTabID"];
  for (int i = 1; i + 1 < argc; i++) {
    if (strcmp(argv[i], "-taskbar-tab") == 0) {
      taskbarTabId = [NSString stringWithUTF8String:argv[i + 1]];
    }
  }
  const char* id = taskbarTabId ? [taskbarTabId UTF8String] : "";
  nsresult rv = gBootstrap->XRE_InitPWAProcess(id, argc, argv);
  return NS_SUCCEEDED(rv) ? 0 : 1;
}