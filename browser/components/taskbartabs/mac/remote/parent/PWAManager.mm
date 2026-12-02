/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAManager.h"
#include "ConnectionError.h"
#include "PWAParent.h"

#include "mozilla/ipc/IOThread.h"
#include "mozilla/ipc/ProtocolUtils.h"
#include "mozilla/pwa/PWAConnectionUtils.h"
#include "mozilla/pwa/PWAWindowParent.h"
#include "mozilla/widget/RemoteCocoaWindow.h"
#include "chrome/common/chrome_switches.h"
#include "chrome/common/process_watcher.h"
#include "chrome/common/mach_ipc_mac.h"
#include "mozilla/Components.h"
#include "mozilla/MozPromise.h"
#include "mozilla/TextUtils.h"
#include "mozilla/Services.h"
#include "mozilla/UniquePtr.h"
#include "nsAppRunner.h"
#include "nsIThread.h"
#include "nsThreadUtils.h"
#include "nsIWidget.h"
#include "nsIAppStartup.h"
#include "nsIObserverService.h"
#include "nsCRT.h"

#import <AppKit/AppKit.h>
#include <mach/message.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <servers/bootstrap.h>
#include <cstdint>

using namespace mozilla;

namespace mozilla {
namespace pwa {

void PWAProcessHost::InitAfterConnect(bool aSucceeded) {
  MOZ_ASSERT(NS_IsMainThread());
  MOZ_ASSERT(!mPWAParent);

  if (!aSucceeded) {
    return;
  }

  mPWAParent = MakeRefPtr<PWAParent>(this, mRemoteId);
  DebugOnly<bool> rv = TakeInitialEndpoint().Bind(mPWAParent.get());
  MOZ_ASSERT(rv);
}

// Shared memory handles are turned into name,handle,size tuples (unlike for
// processes that use commandline args where the name is the command line
// argument). ":" is chosen to match GeckoArgs.cpp, but it means that @name
// cannot contain ":", which shouldn't be a problem, but calling it out here to
// make sure.
nsCString SerializeSharedMemoryHandle(
    const nsCString& name, ipc::ReadOnlySharedMemoryHandle handle,
    std::vector<UniqueMachSendRight>* sendRights) {
  auto size = handle.Size();
  auto platformHandle = std::move(handle).TakePlatformHandle();
  MOZ_ASSERT(platformHandle, "shmem platform handle is invalid");

  sendRights->push_back(std::move(platformHandle));
  uint32_t position = sendRights->size() - 1;

  nsCString arg = nsPrintfCString("%s:%d:%llu", name.get(), position, size);

  return arg;
}

RefPtr<ProcessConnectionPromise> PWAProcessHost::SetupConnection() {
  geckoargs::ChildProcessArgs args;

  MOZ_ASSERT(NS_IsMainThread());

  if (mConnectionPromise) {
    return mConnectionPromise;
  }

  mPrefSerializer = std::make_unique<ipc::SharedPreferenceSerializer>();
  if (!mPrefSerializer->SerializeToSharedMemory(GeckoProcessType_PWA, {})) {
    return ProcessConnectionPromise::CreateAndReject(-1, __func__);
    ;
  }

  // Get the preferences handles
  auto prefsHandle = mPrefSerializer->GetPrefsHandle().Clone();
  MOZ_RELEASE_ASSERT(prefsHandle, "failed to clone prefs handle");
  auto prefMapHandle = mPrefSerializer->GetPrefMapHandle().Clone();
  MOZ_RELEASE_ASSERT(prefMapHandle, "failed to clone pref map handle");

  auto prefsStr = SerializeSharedMemoryHandle(
      "prefsHandle"_ns, std::move(prefsHandle), &mSendRights);
  auto prefMapStr = SerializeSharedMemoryHandle(
      "prefMapHandle"_ns, std::move(prefMapHandle), &mSendRights);
  mSharedMemoryHandles.push_back(std::move(prefsStr));
  mSharedMemoryHandles.push_back(std::move(prefMapStr));

  mConnectionPromise =
      mozilla::InvokeAsync(XRE_GetAsyncIOEventTarget(), this, __func__,
                           &PWAProcessHost::InitializeChannel)
          ->Then(
              XRE_GetAsyncIOEventTarget(), __func__,
              [](bool aResult) {
                return ProcessConnectionPromise::CreateAndResolve(aResult,
                                                                  __func__);
              },
              [](int32_t aError) {
                return ProcessConnectionPromise::CreateAndReject(aError,
                                                                 __func__);
              });

  return mConnectionPromise;
}

// We need to follow the launch sequence to set up everything
// but instead of forking and using command line arguments, we use a unix socket
RefPtr<ProcessConnectionPromise> PWAProcessHost::InitializeChannel() {
  ipc::AssertIOThread();

  mClientHandle.emplace<mozilla::UniqueFileHandle>(mChildConnection);

  if (!InitializeChannelWithHandle(&mClientHandle)) {
    return ProcessConnectionPromise::CreateAndReject(-1, __func__);
  }

  GetInitialChannelId().ToProvidedString(mInitialChannelIdString);
  printf("*** channel id: %s\n", mInitialChannelIdString);

  mParentPid = base::GetCurrentProcId();

  // The ID of the Taskbar Tab that the process displays, if it has one, which
  // is part of the mach service name. ChildConnected identifies the app.
  nsCString uuid;
  if (PWAConnectionUtils::ReadString(mChildConnection, uuid) == -1) {
    perror("Reading uuid");
    return ProcessConnectionPromise::CreateAndReject(-1, __func__);
  }

  uuid.Truncate(strnlen(uuid.get(), uuid.Length()));
  if (uuid.Length() > 64 ||
      !std::all_of(uuid.BeginReading(), uuid.EndReading(), [](char c) {
        return mozilla::IsAsciiAlphanumeric(c) || c == '-';
      })) {
    return ProcessConnectionPromise::CreateAndReject(-11, __func__);
  }

  std::string machServiceName(
      StringPrintf("org.mozilla.machname.%s.%d", uuid.get(),
                   base::RandInt(0, std::numeric_limits<int>::max())));
  MOZ_ASSERT(machServiceName.size() < BOOTSTRAP_MAX_NAME_LEN);

  // At this point we've gathered all the information we need to send
  // to the child process. Usually it would be put into the argv passed
  // to the child after fork, but the child is already running.

  // bootstrap the mach port we're sending to the child
  // This might need to use XPC rather than mach port
  const char* machServiceNameCStr = machServiceName.c_str();
  kern_return_t kr = bootstrap_check_in(bootstrap_port, machServiceNameCStr,
                                        getter_Transfers(mParentRecvPort));
  if (kr != KERN_SUCCESS) {
    printf("*** parent bootstrap_check_in failed: %s\n", mach_error_string(kr));
    return ProcessConnectionPromise::CreateAndReject(-2, __func__);
  }

  // Instead of forking to get the childPid, read it from the socket
  base::ProcessId childPid;

  // if (read(childConnection, &childPid, sizeof(childPid)) == -1) {
  if (PWAConnectionUtils::ReadProcessId(mChildConnection, &childPid) == -1) {
    perror("Reading child pid");
    return ProcessConnectionPromise::CreateAndReject(-3, __func__);
  }

  printf("*** Child pid: %d\n", childPid);
  mChildPid = childPid;

  // Write all the information the child needs to the socket
  // Data sent to the child
  // Process ID - ProcessId (int)
  // Service name length (+1 for nul terminator) - uint32
  // Service name - char[Service name length]
  // child id - int32_t
  // channel id length (+ 1 for nul terminator) - uint32
  // channel id - char[channel id length]
  // build id length (+1 for nul terminator) - uint32
  // build id - char[build id length]
  // number of shared memory handles - uint32
  //    for each shared memory handle:
  //        handle length - uint32
  //        handle - char[handle length]

  if (PWAConnectionUtils::WriteProcessId(mChildConnection, mParentPid) == -1) {
    perror("Sending pid");
    return ProcessConnectionPromise::CreateAndReject(-4, __func__);
  }

  if (PWAConnectionUtils::WriteCString(mChildConnection, machServiceNameCStr) ==
      -1) {
    perror("Sending service name");
    return ProcessConnectionPromise::CreateAndReject(-5, __func__);
  }

  if (PWAConnectionUtils::WriteUInt32(mChildConnection, GetChildID()) == -1) {
    perror("Sending child id");
    return ProcessConnectionPromise::CreateAndReject(-12, __func__);
  }

  if (PWAConnectionUtils::WriteCString(mChildConnection,
                                       mInitialChannelIdString) == -1) {
    perror("Sending channel Id");
    return ProcessConnectionPromise::CreateAndReject(-6, __func__);
  }

  nsCString parentBuildId(mozilla::PlatformBuildID());
  if (PWAConnectionUtils::WriteString(mChildConnection, parentBuildId) == -1) {
    perror("Sending build id");
    return ProcessConnectionPromise::CreateAndReject(-7, __func__);
  }

  uint32_t handleCount = mSharedMemoryHandles.size();
  if (PWAConnectionUtils::WriteUInt32(mChildConnection, handleCount) == -1) {
    perror("Sending handle count");
    return ProcessConnectionPromise::CreateAndReject(-8, __func__);
  }

  for (uint32_t id = 0; id < handleCount; id++) {
    nsCString handle = mSharedMemoryHandles[id];
    if (PWAConnectionUtils::WriteString(mChildConnection, handle) == -1) {
      perror("Sending handle");
      return ProcessConnectionPromise::CreateAndReject(-9, __func__);
    }
  }

  // Set up machport receiver to get the child's task_t
  return MachHandleProcessCheckIn(std::move(mParentRecvPort), mChildPid,
                                  mozilla::TimeDuration::FromSeconds(10),
                                  std::move(mSendRights),
                                  std::move(mReceiveRights))
      ->Then(
          XRE_GetAsyncIOEventTarget(), __func__,
          [this](task_t aTask) mutable {
            {
              // We didn't launch the process, so record it the way
              // GeckoChildProcessHost would have.
              mozilla::AutoWriteLock handleLock(mHandleLock);
              mChildProcessHandle = mChildPid;
              mChildTask = aTask;
            }

            if (mNodeChannel) {
              mNodeChannel->SetOtherPid(mChildPid);
              mNodeChannel->SetMachTaskPort(aTask);
            }

            MonitorAutoLock lock(mMonitor);
            // The OnChannel{Connected,Error} may have already advanced
            // the state.
            if (mProcessState < PROCESS_CREATED) {
              mProcessState = PROCESS_CREATED;
            }
            lock.Notify();

            return ProcessConnectionPromise::CreateAndResolve(true, __func__);
          },
          [](base::LaunchError aError) {
            return ProcessConnectionPromise::CreateAndReject(-10, __func__);
          });
}

RefPtr<PWAManager> sManager;

// How long Firefox waits after its last PWA goes before quitting, if the PWA
// started it. Relaunching a PWA within this time is quick.
static constexpr uint32_t kQuitWhenUnusedDelayMs = 10000;

void PWAProcessHost::OnPWADestroyed() {
  mPWAParent = nullptr;
  if (sManager) {
    sManager->PWADisconnected();
  }
}

NS_IMPL_ISUPPORTS(PWAManager, nsIObserver)

PWAManager::PWAManager() : mLastId(0) {
  StartListen();

  nsCOMPtr<nsIObserverService> observerService =
      mozilla::services::GetObserverService();
  if (!observerService) {
    return;
  }

  observerService->AddObserver(this, NS_XPCOM_SHUTDOWN_OBSERVER_ID, false);
}

PWAManager::~PWAManager() {}

NS_IMETHODIMP
PWAManager::Observe(nsISupports* aSubject, const char* aTopic,
                    const char16_t* aData) {
  if (!nsCRT::strcmp(aTopic, NS_XPCOM_SHUTDOWN_OBSERVER_ID)) {
    printf("*** XPCOM shutdown.\n");
    int socket = mListenerSocket;
    mListenerSocket = -1;
    close(socket);

    mHosts.Clear();
    sManager = nullptr;
  }

  return NS_OK;
}

void PWAManager::StartListen() {
  RefPtr<Runnable> listener =
      mozilla::NewRunnableMethod("PWAListener", this, &PWAManager::Listen);
  nsCOMPtr<nsIThread> thread;
  NS_NewNamedThread("PWAListener"_ns, getter_AddRefs(thread), listener);

  // Is this handled anywhere? Should it be?
  nsCOMPtr<nsIObserverService> os = mozilla::services::GetObserverService();
  os->AddObserver(this, "quit-application", false);
}

void PWAManager::Listen() {
  nsCOMPtr<nsIFile> socketFile;

  nsresult rv = NS_NewNativeLocalFile(PWAConnectionUtils::SocketPath(),
                                      getter_AddRefs(socketFile));
  NS_ENSURE_SUCCESS_VOID(rv);

  socketFile->Remove(true);
  nsCOMPtr<nsIFile> socketDir;
  if (NS_SUCCEEDED(socketFile->GetParent(getter_AddRefs(socketDir)))) {
    (void)socketDir->Create(nsIFile::DIRECTORY_TYPE, 0700);
  }

  printf("*** Creating socket.\n");
  mListenerSocket = socket(AF_UNIX, SOCK_STREAM, 0);
  if (mListenerSocket == -1) {
    perror("Creating socket");
    return;
  }

  struct sockaddr_un addr;
  memset(&addr, 0, sizeof(struct sockaddr_un));
  addr.sun_family = AF_UNIX;
  strncpy(addr.sun_path, socketFile->NativePath().get(),
          sizeof(addr.sun_path) - 1);

  printf("*** binding\n");
  if (::bind(mListenerSocket.load(), (const sockaddr*)&addr, sizeof(addr)) ==
      -1) {
    perror("Binding to socket");
    return;
  }

  if (::listen(mListenerSocket.load(), 5) == -1) {
    perror("Listening");
    return;
  }

  while (mListenerSocket > 0) {
    int childConnection = ::accept(mListenerSocket.load(), nullptr, nullptr);
    if (childConnection == -1) {
      perror("Accepting connection");
      continue;
    }

    NS_DispatchToMainThread(NS_NewRunnableFunction(
        "PWAManager::Accept", [self = RefPtr{this}, childConnection] {
          self->Accept(childConnection);
        }));
  }
}

void PWAManager::Accept(int aChildConnection) {
  MOZ_ASSERT(NS_IsMainThread());
  RefPtr<PWAProcessHost> host =
      MakeRefPtr<PWAProcessHost>(aChildConnection, ++mLastId);
  mHosts.AppendElement(host);
  host->SetupConnection()->Then(
      GetMainThreadSerialEventTarget(), __func__,
      [host](const ProcessConnectionPromise::ResolveOrRejectValue& aResult) {
        host->InitAfterConnect(aResult.IsResolve() && aResult.ResolveValue());
      });
}

bool PWAManager::HasConnectedPWAs() const {
  for (PWAProcessHost* host : mHosts) {
    if (host->GetPWA()) {
      return true;
    }
  }
  return false;
}

void PWAManager::PWADisconnected() {
  if (HasConnectedPWAs()) {
    return;
  }
  NS_DelayedDispatchToCurrentThread(
      NewRunnableMethod("PWAManager::QuitIfUnused", this,
                        &PWAManager::QuitIfUnused),
      kQuitWhenUnusedDelayMs);
}

void PWAManager::QuitIfUnused() {
  // Firefox becomes a regular app, with a Dock icon, when it shows one of its
  // own windows. Until then it's only running for PWAs.
  if (HasConnectedPWAs() ||
      NSApp.activationPolicy == NSApplicationActivationPolicyRegular) {
    return;
  }
  if (nsCOMPtr<nsIAppStartup> appStartup = components::AppStartup::Service()) {
    (void)appStartup->Quit(nsIAppStartup::eAttemptQuit, 0);
  }
}

RefPtr<PWAParent> PWAManager::GetPWA(uint32_t remoteId) {
  for (PWAProcessHost* host : mHosts) {
    if (host->GetRemoteId() == remoteId) {
      return host->GetPWA();
    }
  }

  return nullptr;
}

}  // namespace pwa
}  // namespace mozilla

void NS_InitPWAManager() {
  if (mozilla::pwa::sManager) {
    return;
  }

  mozilla::pwa::sManager = new mozilla::pwa::PWAManager();
}

already_AddRefed<nsIWidget> nsIWidget::CreateRemoteWidget(uint32_t aRemoteId) {
  RefPtr<mozilla::pwa::PWAParent> pwa =
      mozilla::pwa::sManager ? mozilla::pwa::sManager->GetPWA(aRemoteId)
                             : nullptr;
  if (!pwa) {
    return nullptr;
  }
  RefPtr nativeWindow = MakeRefPtr<mozilla::pwa::PWAWindowParent>(pwa);
  return mozilla::widget::CreateRemoteTopLevelWindow(nativeWindow);
}