/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef PWAViewParent_h
#define PWAViewParent_h

#include "mozilla/pwa/PPWAViewParent.h"

#ifdef __OBJC__
@class CAContext;
@class CALayer;
#else
using CAContext = void;
using CALayer = void;
#endif

namespace mozilla {
namespace pwa {

class PWAViewParent: public PPWAViewParent {
 public:
  NS_INLINE_DECL_THREADSAFE_REFCOUNTING(PWAViewParent, override);
  explicit PWAViewParent(CALayer* layer);

  uint32_t GetLayerContextId();

 private:
  ~PWAViewParent();

  CAContext* mCAContext;
  CALayer* mLayer;
};

} // namespace pwa
} // namespace mozilla
#endif