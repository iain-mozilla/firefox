/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAWindowParent.h"

#include "PWAParent.h"
#include "mozilla/ipc/Endpoint.h"

namespace mozilla::pwa {

PWAWindowParent::PWAWindowParent(PWAParent* aPWA) : mPWA(aPWA) {}

void PWAWindowParent::Attach(widget::RemoteWindowHost* aHost,
                             const DesktopIntRect& aFrame,
                             const widget::RemoteWindowStyle& aStyle,
                             uint32_t aLayerContextId) {
  MOZ_ASSERT(!mHost);
  mHost = aHost;
  if (!mPWA->OpenWindow(this, aFrame, aStyle, aLayerContextId)) {
    NS_WARNING("Failed to open a window in the PWA process");
  }
}

void PWAWindowParent::Detach() {
  mHost = nullptr;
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
  if (mHost) {
    mHost->RemoteFrameChanged(aFrame);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvOcclusionChanged(const bool& aOccluded) {
  if (mHost) {
    mHost->RemoteOcclusionChanged(aOccluded);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvKeyStateChanged(const bool& aIsKey) {
  if (mHost) {
    mHost->RemoteKeyStateChanged(aIsKey);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvRequestClose() {
  if (mHost) {
    mHost->RemoteCloseRequested();
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvLiveResizeChanged(
    const bool& aInLiveResize) {
  if (mHost) {
    mHost->RemoteLiveResizeChanged(aInLiveResize);
  }
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvInputEvent(nsTArray<uint8_t>&& aEventData,
                                               const double& aWindowX,
                                               const double& aWindowY) {
  if (!mHost) {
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
  mHost->RemoteInputEvent(event, CGPointMake(aWindowX, aWindowY));
  CFRelease(event);
  return IPC_OK();
}

ipc::IPCResult PWAWindowParent::RecvMouseExited() {
  if (mHost) {
    mHost->RemoteMouseExited();
  }
  return IPC_OK();
}

void PWAWindowParent::ActorDestroy(ActorDestroyReason aWhy) {
  if (widget::RemoteWindowHost* host = std::exchange(mHost, nullptr)) {
    host->RemoteDisconnected();
  }
}

}  // namespace mozilla::pwa
