/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAParent.h"
#include "PWAManager.h"
#include "PWAWindowParent.h"
#include "nsAppRunner.h"
#include "nsComponentManagerUtils.h"
#include "nsIWindowWatcher.h"
#include "nsIMutableArray.h"
#include "nsISupportsPrimitives.h"
#include "mozilla/ipc/IOThread.h"

namespace mozilla {
namespace pwa {

PWAParent::PWAParent(PWAProcessHost* host, uint32_t remoteId) : mHost(host), mRemoteId(remoteId) {
}

bool PWAParent::Init() {
  printf("PWAParent::Init()\n");
  return true;
}

void PWAParent::ActorDestroy(ActorDestroyReason aWhy) {
  if (aWhy == AbnormalShutdown) {
    // GenerateCrashReport(OtherPid());
  }

  mHost->mPWAParent = nullptr;
}

PWAParent::~PWAParent() {
  printf("Deleting PWAParent\n");
  // Manager::GetInstance()->mWeakActors.RemoveElement(WeakPtr(this));
}

void PWAParent::Shutdown() {
}

ipc::IPCResult PWAParent::RecvChildConnected() {
  printf("*** Received child connected\n");

  printf("Creating window\n");

  nsCOMPtr<nsIMutableArray> args = do_CreateInstance(NS_ARRAY_CONTRACTID);
  nsCOMPtr<nsISupportsString> homepage = do_CreateInstance(NS_SUPPORTS_STRING_CONTRACTID);
  homepage->SetData(u"about:home"_ns);
  args->AppendElement(homepage);

  nsCOMPtr<mozIDOMWindowProxy> window;
  nsPrintfCString features("chrome,width=1024,height=500,all,centerscreen,resizable,dialog=no,remoteid=%d", mRemoteId);

  nsCOMPtr<nsIWindowWatcher> wwatch(do_GetService(NS_WINDOWWATCHER_CONTRACTID));
  wwatch->OpenWindow(nullptr, "chrome://browser/content/browser.xhtml"_ns, u"_blank"_ns,
                     features, args, getter_AddRefs(window));

  return IPC_OK();
}

already_AddRefed<PWAWindowParent>
PWAParent::CreateRemoteWindow() {
  if (!mHost->MakeBridgeAndResolve()) {
    printf("Error MakeBridgetAndResolve\n");
  }

  RefPtr<PWAWindowParent> parent = new PWAWindowParent();
  DebugOnly<bool> ok = mHost->mParentEndpoint.Bind(parent);
  MOZ_ASSERT(ok);

  return parent.forget();
}

} // namespace pwa
} // namespace mozilla
