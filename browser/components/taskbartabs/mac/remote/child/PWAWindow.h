/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_pwa_PWAWindow_h
#define mozilla_pwa_PWAWindow_h

#import <Cocoa/Cocoa.h>

#include "Units.h"
#include "nsTArray.h"

namespace mozilla::pwa {
class PWAWindowChild;
}

@interface PWAWindow : NSWindow
@end

// Forwards window state changes to the PWAWindowChild.
@interface PWAWindowDelegate : NSObject <NSWindowDelegate> {
  mozilla::pwa::PWAWindowChild* mOwner;  // [WEAK]
}
- (instancetype)initWithOwner:(mozilla::pwa::PWAWindowChild*)aOwner;
- (void)clearOwner;
@end

// Shows the main process's layer tree and forwards input to it.
@interface PWAHostView : NSView {
  mozilla::pwa::PWAWindowChild* mOwner;  // [WEAK]
  CALayer* mLayerHost;                   // [STRONG]
  NSTrackingArea* mTrackingArea;         // [STRONG]
  nsTArray<mozilla::LayoutDeviceIntRect> mDraggableRects;
}
- (instancetype)initWithFrame:(NSRect)aFrame
                        owner:(mozilla::pwa::PWAWindowChild*)aOwner
               layerContextId:(uint32_t)aContextId;
- (void)clearOwner;
- (void)setDraggableRects:(nsTArray<mozilla::LayoutDeviceIntRect>&&)aRects;
@end

#endif
