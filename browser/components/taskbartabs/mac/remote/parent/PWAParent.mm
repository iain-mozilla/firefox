/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAParent.h"

#include "PWAManager.h"
#include "PWAWindowParent.h"
#include "mozilla/ipc/Endpoint.h"
#include "nsComponentManagerUtils.h"
#include "nsIMutableArray.h"
#include "nsIObserver.h"
#include "nsIWritablePropertyBag2.h"
#include "nsISupportsPrimitives.h"
#include "nsIWindowWatcher.h"
#include "nsPrintfCString.h"
#include "nsServiceManagerUtils.h"
#include "mozIDOMWindow.h"

namespace mozilla::pwa {

PWAParent::PWAParent(PWAProcessHost* aHost, uint32_t aRemoteId)
    : mHost(aHost), mRemoteId(aRemoteId) {}

PWAParent::~PWAParent() = default;

void PWAParent::ActorDestroy(ActorDestroyReason aWhy) {
  mHost->OnPWADestroyed();
}

ipc::IPCResult PWAParent::RecvChildConnected(const nsCString& aTaskbarTabId,
                                             const nsCString& aURL) {
  nsCOMPtr<nsIObserver> taskbarTabs =
      do_GetService("@mozilla.org/browser/taskbar-tabs-pwa;1");
  nsCOMPtr<nsIWritablePropertyBag2> details =
      do_CreateInstance("@mozilla.org/hash-property-bag;1");
  if (taskbarTabs && details) {
    details->SetPropertyAsUint32(u"remoteId"_ns, mRemoteId);
    details->SetPropertyAsACString(u"taskbarTabId"_ns, aTaskbarTabId);
    details->SetPropertyAsAUTF8String(u"url"_ns, aURL);
    taskbarTabs->Observe(details, "pwa-connected", nullptr);
    return IPC_OK();
  }

  nsCOMPtr<nsIMutableArray> args = do_CreateInstance(NS_ARRAY_CONTRACTID);
  nsCOMPtr<nsISupportsString> url =
      do_CreateInstance(NS_SUPPORTS_STRING_CONTRACTID);
  url->SetData(u"about:home"_ns);
  args->AppendElement(url);

  nsPrintfCString features(
      "chrome,all,dialog=no,resizable,width=1024,height=700,remoteid=%u",
      mRemoteId);
  nsCOMPtr<nsIWindowWatcher> wwatch(do_GetService(NS_WINDOWWATCHER_CONTRACTID));
  nsCOMPtr<mozIDOMWindowProxy> window;
  nsresult rv =
      wwatch->OpenWindow(nullptr, "chrome://browser/content/browser.xhtml"_ns,
                         u"_blank"_ns, features, args, getter_AddRefs(window));
  if (NS_FAILED(rv)) {
    NS_WARNING("Failed to open a window for the PWA process");
  }
  return IPC_OK();
}

bool PWAParent::OpenWindow(PWAWindowParent* aWindow,
                           const DesktopIntRect& aFrame,
                           const widget::RemoteWindowStyle& aStyle,
                           uint32_t aLayerContextId) {
  if (!CanSend()) {
    return false;
  }

  ipc::Endpoint<PPWAWindowParent> parent;
  ipc::Endpoint<PPWAWindowChild> child;
  nsresult rv =
      PPWAWindow::CreateEndpoints(ipc::EndpointProcInfo::Current(),
                                  OtherEndpointProcInfo(), &parent, &child);
  if (NS_FAILED(rv)) {
    return false;
  }

  if (!SendCreatePWAWindow(std::move(child), aFrame, aStyle, aLayerContextId)) {
    return false;
  }
  return parent.Bind(aWindow);
}

}  // namespace mozilla::pwa
