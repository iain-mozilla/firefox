/* -*- Mode: C++; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_widget_RemoteWindowPresenter_h
#define mozilla_widget_RemoteWindowPresenter_h

#include "WindowPresenter.h"
#include "mozilla/widget/RemoteCocoaWindow.h"
#include "nsCocoaWindow.h"

// The NSWindow of a window that another process shows. It is never ordered on
// screen: ordering requests go to the RemoteWindowPresenter, and the
// visibility, key and occlusion getters report the remote window's state.
@interface RemoteToolbarWindow : ToolbarWindow
@property(nonatomic) BOOL remoteVisible;
@property(nonatomic) BOOL remoteKey;
@property(nonatomic) BOOL remoteOccluded;
@end

namespace mozilla::widget {

// Shows an nsCocoaWindow through a RemoteNativeWindow, such as a PWA process's
// window. The nsCocoaWindow keeps its NSWindow (a RemoteToolbarWindow) off
// screen as a mirror of the remote window, and exports its root CALayer
// through a CAContext.
//
// Where nsCocoaWindow reads state back from the mirror (frame, style, title,
// non-draggable region), this calls the LocalWindowPresenter to update the
// mirror and then sends the change. Where the local code would act on screen
// (ordering, activation, the cursor), it only sends.
class RemoteWindowPresenter final : public LocalWindowPresenter,
                                    public RemoteNativeWindowListener {
 public:
  RemoteWindowPresenter(nsCocoaWindow* aOwner,
                        RemoteNativeWindow* aNativeWindow);
  ~RemoteWindowPresenter() override;

  // WindowPresenter
  Class WindowClass(Class aDefault) override;
  void Attach() override;
  void Detach() override;
  void SetTitle(const nsAString& aTitle) override;
  void SetFrameTopLeftPoint(NSPoint aPoint) override;
  void SetFrame(NSRect aFrame) override;
  void FrameChanged() override;
  void SetCustomTitlebar(bool aState) override;
  void SetDraggableRegion(const LayoutDeviceIntRegion& aRegion) override;
  void SetCursor(const nsIWidget::Cursor& aCursor) override;
  void WillShow() override {}
  void OrderFront(bool aActivate) override;
  void OrderOut() override;
  void BringToFront() override;
  CALayer* DisplayLayer() const override { return mRootLayer; }
  bool IsShownInAnotherProcess() const override { return true; }

  // The RemoteToolbarWindow was asked to be ordered in or out.
  void OrderRequested(bool aShow, bool aActivate);

  // RemoteNativeWindowListener
  void RemoteFrameChanged(const DesktopIntRect& aFrame) override;
  void RemoteOcclusionChanged(bool aOccluded) override;
  void RemoteKeyStateChanged(bool aIsKey) override;
  void RemoteCloseRequested() override;
  void RemoteLiveResizeChanged(bool aInLiveResize) override;
  void RemoteInputEvent(CGEventRef aEvent, CGPoint aWindowPoint) override;
  void RemoteMouseExited() override;
  void RemoteDisconnected() override;

 private:
  RemoteToolbarWindow* RemoteWindow() const;
  RemoteWindowStyle CurrentStyle() const;
  void StyleChanged();
  void UpdateRootLayerBounds();

  // Cleared by Detach().
  RefPtr<RemoteNativeWindow> mNativeWindow;
  // The root of the layer tree that the remote process displays. It holds the
  // ChildView's root CALayer in place of the off-screen PixelHostingView.
  CALayer* mRootLayer = nil;    // [STRONG]
  id mRootLayerDelegate = nil;  // [STRONG]
  id mLayerContext = nil;       // CAContext [STRONG]
  DesktopIntRect mLastFrame;
  RemoteWindowStyle mLastStyle;
  LayoutDeviceIntRegion mLastDraggableRegion;
  bool mApplyingRemoteFrame = false;
};

}  // namespace mozilla::widget

#endif  // mozilla_widget_RemoteWindowPresenter_h
