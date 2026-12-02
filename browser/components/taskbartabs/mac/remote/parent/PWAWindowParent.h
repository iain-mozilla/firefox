/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_pwa_PWAWindowParent_h
#define mozilla_pwa_PWAWindowParent_h

#include "mozilla/pwa/PPWAWindowParent.h"
#include "mozilla/widget/RemoteCocoaWindow.h"

namespace mozilla::pwa {

class PWAParent;

// The RemoteNativeWindow for an nsCocoaWindow shown in a PWA process. Carries
// the nsCocoaWindow's calls to the PWA's window, and that window's state and
// input back to the nsCocoaWindow.
class PWAWindowParent final : public PPWAWindowParent,
                              public widget::RemoteNativeWindow {
 public:
  NS_INLINE_DECL_THREADSAFE_REFCOUNTING(PWAWindowParent, override)

  explicit PWAWindowParent(PWAParent* aPWA);

  void Attach(widget::RemoteNativeWindowListener* aListener,
              const DesktopIntRect& aFrame,
              const widget::RemoteWindowStyle& aStyle,
              uint32_t aLayerContextId) override;
  void Detach() override;
  void SetFrame(const DesktopIntRect& aFrame) override;
  void SetStyle(const widget::RemoteWindowStyle& aStyle) override;
  void SetTitle(const nsAString& aTitle) override;
  void Show(bool aShow, bool aActivate) override;
  void SetDraggableRegion(const LayoutDeviceIntRegion& aRegion) override;
  void SetCursor(nsCursor aCursor) override;

 private:
  friend class PPWAWindowParent;

  ~PWAWindowParent();

  ipc::IPCResult RecvFrameChanged(const DesktopIntRect& aFrame);
  ipc::IPCResult RecvOcclusionChanged(const bool& aOccluded);
  ipc::IPCResult RecvKeyStateChanged(const bool& aIsKey);
  ipc::IPCResult RecvRequestClose();
  ipc::IPCResult RecvLiveResizeChanged(const bool& aInLiveResize);
  ipc::IPCResult RecvInputEvent(nsTArray<uint8_t>&& aEventData,
                                const double& aWindowX, const double& aWindowY);
  ipc::IPCResult RecvMouseExited();

  void ActorDestroy(ActorDestroyReason aWhy) override;

  void FlushPendingMove();
  void RunScheduledFlush();

  RefPtr<PWAParent> mPWA;
  // The latest mouse move or drag that hasn't been handled yet. AppKit only
  // coalesces these within one process, so the PWA sends every one, and they
  // can arrive faster than Firefox handles them.
  CGEventRef mPendingMove = nullptr;
  CGPoint mPendingMovePoint = CGPointZero;
  bool mFlushScheduled = false;
  // Cleared by Detach(), which the listener calls before it goes away.
  widget::RemoteNativeWindowListener* mListener = nullptr;
};

}  // namespace mozilla::pwa

#endif
