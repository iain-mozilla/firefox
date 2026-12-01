/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_pwa_PWAParent_h
#define mozilla_pwa_PWAParent_h

#include "mozilla/pwa/PPWAParent.h"
#include "mozilla/widget/RemoteCocoaWindow.h"
#include "nsString.h"

namespace mozilla::pwa {

class PWAProcessHost;
class PWAWindowParent;

class PWAParent final : public PPWAParent {
 public:
  NS_INLINE_DECL_THREADSAFE_REFCOUNTING(PWAParent, override)

  PWAParent(PWAProcessHost* aHost, uint32_t aRemoteId);

  // Opens a native window in the PWA process and binds aWindow to it.
  bool OpenWindow(PWAWindowParent* aWindow, const DesktopIntRect& aFrame,
                  const widget::RemoteWindowStyle& aStyle,
                  uint32_t aLayerContextId);

 private:
  friend class PPWAParent;

  ~PWAParent();

  ipc::IPCResult RecvChildConnected(const nsCString& aTaskbarTabId,
                                    const nsCString& aURL);
  ipc::IPCResult RecvInitCrashReporter(const CrashReporterInitArgs& aInitArgs) {
    return IPC_OK();
  }
  void ActorDestroy(ActorDestroyReason aWhy) override;

  RefPtr<PWAProcessHost> mHost;
  uint32_t mRemoteId;
};

}  // namespace mozilla::pwa

#endif
