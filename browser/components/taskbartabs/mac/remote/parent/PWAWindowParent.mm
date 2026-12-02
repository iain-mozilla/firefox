/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAWindowParent.h"

#include "PWAParent.h"
#include "mozilla/ipc/Endpoint.h"

namespace mozilla::pwa {

PWAWindowParent::PWAWindowParent(PWAParent* aPWA) : mPWA(aPWA) {}

PWAWindowParent::~PWAWindowParent() {
  if (mPendingMove) {
    CFRelease(mPendingMove);
  }
}

static bool IsMouseMoveOrDrag(CGEventType aType) {
  return aType == kCGEventMouseMoved || aType == kCGEventLeftMouseDragged ||
         aType == kCGEventRightMouseDragged ||
         aType == kCGEventOtherMouseDragged;
}

void PWAWindowParent::Attach(widget::RemoteNativeWindowListener* aListener,
                             const DesktopIntRect& aFrame,
                             const widget::RemoteWindowStyle& aStyle,
                             uint32_t aLayerContextId) {
  MOZ_ASSERT(!mListener);
  mListener = aListener;
  if (!mPWA->OpenWindow(this, aFrame, aStyle, aLayerContextId)) {
    NS_WARNING("Failed to open a window in the PWA process");
  }
}

void PWAWindowParent::Detach() {
  mListener = nullptr;
  if (CanSend()) {
    (void)SendDestroy();
    Close();
  }
}

void PWAWindowParent::SetFrame(const DesktopIntRect& aFrame) {
  if (CanSend()) {
    (void)SendSetFrame(aFrame);
  }
}

void PWAWindowParent::SetStyle(const widget::RemoteWindowStyle& aStyle) {
  if (CanSend()) {
    (void)SendSetStyle(aStyle);
  }
}

void PWAWindowParent::SetTitle(const nsAString& aTitle) {
  if (CanSend()) {
    (void)SendSetTitle(PromiseFlatString(aTitle));
  }
}

void PWAWindowParent::Show(bool aShow, bool aActivate) {
  if (CanSend()) {
    (void)SendShow(aShow, aActivate);
  }
}

void PWAWindowParent::SetDraggableRegion(const LayoutDeviceIntRegion& aRegion) {
  if (!CanSend()) {
    return;
  }
  nsTArray<LayoutDeviceIntRect> rects;
  for (auto iter = aRegion.RectIter(); !iter.Done(); iter.Next()) {
    rects.AppendElement(iter.Get());
  }
  (void)SendSetDraggableRegion(rects);
}

void PWAWindowParent::SetCursor(nsCursor aCursor) {
  if (CanSend()) {
    (void)SendSetCursor(static_cast<uint32_t>(aCursor));
  }
}

ipc::IPCResult PWAWindowParent::RecvFrameChanged(const DesktopIntRect& aFrame) {
  if (mListener) {
    mListener->RemoteFrameChanged(aFrame);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvOcclusionChanged(const bool& aOccluded) {
  if (mListener) {
    mListener->RemoteOcclusionChanged(aOccluded);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvKeyStateChanged(const bool& aIsKey) {
  if (mListener) {
    mListener->RemoteKeyStateChanged(aIsKey);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvRequestClose() {
  if (mListener) {
    mListener->RemoteCloseRequested();
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvLiveResizeChanged(
    const bool& aInLiveResize) {
  if (mListener) {
    mListener->RemoteLiveResizeChanged(aInLiveResize);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvInputEvent(nsTArray<uint8_t>&& aEventData,
                                               const double& aWindowX,
                                               const double& aWindowY) {
  if (!mListener) {
    return IPC_OK();
  }
  CFDataRef data =
      CFDataCreateWithBytesNoCopy(kCFAllocatorDefault, aEventData.Elements(),
                                  aEventData.Length(), kCFAllocatorNull);
  CGEventRef event = CGEventCreateFromData(kCFAllocatorDefault, data);
  CFRelease(data);
  if (!event) {
    return IPC_FAIL(this, "Invalid event data");
  }

  CGEventType type = CGEventGetType(event);
  if (IsMouseMoveOrDrag(type)) {
    // Keep only the latest, and handle it once the messages that have
    // already arrived are done. A move and a drag aren't merged.
    if (mPendingMove && CGEventGetType(mPendingMove) != type) {
      FlushPendingMove();
    }
    if (mPendingMove) {
      CFRelease(mPendingMove);
    }
    mPendingMove = event;
    mPendingMovePoint = CGPointMake(aWindowX, aWindowY);
    if (!mFlushScheduled) {
      mFlushScheduled = true;
      NS_DispatchToCurrentThread(
          NewRunnableMethod("PWAWindowParent::RunScheduledFlush", this,
                            &PWAWindowParent::RunScheduledFlush));
    }
    return IPC_OK();
  }

  // Anything else, such as a button release, comes after the pending move.
  FlushPendingMove();
  if (mListener) {
    mListener->RemoteInputEvent(event, CGPointMake(aWindowX, aWindowY));
  }
  CFRelease(event);
  return IPC_OK();
}

void PWAWindowParent::RunScheduledFlush() {
  mFlushScheduled = false;
  FlushPendingMove();
}

void PWAWindowParent::FlushPendingMove() {
  CGEventRef event = std::exchange(mPendingMove, nullptr);
  if (!event) {
    return;
  }
  if (mListener) {
    mListener->RemoteInputEvent(event, mPendingMovePoint);
  }
  CFRelease(event);
}

ipc::IPCResult PWAWindowParent::RecvMouseExited() {
  if (mListener) {
    mListener->RemoteMouseExited();
  }
  return IPC_OK();
}

void PWAWindowParent::ActorDestroy(ActorDestroyReason aWhy) {
  if (widget::RemoteNativeWindowListener* listener =
          std::exchange(mListener, nullptr)) {
    listener->RemoteDisconnected();
  }
}

}  // namespace mozilla::pwa
