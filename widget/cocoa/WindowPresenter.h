/* -*- Mode: C++; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_widget_WindowPresenter_h
#define mozilla_widget_WindowPresenter_h

#import <Cocoa/Cocoa.h>

#include "Units.h"
#include "nsIWidget.h"
#include "nsStringFwd.h"

class nsCocoaWindow;
@class BaseWindow;

namespace mozilla::widget {

// Does the AppKit work for an nsCocoaWindow's window, so that nsCocoaWindow
// keeps only the Gecko side. LocalWindowPresenter shows the window in this
// process; RemoteWindowPresenter shows it in another process, such as a PWA
// app. nsCocoaWindow calls these for every window without checking which kind
// it has.
class WindowPresenter {
 public:
  virtual ~WindowPresenter() = default;

  // The NSWindow class to create, given the one nsCocoaWindow would use.
  virtual Class WindowClass(Class aDefault) = 0;
  // Called once the NSWindow and ChildView exist, and when the widget is
  // destroyed.
  virtual void Attach() = 0;
  virtual void Detach() = 0;

  virtual void SetTitle(const nsAString& aTitle) = 0;
  // In Cocoa screen coordinates.
  virtual void SetFrameTopLeftPoint(NSPoint aPoint) = 0;
  virtual void SetFrame(NSRect aFrame) = 0;
  // AppKit changed the NSWindow's frame.
  virtual void FrameChanged() = 0;
  virtual void SetCustomTitlebar(bool aState) = 0;
  // aRegion is in device pixels relative to the ChildView.
  virtual void SetDraggableRegion(const LayoutDeviceIntRegion& aRegion) = 0;
  virtual void SetCursor(const nsIWidget::Cursor& aCursor) = 0;

  // Show(true) is about to show the window.
  virtual void WillShow() = 0;
  virtual void OrderFront(bool aActivate) = 0;
  virtual void OrderOut() = 0;
  // Brings a visible or minimized window to the front and activates it.
  virtual void BringToFront() = 0;

  // The layer to invalidate to get a main thread CoreAnimation transaction.
  virtual CALayer* DisplayLayer() const = 0;
  // Whether another process shows the window, so that it isn't one of
  // Firefox's own windows.
  virtual bool IsShownInAnotherProcess() const = 0;
};

// Shows the window in this process through AppKit.
class LocalWindowPresenter : public WindowPresenter {
 public:
  explicit LocalWindowPresenter(nsCocoaWindow* aOwner) : mOwner(aOwner) {}

  Class WindowClass(Class aDefault) override { return aDefault; }
  void Attach() override {}
  void Detach() override {}
  void SetTitle(const nsAString& aTitle) override;
  void SetFrameTopLeftPoint(NSPoint aPoint) override;
  void SetFrame(NSRect aFrame) override;
  void FrameChanged() override {}
  void SetCustomTitlebar(bool aState) override;
  void SetDraggableRegion(const LayoutDeviceIntRegion& aRegion) override;
  void SetCursor(const nsIWidget::Cursor& aCursor) override;
  void WillShow() override;
  void OrderFront(bool aActivate) override;
  void OrderOut() override;
  void BringToFront() override;
  CALayer* DisplayLayer() const override;
  bool IsShownInAnotherProcess() const override { return false; }

 protected:
  BaseWindow* Window() const;

  nsCocoaWindow* const mOwner;  // [WEAK] It owns us.
};

}  // namespace mozilla::widget

#endif  // mozilla_widget_WindowPresenter_h
