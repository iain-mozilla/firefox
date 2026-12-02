/* -*- Mode: C++; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_widget_RemoteCocoaWindow_h
#define mozilla_widget_RemoteCocoaWindow_h

#include <CoreGraphics/CoreGraphics.h>

#include "Units.h"
#include "nsISupportsImpl.h"
#include "nsIWidget.h"
#include "nsStringFwd.h"

namespace mozilla::widget {

// The parts of an NSWindow's appearance that the process displaying a remote
// window has to match so that the content lines up with the titlebar.
struct RemoteWindowStyle {
  uint64_t mStyleMask = 0;
  bool mTitlebarAppearsTransparent = false;
  bool mTitleHidden = false;
  bool mDrawsContentsIntoWindowFrame = false;

  bool operator==(const RemoteWindowStyle&) const = default;
};

// Hears from a RemoteNativeWindow: its state changes and input. Implemented by
// nsCocoaWindow, in Firefox.
class RemoteNativeWindowListener {
 public:
  // aFrame is the window frame in desktop pixels.
  virtual void RemoteFrameChanged(const DesktopIntRect& aFrame) = 0;
  virtual void RemoteOcclusionChanged(bool aOccluded) = 0;
  virtual void RemoteKeyStateChanged(bool aIsKey) = 0;
  virtual void RemoteCloseRequested() = 0;
  virtual void RemoteLiveResizeChanged(bool aInLiveResize) = 0;
  // aWindowPoint is the event location in Cocoa coordinates relative to the
  // bottom-left of the window frame, ignored for keyboard events.
  virtual void RemoteInputEvent(CGEventRef aEvent, CGPoint aWindowPoint) = 0;
  virtual void RemoteMouseExited() = 0;
  virtual void RemoteDisconnected() = 0;
};

// Firefox's handle to the native window that displays an nsCocoaWindow in
// another process, such as a PWA process. The nsCocoaWindow keeps its own
// NSWindow off screen, exports its root CALayer through a CAContext, and
// mirrors its state to the native window through this interface.
class RemoteNativeWindow {
 public:
  NS_INLINE_DECL_PURE_VIRTUAL_REFCOUNTING

  virtual void Attach(RemoteNativeWindowListener* aListener,
                      const DesktopIntRect& aFrame,
                      const RemoteWindowStyle& aStyle,
                      uint32_t aLayerContextId) = 0;
  virtual void Detach() = 0;
  virtual void SetFrame(const DesktopIntRect& aFrame) = 0;
  virtual void SetStyle(const RemoteWindowStyle& aStyle) = 0;
  virtual void SetTitle(const nsAString& aTitle) = 0;
  virtual void Show(bool aShow, bool aActivate) = 0;
  // aRegion is the part of the window that drags it, in device pixels
  // relative to the top-left of the window's ChildView.
  virtual void SetDraggableRegion(const LayoutDeviceIntRegion& aRegion) = 0;
  virtual void SetCursor(nsCursor aCursor) = 0;

 protected:
  virtual ~RemoteNativeWindow() = default;
};

already_AddRefed<nsIWidget> CreateRemoteTopLevelWindow(
    RemoteNativeWindow* aNativeWindow);

}  // namespace mozilla::widget

#endif  // mozilla_widget_RemoteCocoaWindow_h
