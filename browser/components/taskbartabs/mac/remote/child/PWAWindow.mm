/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#import <Cocoa/Cocoa.h>
#include "PWAWindowChild.h"
#include "PWAWindow.h"

@implementation PWAWindow
-(instancetype)initWithContentRect:(NSRect)aRect
    styleMask:(unsigned int)aMask
    window:(mozilla::pwa::PWAWindowChild*)aWindow
    delegate:(Delegate*)aDelegate {
  self = [super initWithContentRect:NSMakeRect(0, 0, 1024, 500)
                          styleMask:aMask
                            backing:NSBackingStoreBuffered
                              defer:NO];
  mWindow = aWindow;
  [self setDelegate:aDelegate];

  return self;
}

@end

@implementation Delegate
- (instancetype)init:(mozilla::pwa::PWAWindowChild*)window {
  mWindow = window;
  return self;
}

- (void)windowDidResize:(NSNotification*)notification {
  mWindow->UpdateState();
}

- (BOOL)windowShouldClose:(id)window {
  mWindow->SendRequestClose();
  return NO;
}

- (void)windowDidBecomeKey:(id)window {
  mWindow->SendActivated();
}

- (void)windowDidResignKey:(id)window {
  mWindow->SendDeactivated();
}

@end