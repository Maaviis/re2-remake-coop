#ifdef NDEBUG
#undef NDEBUG
#endif
#include "steam_peer_probe.h"
#include <cassert>
#include <deque>
#include <algorithm>
#pragma comment(linker, "/EXPORT:SteamAPI_SteamNetworkingMessages_SteamAPI_v002")
#pragma comment(linker, "/EXPORT:SteamAPI_ISteamNetworkingMessages_SendMessageToUser")
#pragma comment(linker, "/EXPORT:SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser")
#pragma comment(linker, "/EXPORT:SteamAPI_ISteamNetworkingMessages_CloseChannelWithUser")
#pragma comment(linker, "/EXPORT:SteamAPI_ISteamNetworkingMessages_GetSessionConnectionInfo")
#pragma comment(linker, "/EXPORT:SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel")
#pragma comment(linker, "/EXPORT:SteamAPI_SteamNetworkingMessage_t_Release")


namespace {
constexpr uint64 peer = 0x0110000100000123ULL;
constexpr uint64 lobby = 0x0184000000000123ULL;
std::deque<std::string> pending;
std::string delivered;
int releases{};
int max_requested{};
int status_queries{};
bool connected = true;
struct TestMessage : SteamNetworkingMessage_t {};
TestMessage message{};
void log_message(const char*, ...) {}
void register_callback(CCallbackBase*, int) {}
}

extern "C" ISteamNetworkingMessages* SteamAPI_SteamNetworkingMessages_SteamAPI_v002() {
    return reinterpret_cast<ISteamNetworkingMessages*>(1);
}
extern "C" EResult SteamAPI_ISteamNetworkingMessages_SendMessageToUser(
    ISteamNetworkingMessages*, const SteamNetworkingIdentity&, const void*, uint32, int, int) { return k_EResultOK; }
extern "C" bool SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser(
    ISteamNetworkingMessages*, const SteamNetworkingIdentity&) { return true; }
extern "C" bool SteamAPI_ISteamNetworkingMessages_CloseChannelWithUser(
    ISteamNetworkingMessages*, const SteamNetworkingIdentity&, int) { return true; }
extern "C" ESteamNetworkingConnectionState SteamAPI_ISteamNetworkingMessages_GetSessionConnectionInfo(
    ISteamNetworkingMessages*, const SteamNetworkingIdentity&, SteamNetConnectionInfo_t*, SteamNetConnectionRealTimeStatus_t* status) {
    ++status_queries;
    if (!connected) return k_ESteamNetworkingConnectionState_None;
    if (status) {
        *status = {};
        status->m_nPing = 42;
        status->m_flOutPacketsPerSec = 20;
        status->m_flInPacketsPerSec = 19;
        status->m_flConnectionQualityLocal = .9f;
        status->m_flConnectionQualityRemote = .95f;
        status->m_cbPendingReliable = 123;
        status->m_cbSentUnackedReliable = 45;
        status->m_usecQueueTime = 1500;
    }
    return k_ESteamNetworkingConnectionState_Connected;
}
extern "C" int SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel(
    ISteamNetworkingMessages*, int channel, SteamNetworkingMessage_t** out, int limit) {
    assert(limit > 0 && limit <= 16);
    max_requested = (std::max)(max_requested, limit);
    if (channel != 883 || pending.empty()) return 0;
    delivered = coop::wrap_pose(lobby, pending.front());
    pending.pop_front();
    message.m_identityPeer.SetSteamID64(peer);
    message.m_pData = delivered.data();
    message.m_cbSize = static_cast<int>(delivered.size());
    out[0] = &message;
    return 1;
}
extern "C" void SteamAPI_SteamNetworkingMessage_t_Release(SteamNetworkingMessage_t*) { ++releases; }

int main() {
    coop::SteamPeerProbe probe;
    assert(probe.configure(GetModuleHandleW(nullptr), register_callback, log_message));
    probe.update(lobby, peer);
    // A packet arrives immediately after the slow lobby refresh. The next
    // transport tick must receive it without another membership update/sleep.
    pending.emplace_back("fresh pose");
    probe.poll(lobby);
    auto reply = probe.pose_request("R", 'G');
    assert(reply.size() == 9 + std::string_view("fresh pose").size());
    assert(reply.substr(9) == "fresh pose");
    assert(releases == 1 && max_requested == 16);
    // Keep the reader slow: the mailbox is bounded and reliable events stay
    // ordered in Steam rather than resetting the peer or dropping an event.
    for (int i = 0; i < 40; ++i) pending.emplace_back(std::to_string(i));
    for (int i = 0; i < 40; ++i) probe.poll(lobby);
    assert(pending.size() == 8);
    for (int i = 0; i < 40; ++i) {
        auto row = probe.pose_request("R", 'G');
        assert(row.substr(9) == std::to_string(i));
        probe.poll(lobby);
    }
    assert(pending.empty() && releases == 41);
    const std::string telemetry{probe.pose_request("T", 'G')};
    assert(telemetry.find("\"rtt_ms\":42") != std::string::npos);
    assert(telemetry.find("\"native_depth\":0") != std::string::npos);
    assert(telemetry.find("\"native_high_water\":32") != std::string::npos);
    assert(telemetry.find("\"received_messages\":41") != std::string::npos);
    assert(telemetry.find("\"read_messages\":41") != std::string::npos);
    assert(telemetry.find("\"pending_reliable_bytes\":123") != std::string::npos);
    assert(telemetry.find("\"steam_queue_ms\":1.5") != std::string::npos);
    assert(telemetry.find("\"stale_snapshot_discards\":null") != std::string::npos);
    assert(telemetry.find(std::to_string(peer)) == std::string::npos);
    assert(status_queries == 1);
    assert(probe.pose_request("T", 'G') == telemetry && status_queries == 1);
    // A previously eligible peer is never polled after suspension.
    probe.suspend();
    pending.emplace_back("retired");
    probe.poll(lobby);
    assert(pending.size() == 1);
    assert(probe.pose_request("R", 'G') == "N");
    const std::string unavailable{probe.pose_request("T", 'G')};
    assert(unavailable.find("\"rtt_ms\":null") != std::string::npos);
    assert(status_queries == 1);
    assert(probe.configure(GetModuleHandleW(nullptr), register_callback, log_message));
    probe.update(lobby, peer);
    probe.poll(0);  // Membership left independently of the slow peer tick.
    assert(pending.size() == 1 && probe.pose_request("R", 'G') == "N");
    probe.update(lobby, peer);
    probe.poll(lobby + 1); // A replacement lobby cannot consume the old peer.
    assert(pending.size() == 1 && probe.pose_request("R", 'G') == "N");
    probe.update(lobby, 0);
    probe.poll(lobby);
    assert(pending.size() == 1 && probe.pose_request("R", 'G') == "N");
}
