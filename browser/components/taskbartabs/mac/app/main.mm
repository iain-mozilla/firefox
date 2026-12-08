/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "mozilla/Bootstrap.h"
#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>

using namespace mozilla;

Bootstrap::UniquePtr gBootstrap;

// Returns the value after aFlag on the command line, or nil.
static NSString* ArgumentValue(int argc, char* argv[], const char* aFlag) {
  for (int i = 1; i + 1 < argc; i++) {
    if (strcmp(argv[i], aFlag) == 0) {
      return [NSString stringWithUTF8String:argv[i + 1]];
    }
  }
  return nil;
}

// Starts Firefox without a window, Dock icon or menu bar. It becomes visible
// when the user opens it.
static void LaunchFirefoxInBackground(NSURL* aAppURL, NSString* aProfilePath) {
  NSMutableArray<NSString*>* arguments =
      [NSMutableArray arrayWithObject:@"-silentmode"];
  if (aProfilePath) {
    [arguments addObjectsFromArray:@[ @"-profile", aProfilePath ]];
  }

  NSMutableDictionary<NSString*, NSString*>* environment =
      [NSMutableDictionary dictionary];
  NSDictionary<NSString*, NSString*>* ourEnvironment =
      NSProcessInfo.processInfo.environment;
  for (NSString* name in @[ @"MOZ_LOG", @"MOZ_LOG_FILE" ]) {
    if (NSString* value = ourEnvironment[name]) {
      environment[name] = value;
    }
  }

  NSWorkspaceOpenConfiguration* configuration =
      [NSWorkspaceOpenConfiguration configuration];
  configuration.arguments = arguments;
  configuration.environment = environment;
  configuration.activates = NO;
  configuration.addsToRecentItems = NO;
  configuration.promptsUserIfNeeded = NO;
  configuration.createsNewApplicationInstance = YES;
  [NSWorkspace.sharedWorkspace
      openApplicationAtURL:aAppURL
             configuration:configuration
         completionHandler:^(NSRunningApplication* aApp, NSError* aError) {
           if (aError) {
             NSLog(@"Couldn't launch Firefox: %@", aError);
           }
         }];
}

// Returns the Firefox app to use: the bundle's MozFirefoxPath, else the app
// this bundle is inside, else NightlyDebug.app next to this bundle.
static NSString* FirefoxAppPath(NSBundle* aBundle) {
  if (NSString* path = [aBundle objectForInfoDictionaryKey:@"MozFirefoxPath"]) {
    return path;
  }
  NSString* parentPath = aBundle.bundlePath.stringByDeletingLastPathComponent;
  if ([parentPath.lastPathComponent isEqualToString:@"MacOS"]) {
    return parentPath.stringByDeletingLastPathComponent
        .stringByDeletingLastPathComponent;
  }
  return [parentPath stringByAppendingPathComponent:@"NightlyDebug.app"];
}

static bool IsAppRunning(NSURL* aAppURL) {
  NSString* path = aAppURL.URLByResolvingSymlinksInPath.path;
  for (NSRunningApplication* app in NSWorkspace.sharedWorkspace
           .runningApplications) {
    if ([app.bundleURL.URLByResolvingSymlinksInPath.path
            isEqualToString:path]) {
      return true;
    }
  }
  return false;
}

int main(int argc, char* argv[]) {
  NSBundle* bundle = [NSBundle mainBundle];
  NSString* firefoxAppPath = FirefoxAppPath(bundle);
  NSString* firefoxPath =
      [firefoxAppPath stringByAppendingPathComponent:@"Contents/MacOS/firefox"];

  const char* firefoxCStr = firefoxPath.fileSystemRepresentation;

  NSLog(@"Using firefox at %s", firefoxCStr);
  auto bootstrapResult = GetBootstrap(firefoxCStr);
  if (bootstrapResult.isErr()) {
    fprintf(stderr, "Error bootstrapping");
    return -1;
  }

  gBootstrap = bootstrapResult.unwrap();

  // The web app to show, and the profile it belongs to. Each comes from the
  // command line or else the bundle's Info.plist: -taskbar-tab <id> or
  // MozTaskbarTabID, -url <url> or MozPWAURL, and -profile <path> or
  // MozProfilePath. Firefox finds the Taskbar Tab by ID, then by URL, and
  // creates one for a URL without one.
  NSString* taskbarTabId =
      ArgumentValue(argc, argv, "-taskbar-tab")
          ?: [bundle objectForInfoDictionaryKey:@"MozTaskbarTabID"];
  NSString* url = ArgumentValue(argc, argv, "-url")
                      ?: [bundle objectForInfoDictionaryKey:@"MozPWAURL"];
  NSString* profilePath =
      ArgumentValue(argc, argv, "-profile")
          ?: [bundle objectForInfoDictionaryKey:@"MozProfilePath"];

  // Opening Firefox while it's running would show a browser window, so only
  // launch it if it isn't. XRE_InitPWAProcess waits for it to start.
  NSURL* firefoxAppURL = [NSURL fileURLWithPath:firefoxAppPath];
  if (!IsAppRunning(firefoxAppURL)) {
    LaunchFirefoxInBackground(firefoxAppURL, profilePath);
  }

  const char* id = taskbarTabId ? [taskbarTabId UTF8String] : "";
  const char* urlCStr = url ? [url UTF8String] : "";
  nsresult rv = gBootstrap->XRE_InitPWAProcess(id, urlCStr, argc, argv);
  return NS_SUCCEEDED(rv) ? 0 : 1;
}
