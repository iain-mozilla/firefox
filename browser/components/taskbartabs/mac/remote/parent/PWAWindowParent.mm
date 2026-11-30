/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAWindowParent.h"
#include "PWAParent.h"
#include "PWAViewParent.h"
#include "mozilla/ipc/Endpoint.h"

namespace mozilla {
namespace pwa {

PWAViewParent*
PWAWindowParent::CreateView(LayoutDeviceIntRect bounds, CALayer* layer) {
  printf("*** PAWWindowParent::CreateView\n");
  PWAViewParent* view = new PWAViewParent(layer);
  mViews.AppendElement(view);

  return static_cast<PWAViewParent*>(SendPPWAViewConstructor(view, bounds, view->GetLayerContextId()));
}

PPWAViewParent*
PWAWindowParent::AllocPPWAViewParent(LayoutDeviceIntRect bounds, uint32_t layerContextId) {
  MOZ_CRASH("Should never be called.");
}

bool
PWAWindowParent::DeallocPPWAViewParent(PPWAViewParent* aActor) {
  PWAViewParent* view = static_cast<PWAViewParent*>(aActor);
  mViews.RemoveElement(view);
  return true;
}

void
PWAWindowParent::ActorDestroy(ActorDestroyReason aWhy) {
  printf("PWAWindowParent::ActorDestroy\n");
}

}
}
