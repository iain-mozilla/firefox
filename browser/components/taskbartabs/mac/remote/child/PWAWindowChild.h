/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef PWAWindowChild_h
#define PWAWindowChild_h

#include "mozilla/pwa/PPWAWindowChild.h"
#include "nsIWidget.h"

#ifdef __OBJC__
@class PWAWindow;
@class Delegate;
#else
using PWAWindow = void;
using Delegate = void;
#endif

namespace mozilla {
namespace pwa {
/**
 * ITopLevelActor connected to the PWA process.
 * Instances are owned by IPDL and PWAChild
 */
class PWAWindowChild final : public PPWAWindowChild {
 public:
  NS_INLINE_DECL_THREADSAFE_REFCOUNTING(PWAWindowChild, override);

  explicit PWAWindowChild(DesktopIntRect aOuterBounds,
    LayoutDeviceIntRect aInnerBounds, BorderStyle aBorderStyle);

  void UpdateState();

 private:
  friend PPWAWindowChild;
  ~PWAWindowChild() = default;

  PPWAViewChild* AllocPPWAViewChild(LayoutDeviceIntRect bounds, uint32_t layerContextId);
  ipc::IPCResult RecvSetTitle(nsString title);
  ipc::IPCResult RecvShow(bool state);
  ipc::IPCResult RecvDestroy();

  void ActorDestroy(ActorDestroyReason aWhy) override;

  PWAWindow* mWindow;
  Delegate* mDelegate;
  // already_AddRefed<nsIWidget> mWidget;
};

} // namespace pwa
} // namespace mozilla
#endif
