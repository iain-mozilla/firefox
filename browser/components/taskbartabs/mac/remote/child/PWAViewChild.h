/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef PWAViewChild_h
#define PWAViewChild_h

#include "mozilla/pwa/PPWAViewChild.h"

#ifdef __OBJC__
@class PWANSView;
@class NSView;
@class CALayerHost;
#else
using PWANSView = void;
using NSView = void;
using CALayerHost = void;
#endif

namespace mozilla {
namespace pwa {

class PWAViewChild : public PPWAViewChild {
 public:
  NS_INLINE_DECL_THREADSAFE_REFCOUNTING(PWAViewChild, override);

  explicit PWAViewChild(PWAWindowChild* aWindow, NSView* windowView, LayoutDeviceIntRect bounds, uint32_t layerContextId);

  void UpdateState();

  ipc::IPCResult RecvShow(bool state);
  ipc::IPCResult RecvDestroy();

 private:
  ~PWAViewChild();

  RefPtr<PWAWindowChild> mWindow;
  PWANSView* mView;
  CALayerHost* mRemoteLayer;
  bool mVisible;
};

} // namespace pwa
} // namespace mozilla

#endif