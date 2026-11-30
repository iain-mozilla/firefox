/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef PWAWindow_h
#define PWAWindow_h

namespace mozilla {
namespace pwa {
  class PWAWindowChild;
}
}

#import <Cocoa/Cocoa.h>
#include "PWAWindowChild.h"

@interface Delegate : NSObject <NSWindowDelegate> {
 @private
  mozilla::pwa::PWAWindowChild* mWindow;
}
@end

@interface PWAWindow : NSWindow {
 @private
  mozilla::pwa::PWAWindowChild* mWindow;
}
@end

#endif