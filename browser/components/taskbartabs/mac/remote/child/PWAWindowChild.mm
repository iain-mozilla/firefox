/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAWindowChild.h"

#import <Cocoa/Cocoa.h>

#include "MOZDynamicCursor.h"
#include "PWAChild.h"
#include "PWAWindow.h"
#include "mozilla/AutoRestore.h"
#include "mozilla/Logging.h"
#include "mozilla/ToString.h"
#include "nsCocoaUtils.h"

namespace mozilla::pwa {

static LazyLogModule sPWAWindowLog("PWAWindow");
#define PWA_LOG(...) MOZ_LOG(sPWAWindowLog, LogLevel::Debug, (__VA_ARGS__))

PWAWindowChild::PWAWindowChild(PWAChild* aPWA, const DesktopIntRect& aFrame,
                               const widget::RemoteWindowStyle& aStyle,
                               uint32_t aLayerContextId)
    : mPWA(aPWA), mLastFrame(aFrame) {
  PWA_LOG("[%p] Create frame=%s context=%u", this, ToString(aFrame).c_str(),
          aLayerContextId);
  NSRect frame = nsCocoaUtils::GeckoRectToCocoaRect(aFrame);
  NSWindowStyleMask styleMask =
      static_cast<NSWindowStyleMask>(aStyle.mStyleMask);
  mWindow = [[PWAWindow alloc]
      initWithContentRect:[NSWindow contentRectForFrameRect:frame
                                                  styleMask:styleMask]
                styleMask:styleMask
                  backing:NSBackingStoreBuffered
                    defer:NO];
  mWindow.releasedWhenClosed = NO;
  mWindow.restorable = NO;
  mWindow.opaque = YES;
  mWindow.contentMinSize = NSMakeSize(60, 60);
  mWindow.movableByWindowBackground = NO;
  [mWindow disableCursorRects];
  [mWindow setFrame:frame display:NO];

  mDelegate = [[PWAWindowDelegate alloc] initWithOwner:this];
  mWindow.delegate = mDelegate;

  NSView* contentView = mWindow.contentView;
  contentView.wantsLayer = YES;
  mHostView = [[PWAHostView alloc] initWithFrame:contentView.bounds
                                           owner:this
                                  layerContextId:aLayerContextId];
  [contentView addSubview:mHostView];
  ApplyStyle(aStyle);
  [mWindow makeFirstResponder:mHostView];
}

PWAWindowChild::~PWAWindowChild() { CloseWindow(); }

void PWAWindowChild::CloseWindow() {
  if (!mWindow) {
    return;
  }
  [mHostView clearOwner];
  [mDelegate clearOwner];
  mWindow.delegate = nil;
  [mWindow close];
  [mHostView release];
  mHostView = nullptr;
  [mWindow release];
  mWindow = nullptr;
  [mDelegate release];
  mDelegate = nullptr;
}

void PWAWindowChild::ApplyStyle(const widget::RemoteWindowStyle& aStyle) {
  NSRect frame = mWindow.frame;
  mWindow.styleMask = static_cast<NSWindowStyleMask>(aStyle.mStyleMask);
  mWindow.titlebarAppearsTransparent = aStyle.mTitlebarAppearsTransparent;
  mWindow.titleVisibility =
      aStyle.mTitleHidden ? NSWindowTitleHidden : NSWindowTitleVisible;
  mDrawsContentsIntoWindowFrame = aStyle.mDrawsContentsIntoWindowFrame;
  if (!NSEqualRects(frame, mWindow.frame)) {
    AutoRestore<bool> applying(mApplyingFrame);
    mApplyingFrame = true;
    [mWindow setFrame:frame display:NO];
  }
  LayoutHostView();
}

void PWAWindowChild::LayoutHostView() {
  // Cover the same part of the window as the main process's ChildView.
  NSView* contentView = mWindow.contentView;
  NSRect rect = contentView.bounds;
  if (!mDrawsContentsIntoWindowFrame &&
      (mWindow.styleMask & NSWindowStyleMaskFullSizeContentView)) {
    rect = [contentView convertRect:mWindow.contentLayoutRect fromView:nil];
  }
  mHostView.frame = rect;
  mHostView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
}

void PWAWindowChild::FrameChanged() {
  if (!mWindow) {
    return;
  }
  LayoutHostView();
  if (mApplyingFrame) {
    return;
  }
  DesktopIntRect frame = nsCocoaUtils::CocoaRectToGeckoRect(mWindow.frame);
  if (frame == mLastFrame) {
    return;
  }
  mLastFrame = frame;
  PWA_LOG("[%p] FrameChanged %s", this, ToString(frame).c_str());
  (void)SendFrameChanged(frame);
}

void PWAWindowChild::KeyStateChanged(bool aIsKey) {
  (void)SendKeyStateChanged(aIsKey);
}

void PWAWindowChild::OcclusionChanged() {
  if (mWindow) {
    (void)SendOcclusionChanged(
        !(mWindow.occlusionState & NSWindowOcclusionStateVisible));
  }
}

void PWAWindowChild::CloseRequested() { (void)SendRequestClose(); }

void PWAWindowChild::LiveResizeChanged(bool aInLiveResize) {
  (void)SendLiveResizeChanged(aInLiveResize);
}

void PWAWindowChild::ForwardEvent(NSEvent* aEvent) {
  CGEventRef cgEvent = aEvent.CGEvent;
  if (!cgEvent) {
    return;
  }
  CFDataRef data = CGEventCreateData(kCFAllocatorDefault, cgEvent);
  if (!data) {
    return;
  }
  nsTArray<uint8_t> bytes;
  bytes.AppendElements(CFDataGetBytePtr(data), CFDataGetLength(data));
  CFRelease(data);

  NSPoint location = NSZeroPoint;
  if (aEvent.type != NSEventTypeKeyDown && aEvent.type != NSEventTypeKeyUp &&
      aEvent.type != NSEventTypeFlagsChanged) {
    location = aEvent.locationInWindow;
  }
  (void)SendInputEvent(bytes, location.x, location.y);
}

void PWAWindowChild::ForwardMouseExited() { (void)SendMouseExited(); }

ipc::IPCResult PWAWindowChild::RecvSetFrame(const DesktopIntRect& aFrame) {
  if (!mWindow) {
    return IPC_OK();
  }
  mLastFrame = aFrame;
  PWA_LOG("[%p] SetFrame %s", this, ToString(aFrame).c_str());
  NSRect frame = nsCocoaUtils::GeckoRectToCocoaRect(aFrame);
  if (!NSEqualRects(frame, mWindow.frame)) {
    AutoRestore<bool> applying(mApplyingFrame);
    mApplyingFrame = true;
    [mWindow setFrame:frame display:YES];
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowChild::RecvSetStyle(
    const widget::RemoteWindowStyle& aStyle) {
  if (mWindow) {
    ApplyStyle(aStyle);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowChild::RecvSetTitle(const nsString& aTitle) {
  if (mWindow) {
    mWindow.title = nsCocoaUtils::ToNSString(aTitle);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowChild::RecvShow(const bool& aShow,
                                        const bool& aActivate) {
  if (!mWindow) {
    return IPC_OK();
  }
  PWA_LOG("[%p] Show show=%d activate=%d", this, aShow, aActivate);
  if (!aShow) {
    [mWindow orderOut:nil];
  } else if (aActivate) {
    [mWindow makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
  } else {
    [mWindow orderFront:nil];
  }
  OcclusionChanged();
  return IPC_OK();
}

ipc::IPCResult PWAWindowChild::RecvSetDraggableRegion(
    nsTArray<LayoutDeviceIntRect>&& aRects) {
  [mHostView setDraggableRects:std::move(aRects)];
  return IPC_OK();
}

ipc::IPCResult PWAWindowChild::RecvSetCursor(const uint32_t& aCursor) {
  if (aCursor >= eCursorCount) {
    return IPC_FAIL(this, "Invalid cursor");
  }
  [MOZDynamicCursor.sharedInstance
      setNonCustomCursor:nsIWidget::Cursor{static_cast<nsCursor>(aCursor)}];
  return IPC_OK();
}

ipc::IPCResult PWAWindowChild::RecvDestroy() {
  CloseWindow();
  return IPC_OK();
}

void PWAWindowChild::ActorDestroy(ActorDestroyReason aWhy) {
  CloseWindow();
  mPWA->WindowDestroyed(this);
}

}  // namespace mozilla::pwa
