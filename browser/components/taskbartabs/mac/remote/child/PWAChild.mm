/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAChild.h"
#include "PWAWindowChild.h"

#include <string.h>
#include "mozilla/ipc/ProcessUtils.h"
#include "nsThreadManager.h"
#include "nsDebugImpl.h"
#include "mozilla/ipc/Endpoint.h"

using mozilla::widget::BorderStyle;

namespace mozilla {
namespace pwa {

PWAChild::PWAChild(ProcessId aProcessId) : mParentPid(aProcessId) {}

static void
handleToArgv(char* str, const char** name, const char** handle) {
  char* colon = strchr(str, ':');
  *colon = '\0';
  *name = str;
  *handle = colon + 1;
}

const char* handleArgv[5];
bool PWAChild::Init(const char* parentBuildID,
                    std::vector<nsCString> sharedMemoryHandles,
                    mozilla::ipc::UntypedEndpoint&& aEndPoint) {
  for (auto handle : sharedMemoryHandles) {
    printf("handle: %s\n", handle.get());
  }

  const char* name;
  handleToArgv((char*)sharedMemoryHandles[0].get(), &name, &handleArgv[2]);

  handleArgv[0] = nullptr;

  printf("Name 1: %s\n", name);
  nsPrintfCString arg("-%s", name);
  handleArgv[1] = arg.get();

  handleToArgv((char*)sharedMemoryHandles[1].get(), &name, &handleArgv[4]);
  printf("Name 2: %s\n", name);
  nsPrintfCString arg2("-%s", name);
  handleArgv[3] = arg2.get();

  for (int i = 1; i < 5; i++) {
    printf("[%d]: %s\n", i, handleArgv[i]);
  }

  if (!mozilla::ipc::ProcessChild::InitPrefs(5, (char**)handleArgv)) {
    printf("*** No prefs\n");
    return false;
  }

  if (NS_WARN_IF(NS_FAILED(nsThreadManager::get().Init()))) {
    printf("*** No threads\n");
    return false;
  }

  nsDebugImpl::SetMultiprocessMode("PWA");
  mozilla::ipc::SetThisProcessName("PWA Process");

  if (NS_WARN_IF(!aEndPoint.Bind(this))) {
    return false;
  }

  MessageChannel* channel = GetIPCChannel();
  channel->SetAbortOnError(true);

  // Require that our code came from the same build as the main process
  if (channel && !channel->SendBuildIDsMatchMessage(parentBuildID)) {
    NS_WARNING("Failed to send BuildID message of BuildID for PWA "
    "process does not match parent process.");
    mozilla::ipc::ProcessChild::QuickExit();
  }

  // Start crash reporter
  // mozilla::ipc::CrashReporterClient::InitSingleton(this);

  if (NS_FAILED(NS_InitMinimalXPCOM())) {
    return false;
  }

  printf("Sending hello\n");
  if (!SendChildConnected()) {
    printf("Failed to send ChildConnected\n");
    return false;
  }

  printf("Returning\n");
  return true;
}

PWAChild::~PWAChild() {
#ifndef NS_FREE_PERMANENT_DATA
  mozilla::ipc::ProcessChild::QuickExit();
#endif
  // Shutdown crash reporter
  // mozilla::ipc::CreateReporterClient::DestroySingleton();

  XRE_ShutdownChildProcess();
}

mozilla::ipc::IPCResult PWAChild::RecvCreatePWAWindow(
    Endpoint<PPWAWindowChild>&& aEndPoint, DesktopIntRect aOuterBounds,
    LayoutDeviceIntRect aInnerBounds, BorderStyle aBorderStyle) {
  printf("RecvCreatePWAWindowChild\n");

  mPWAWindowChild = new PWAWindowChild(aOuterBounds, aInnerBounds, aBorderStyle);

  printf("Binding on %d, %d\n", base::GetCurrentProcId(), XRE_GetChildID());
  DebugOnly<bool> ok = aEndPoint.Bind(mPWAWindowChild);
  MOZ_ASSERT(ok);

  return IPC_OK();
}

} // namespace pwa
} // namespace mozilla