/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_pwa_PWAWindowChild_h
#define mozilla_pwa_PWAWindowChild_h

#include "mozilla/pwa/PPWAWindowChild.h"
#include "mozilla/widget/RemoteCocoaWindow.h"

#ifdef __OBJC__
@class NSEvent;
@class PWAHostView;
@class PWAWindow;
@class PWAWindowDelegate;
#else
using NSEvent = void;
using PWAHostView = void;
using PWAWindow = void;
using PWAWindowDelegate = void;
#endif

namespace mozilla::pwa {

class PWAChild;

// A native window that displays an nsCocoaWindow of the main process.
class PWAWindowChild final : public PPWAWindowChild {
 public:
  NS_INLINE_DECL_THREADSAFE_REFCOUNTING(PWAWindowChild, override)

  PWAWindowChild(PWAChild* aPWA, const DesktopIntRect& aFrame,
                 const widget::RemoteWindowStyle& aStyle,
                 uint32_t aLayerContextId);

  void FrameChanged();
  void KeyStateChanged(bool aIsKey);
  void OcclusionChanged();
  void CloseRequested();
  void LiveResizeChanged(bool aInLiveResize);
  void ForwardEvent(NSEvent* aEvent);
  void ForwardMouseExited();

 private:
  friend class PPWAWindowChild;

  ~PWAWindowChild();

  ipc::IPCResult RecvSetFrame(const DesktopIntRect& aFrame);
  ipc::IPCResult RecvSetStyle(const widget::RemoteWindowStyle& aStyle);
  ipc::IPCResult RecvSetTitle(const nsString& aTitle);
  ipc::IPCResult RecvShow(const bool& aShow, const bool& aActivate);
  ipc::IPCResult RecvSetDraggableRegion(nsTArray<LayoutDeviceIntRect>&& aRects);
  ipc::IPCResult RecvSetCursor(const uint32_t& aCursor);
  ipc::IPCResult RecvDestroy();
  void ActorDestroy(ActorDestroyReason aWhy) override;

  void ApplyStyle(const widget::RemoteWindowStyle& aStyle);
  void LayoutHostView();
  void CloseWindow();

  RefPtr<PWAChild> mPWA;
  PWAWindow* mWindow = nullptr;            // [STRONG]
  PWAWindowDelegate* mDelegate = nullptr;  // [STRONG]
  PWAHostView* mHostView = nullptr;        // [STRONG]
  DesktopIntRect mLastFrame;
  bool mDrawsContentsIntoWindowFrame = false;
  bool mApplyingFrame = false;
};

}  // namespace mozilla::pwa

#endif
