/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_pwa_PWATraits_h
#define mozilla_pwa_PWATraits_h

#include "ipc/IPCMessageUtils.h"
#include "mozilla/widget/RemoteCocoaWindow.h"

namespace IPC {

DEFINE_IPC_SERIALIZER_WITH_FIELDS(mozilla::widget::RemoteWindowStyle,
                                  mStyleMask, mTitlebarAppearsTransparent,
                                  mTitleHidden, mDrawsContentsIntoWindowFrame);

}  // namespace IPC

#endif
