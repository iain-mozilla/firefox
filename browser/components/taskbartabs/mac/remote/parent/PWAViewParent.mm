/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAViewParent.h"

#import <QuartzCore/CALayer.h>
#include "CocoaPrivate.h"

namespace mozilla {
namespace pwa {

PWAViewParent::PWAViewParent(CALayer* layer): mLayer(layer) {
  CGSConnection connection_id = _CGSDefaultConnection();
  mCAContext = [CAContext contextWithCGSConnection:connection_id
                                           options:@{}];
  [mCAContext retain];

  [mCAContext setLayer:mLayer];
}

uint32_t
PWAViewParent::GetLayerContextId() {
  return [mCAContext contextId];
}

PWAViewParent::~PWAViewParent() {
  [mCAContext release];
}
} // namespace pwa
} // namespace mozilla