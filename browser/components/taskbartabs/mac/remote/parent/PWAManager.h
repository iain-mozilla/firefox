/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */
#ifndef PWAManager_h
#define PWAManager_h

#include "mozilla/ipc/GeckoChildProcessHost.h"
#include "mozilla/ipc/ProcessUtils.h"
#include "mozilla/pwa/ConnectionError.h"
#include "mozilla/pwa/PWAParent.h"
#include "base/rand_util.h"
#include "nsISupportsImpl.h"
#include "nsIObserver.h"

namespace mozilla {
namespace pwa {

// using ProcessConnectionPromise = mozilla::MozPromise<bool, int32_t, false>;
typedef mozilla::MozPromise<bool, int32_t, false> ProcessConnectionPromise;

class PWAParent;
class PWAProcessHost final : public mozilla::ipc::GeckoChildProcessHost {
 public:
  PWAProcessHost(int childConnection, uint32_t remoteId)
      : GeckoChildProcessHost(GeckoProcessType_PWA, false),
        mRemoteId(remoteId),
        mChildConnection(childConnection) {}

  RefPtr<ProcessConnectionPromise> SetupConnection();
  void InitAfterConnect(bool aSucceeded);
  void OnPWADestroyed();

  uint32_t GetRemoteId() { return mRemoteId; }
  RefPtr<PWAParent> GetPWA() { return mPWAParent; }

 private:
  ~PWAProcessHost() override = default;
  RefPtr<ProcessConnectionPromise> InitializeChannel();
  // RefPtr<ProcessConnectionPromise> SetupNewConnection(PWAProcessHost* self);
  // nsCString SerializeSharedMemoryHandle(const nsCString& name,
  // ipc::ReadOnlySharedMemoryHandle handle);

  uint32_t mRemoteId;
  nsCString mPWAId;
  RefPtr<ProcessConnectionPromise> mConnectionPromise;
  int mChildConnection;
  IPC::Channel::ChannelHandle mClientHandle;
  base::ProcessId mParentPid;

  char mInitialChannelIdString[NSID_LENGTH];
  base::ProcessId mChildPid;

  UniqueMachReceiveRight mParentRecvPort;
  UniquePtr<ipc::SharedPreferenceSerializer> mPrefSerializer;
  std::vector<mozilla::UniqueMachSendRight> mSendRights;
  std::vector<mozilla::UniqueMachReceiveRight> mReceiveRights;
  std::vector<nsCString> mSharedMemoryHandles;

  RefPtr<PWAParent> mPWAParent;
};

class PWAManager final : public nsIObserver {
 public:
  NS_DECL_THREADSAFE_ISUPPORTS
  NS_DECL_NSIOBSERVER

  PWAManager();

  RefPtr<PWAParent> GetPWA(uint32_t remoteId);
  // Quits Firefox soon after the last PWA disconnects, unless the user has
  // opened Firefox in the meantime.
  void PWADisconnected();

 private:
  ~PWAManager();

  void StartListen();
  void Listen();
  void Accept(int aChildConnection);
  bool HasConnectedPWAs() const;
  void QuitIfUnused();

  uint32_t mLastId;
  std::atomic<int> mListenerSocket;
  nsTArray<RefPtr<PWAProcessHost>> mHosts;
};

}  // namespace pwa
}  // namespace mozilla

void NS_InitPWAManager();

#endif