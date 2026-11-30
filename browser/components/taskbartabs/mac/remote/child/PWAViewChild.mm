/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include <AppKit/AppKit.h>
#import <Cocoa/Cocoa.h>
#include <Foundation/Foundation.h>
#include <QuartzCore/QuartzCore.h>
#include "CocoaPrivate.h"
#include "nsCocoaUtils.h"

#include "PWAViewChild.h"

@interface PWANSView : NSView {
 @private
  mozilla::pwa::PWAViewChild* mPWAView;
  NSDate* mLastUpdate;
}
@end

@implementation PWANSView
- (instancetype)initWithFrame:(NSRect)aRect pwaView:(mozilla::pwa::PWAViewChild*)inView {
  self = [super initWithFrame:aRect];
  self.wantsLayer = YES;
  self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawDuringViewResize;
  self.layer.contentsGravity = kCAGravityTopLeft;
  [self setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  mPWAView = inView;
  mLastUpdate = nil;

  return self;
}

- (void)viewWillStartLiveResize {
  mPWAView->SendLiveResizeStarted();
}

- (void)viewDidEndLiveResize {
  mPWAView->SendLiveResizeEnded();
  mPWAView->UpdateState();
}

- (void)frameDidChange:(NSNotification*)notification {
  NSSize size = self.superview.frame.size;
  [self setFrame:NSMakeRect(0, 0, size.width, size.height)];

  if (mLastUpdate) {
    double interval = [mLastUpdate timeIntervalSinceNow];
    if (interval > -0.2) {
      return;
    }
  }

  mPWAView->UpdateState();
  mLastUpdate = [NSDate date];
}

- (BOOL)isFlipped {
  return YES;
}

- (void)drawRect:(NSRect)aRect {
  [super drawRect:aRect];
}

- (BOOL)wantsUpdateLayer {
  return YES;
}

- (BOOL)wantsBestResolutionOpenGLSurface {
  return YES;
}

@end

namespace mozilla {
namespace pwa {

using CAContextID = uint32_t;

PWAViewChild::PWAViewChild(PWAWindowChild* aWindow, NSView* windowView, LayoutDeviceIntRect bounds, CAContextID layerContextId)
    : mWindow(aWindow) {
  fprintf(stderr, "Creating child view %d,%d %dx%d\n", bounds.X(), bounds.Y(), bounds.Width(), bounds.Height());

  CGFloat scaleFactor = nsCocoaUtils::GetBackingScaleFactor(windowView);
  printf("*** Scale factory: %f\n", scaleFactor);
  NSRect rect = nsCocoaUtils::DevPixelsToCocoaPoints(bounds, scaleFactor);

  mView = [[PWANSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200) pwaView:this];
  [mView setHidden:YES];
  mVisible = false;

  mRemoteLayer = [[CALayerHost alloc] init];
  [mRemoteLayer setContextId:layerContextId];
  [mRemoteLayer setBounds:rect];
  [mRemoteLayer setAnchorPoint:CGPointMake(0, 0)];
  [mRemoteLayer setPosition:CGPointMake(0, 0)];
  [[mView layer] addSublayer:mRemoteLayer];
  [[mView layer] setBounds:rect];
  [[mView layer] setPosition:CGPointMake(0,0)];

  [windowView addSubview:mView];

  [windowView setPostsFrameChangedNotifications:YES];
  [[NSNotificationCenter defaultCenter] addObserver:mView
      selector:@selector(frameDidChange:)
      name:NSViewFrameDidChangeNotification
      object:windowView];
}

PWAViewChild::~PWAViewChild() {
}

void
PWAViewChild::UpdateState() {
  NSRect bounds = [mView frame];
  bounds.origin.x = 0;
  bounds.origin.y = 0;
  [mView setBounds:bounds];
  [mView setFrameOrigin:CGPointMake(0, 0)];
  [[mView layer] setBounds:bounds];
  [[mView layer] setPosition: CGPointMake(0, 0)];
  [mRemoteLayer setBounds:bounds];
  [mRemoteLayer setAnchorPoint:CGPointMake(0, 0)];
  [mRemoteLayer setPosition:CGPointMake(0, 0)];
  CGFloat scale = nsCocoaUtils::GetBackingScaleFactor(mView);
  LayoutDeviceIntRect gBounds = nsCocoaUtils::CocoaRectToGeckoRectDevPix(bounds, scale);
  gBounds.y = 0;

  SendUpdateState(gBounds, mVisible);
}

ipc::IPCResult
PWAViewChild::RecvShow(bool state) {
  [mView setHidden:!state];
  mVisible = state;
  UpdateState();

  return ipc::IPCResult::Ok();
}

ipc::IPCResult
PWAViewChild::RecvDestroy() {
  [mView removeFromSuperview];
  mView = nil;

  return ipc::IPCResult::Ok();
}

} // namespace pwa
} // namepace mozilla