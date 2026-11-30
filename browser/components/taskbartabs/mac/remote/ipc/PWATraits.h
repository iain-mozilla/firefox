/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef mozilla_pwa_Traits_h
#define mozilla_pwa_Traits_h

#include "mozilla/widget/InitData.h"
#include "ipc/IPCMessageUtils.h"

using mozilla::widget::BorderStyle;

template<>
struct IPC::ParamTraits<BorderStyle>
  : public ContiguousEnumSerializer<BorderStyle,
      BorderStyle::Default, BorderStyle(1 << 8)> {};

#endif