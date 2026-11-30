/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#import <AppKit/AppKit.h>
#include <Foundation/Foundation.h>
#include <cstdint>

#include "PWAChild.h"
#include "PWAViewChild.h"
#include "PWAWindowChild.h"
#include "PWAWindow.h"

#include "../../../../../../widget/cocoa/nsCocoaWindow.h"

using mozilla::widget::BorderStyle;

namespace mozilla {
namespace pwa {

// Find the screen that overlaps aRect the most,
// if none are found, default to the mainScreen
static NSScreen* FindTargetScreenForRect(const DesktopIntRect& aRect) {
  NSScreen* targetScreen = [NSScreen mainScreen];
  int largestIntersectArea = 0;

  for (NSScreen* screen in [NSScreen screens]) {
    DesktopIntRect screenRect = nsCocoaUtils::CocoaRectToGeckoRect([screen visibleFrame]);
    screenRect = screenRect.Intersect(aRect);
    int area = screenRect.width * screenRect.height;
    if (area > largestIntersectArea) {
      largestIntersectArea = area;
      targetScreen = screen;
    }
  }

  return targetScreen;
}

static unsigned int WindowMaskForBorderStyle(BorderStyle aBorderStyle) {
  bool allOrDefault = (aBorderStyle == BorderStyle::All || aBorderStyle == BorderStyle::Default);

  /* Apple's docs on NSWindow styles says that "a window's style mask should
   * include NSTitledWindowMask if it includes any of the others [besides
   * NSBorderlessWindowMask]". This implies that a borderless window
   * shouldn't have any other styles than NSBorderlessWindowMasl
   */
  if (!allOrDefault && !(aBorderStyle & BorderStyle::Title)) {
    return NSBorderlessWindowMask;
  }

  unsigned int mask = NSTitledWindowMask | NSClosableWindowMask;
  if (allOrDefault || aBorderStyle & BorderStyle::Minimize) {
    mask |= NSMiniaturizableWindowMask;
  }
  if (allOrDefault || aBorderStyle & BorderStyle::ResizeH) {
    mask |= NSResizableWindowMask;
  }

  return mask;
}

PWAWindowChild::PWAWindowChild(DesktopIntRect aOuterBounds,
    LayoutDeviceIntRect aInnerBounds, BorderStyle aBorderStyle) {
  MOZ_ASSERT(XRE_IsPWAProcess());
  printf("*** PWAWindowChild ctor\n");

  NSScreen *screen = FindTargetScreenForRect(aOuterBounds);
  CGFloat scale = nsCocoaUtils::GetBackingScaleFactor(screen);
  NSRect contentRect = nsCocoaUtils::GeckoRectToCocoaRectDevPix(aInnerBounds, scale);

  unsigned int features = WindowMaskForBorderStyle(aBorderStyle);
  mDelegate = [[Delegate alloc] init:this];

  mWindow = [[PWAWindow alloc]
      initWithContentRect:contentRect
      styleMask:features
      window:this
      delegate:mDelegate];

  [mWindow setRestorable:NO];
  [mWindow disableSnapshotRestoration];
  [mWindow setOpaque:YES];
  [mWindow setContentMinSize:NSMakeSize(60, 60)];
  [mWindow disableCursorRects];
  [mWindow setMovableByWindowBackground:NO];
  [[mWindow contentView] setWantsLayer:YES];
  [[mWindow contentView] setAutoresizesSubviews:YES];
}

void
PWAWindowChild::UpdateState() {
  CGFloat scale = nsCocoaUtils::GetBackingScaleFactor(mWindow);
  NSRect frame = [mWindow contentRectForFrameRect:[mWindow frame]];
  LayoutDeviceIntRect innerBounds = nsCocoaUtils::CocoaRectToGeckoRectDevPix(frame, scale);
  DesktopIntRect outerBounds = nsCocoaUtils::CocoaRectToGeckoRect(frame);

  SendUpdateState(outerBounds, innerBounds, [mWindow isVisible]);
}

PPWAViewChild*
PWAWindowChild::AllocPPWAViewChild(LayoutDeviceIntRect bounds, uint32_t layerContextId) {
  printf("Allocating PWA View\n");
  return new PWAViewChild(this, [mWindow contentView], bounds, layerContextId);
}

ipc::IPCResult PWAWindowChild::RecvSetTitle(nsString title) {
  const unichar* uniTitle = reinterpret_cast<const unichar*>(title.get());
  // [mWindow setTitle:[NSString stringWithCharacters:uniTitle length:title.Length()]];

  return IPC_OK();
}

ipc::IPCResult
PWAWindowChild::RecvShow(bool state) {
  if (state) {
    [mWindow makeKeyAndOrderFront:nil];
  } else {
    [mWindow orderOut:nil];
  }
  UpdateState();

  return ipc::IPCResult::Ok();
}

ipc::IPCResult
PWAWindowChild::RecvDestroy() {
  [mWindow orderOut:nil];
  [mWindow dealloc]; // FIXME: Should this just call release?
  mWindow = nullptr;

  return ipc::IPCResult::Ok();
}

void PWAWindowChild::ActorDestroy(ActorDestroyReason aWhy) {
  // PWAChild::Shutdown();
}

} // namespace pwa
} // namespace mozilla
