#include "steam_peer_probe.h"

#include <bcrypt.h>
#include <algorithm>
#include <cmath>
#include <locale>
#include <sstream>

namespace coop {
namespace {

constexpr int probe_channel = 882;
constexpr int pose_channel = 883;
constexpr int snapshot_channel = 884;
constexpr int combat_channel = 885;
constexpr int scene_channel = 886;
constexpr int per_update = 16;
using Clock = std::chrono::steady_clock;

template <typename Function>
Function resolve(HMODULE module, const char* name) {
#pragma warning(suppress : 4191)
    return reinterpret_cast<Function>(GetProcAddress(module, name));
}

SteamNetworkingIdentity identity(std::uint64_t steam_id) {
    SteamNetworkingIdentity result{};
    result.SetSteamID64(steam_id);
    return result;
}

} // namespace

bool SteamPeerProbe::configure(HMODULE module, decltype(&SteamAPI_RegisterCallback) register_callback,
                               void (*log)(const char*, ...)) {
    if (module != module_) {
        suspend();
        module_ = module;
        messages_ = nullptr;
        registered_ = false;
        lobby_ = 0;
        peer_ = 0;
    }
    if (messages_) {
        available_ = true;
        return true;
    }
    const auto accessor = resolve<decltype(&SteamAPI_SteamNetworkingMessages_SteamAPI_v002)>(
        module, "SteamAPI_SteamNetworkingMessages_SteamAPI_v002");
#define STEAM(name) resolve<decltype(&name)>(module, #name)
    send_ = STEAM(SteamAPI_ISteamNetworkingMessages_SendMessageToUser);
    receive_ = STEAM(SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel);
    accept_ = STEAM(SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser);
    connection_ = STEAM(SteamAPI_ISteamNetworkingMessages_GetSessionConnectionInfo);
    close_channel_ = STEAM(SteamAPI_ISteamNetworkingMessages_CloseChannelWithUser);
    release_ = STEAM(SteamAPI_SteamNetworkingMessage_t_Release);
#undef STEAM
    if (!accessor || !send_ || !receive_ || !accept_ || !close_channel_ || !release_) {
        return false;
    }
    messages_ = accessor();
    if (!messages_) {
        return false;
    }
    log_ = log;
    if (!registered_) {
        register_callback(this, SteamNetworkingMessagesSessionRequest_t::k_iCallback);
        registered_ = true;
    }
    available_ = true;
    log_("RE2_COOP_STEAM_PEER Steam Networking Messages ready");
    return true;
}

void SteamPeerProbe::Run(void* payload) {
    if (payload) {
        const auto* request = static_cast<SteamNetworkingMessagesSessionRequest_t*>(payload);
        const auto id = request->m_identityRemote.GetSteamID64();
        const std::lock_guard<std::mutex> lock{request_mutex_};
        if (id && id == eligible_peer_) {
            requested_peer_ = id;
        }
    }
}

void SteamPeerProbe::Run(void* payload, bool failed, SteamAPICall_t) {
    if (!failed) {
        Run(payload);
    }
}

int SteamPeerProbe::GetCallbackSizeBytes() {
    return sizeof(SteamNetworkingMessagesSessionRequest_t);
}

void SteamPeerProbe::suspend() {
    telemetry_reply_.clear();
    available_ = false;
    const std::lock_guard<std::mutex> lock{request_mutex_};
    eligible_peer_ = 0;
    requested_peer_ = 0;
    exchange_.reset();
    poses_.reset();
    snapshots_.reset();
    combat_.reset();
}

void SteamPeerProbe::release_peer() {
    telemetry_reply_.clear();
    {
        const std::lock_guard<std::mutex> lock{request_mutex_};
        eligible_peer_ = 0;
        requested_peer_ = 0;
    }
    if (peer_) {
        close_channel_(messages_, identity(peer_), probe_channel);
        close_channel_(messages_, identity(peer_), pose_channel);
        close_channel_(messages_, identity(peer_), snapshot_channel);
        close_channel_(messages_, identity(peer_), combat_channel);
        close_channel_(messages_, identity(peer_), scene_channel);
    }
    exchange_.reset();
    poses_.reset();
    snapshots_.reset();
    combat_.reset();
}

EResult SteamPeerProbe::send(ProbeKind kind, std::uint64_t nonce) const {
    const auto data = encode_probe({kind, lobby_, nonce});
    return send_(messages_, identity(peer_), data.data(), static_cast<uint32>(data.size()),
                 k_nSteamNetworkingSend_ReliableNoNagle | k_nSteamNetworkingSend_AutoRestartBrokenSession,
                 probe_channel);
}

void SteamPeerProbe::update(std::uint64_t lobby, std::uint64_t peer) {
    if (!available_) {
        return;
    }
    bool eligibility_changed;
    {
        const std::lock_guard<std::mutex> lock{request_mutex_};
        eligibility_changed = eligible_peer_ != peer;
    }
    if (lobby != lobby_ || peer != peer_ || eligibility_changed) {
        release_peer();
        lobby_ = lobby;
        peer_ = peer;
        const std::lock_guard<std::mutex> lock{request_mutex_};
        eligible_peer_ = peer;
    }
}

void SteamPeerProbe::poll(std::uint64_t current_lobby) {
    if (!available_) return;
    // A membership check may leave the lobby between slow peer refreshes.
    // Revoke the old mailbox before any pipe can expose that peer again.
    if (!current_lobby || current_lobby != lobby_ || !peer_) {
        update(0, 0);
        return;
    }
    std::uint64_t requested;
    {
        const std::lock_guard<std::mutex> lock{request_mutex_};
        requested = requested_peer_;
        requested_peer_ = 0;
    }
    if (requested && requested == peer_) {
        accept_(messages_, identity(peer_));
    }

    if (exchange_.pending() && Clock::now() >= deadline_) {
        exchange_.reset();
        log_("RE2_COOP_STEAM_PEER ping timed out");
    }

    SteamNetworkingMessage_t* received[per_update]{};
    const int count = receive_(messages_, probe_channel, received, per_update);
    for (int i = 0; i < count; ++i) {
        const auto* message = received[i];
        if (!message) {
            continue;
        }
        const auto frame = peer_ && message->m_identityPeer.GetSteamID64() == peer_
            ? decode_probe(message->m_pData, static_cast<std::size_t>(message->m_cbSize), lobby_)
            : std::nullopt;
        if (frame && frame->kind == ProbeKind::ping) {
            const auto result = send(ProbeKind::pong, frame->nonce);
            if (result != k_EResultOK) {
                log_("RE2_COOP_STEAM_PEER reply failed result=%d", static_cast<int>(result));
            }
        } else if (frame && exchange_.complete(frame->nonce)) {
            log_("RE2_COOP_STEAM_PEER round trip verified for current lobby member");
        }
        release_(received[i]);
    }
    drain_mailbox(pose_channel, poses_);
    drain_mailbox(scene_channel, poses_);
    drain_mailbox(snapshot_channel, snapshots_);
    drain_mailbox(combat_channel, combat_);
}

void SteamPeerProbe::drain_mailbox(int channel, PeerMailbox& mailbox) {
    if (peer_ && !mailbox.active()) {
        char epoch[peer_epoch_size]{};
        if (BCryptGenRandom(nullptr, reinterpret_cast<PUCHAR>(epoch), sizeof(epoch),
                            BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0) {
            mailbox.start({epoch, sizeof(epoch)});
        }
    }

    SteamNetworkingMessage_t* received[per_update]{};
    // A slow pose reader during a movie transition is still the same peer.
    // Leave excess reliable frames in Steam until the bridge has room for them.
    const int limit = channel == pose_channel && mailbox.active()
        ? (std::min)(per_update, static_cast<int>(mailbox.free_slots())) : per_update;
    if (limit == 0) return;
    const int count = receive_(messages_, channel, received, limit);
    for (int i = 0; i < count; ++i) {
        const auto* message = received[i];
        if (!message) {
            continue;
        }
        const auto payload = peer_ && message->m_identityPeer.GetSteamID64() == peer_ &&
            message->m_pData && message->m_cbSize > 0
            ? unwrap_pose(lobby_, {static_cast<const char*>(message->m_pData),
                                   static_cast<std::size_t>(message->m_cbSize)})
            : std::string_view{};
        if (channel == scene_channel) {
            mailbox.receive_scene(payload);
        } else if (!payload.empty()) {
            mailbox.receive(payload);
        } else if (channel == pose_channel) {
            ++invalid_pose_frames_;
        }
        release_(received[i]);
    }
}

std::string_view SteamPeerProbe::pose_request(std::string_view data, char role) {
    return mailbox_request(data, role, pose_channel, poses_);
}

std::string_view SteamPeerProbe::snapshot_request(std::string_view data, char role) {
    return mailbox_request(data, role, snapshot_channel, snapshots_);
}

std::string_view SteamPeerProbe::combat_request(std::string_view data, char role) {
    return mailbox_request(data, role, combat_channel, combat_);
}

SnapshotPeer SteamPeerProbe::snapshot_peer(char role, std::uint64_t lobby) const {
    if (!available_ || !lobby || lobby != lobby_ || !peer_ || !snapshots_.active() || !connection_) {
        return {};
    }
    SteamNetConnectionInfo_t info{};
    const auto state = connection_(messages_, identity(peer_), &info, nullptr);
    return connected_snapshot_peer(role, snapshots_.epoch(), poses_.epoch(), peer_, state, info);
}

std::string_view SteamPeerProbe::mailbox_request(std::string_view data, char role, int channel,
                                                PeerMailbox& mailbox) {
    if (channel == pose_channel && data == "T") return telemetry();
    if (!available_ || !peer_ || !mailbox.active() || (role != 'H' && role != 'G')) {
        return "N";
    }
    if (channel == pose_channel && (data == "R" || data == "B")) {
        return mailbox.read_pose(role, data == "B");
    }
    if (data == "R") {
        return mailbox.read(role);
    }
    const bool scene = channel == pose_channel && !data.empty() && data.front() == 'C';
    const auto payload = mailbox.send_payload(data, scene ? 'C' : 'S');
    if (payload.empty() || (scene && payload.size() > scene_payload_limit)) {
        return "E";
    }
    const auto packet = wrap_pose(lobby_, payload);
    const auto result = send_(messages_, identity(peer_), packet.data(), static_cast<uint32>(packet.size()),
        (scene ? k_nSteamNetworkingSend_UnreliableNoNagle : k_nSteamNetworkingSend_ReliableNoNagle)
            | k_nSteamNetworkingSend_AutoRestartBrokenSession,
        scene ? scene_channel : channel);
    if (scene && (result == k_EResultLimitExceeded || result == k_EResultIgnored)) return "D";
    if (!scene && channel == pose_channel && result == k_EResultOK) ++sent_pose_messages_;
    return result == k_EResultOK ? "S" : "E";
}

std::string_view SteamPeerProbe::telemetry() {
    const auto now = Clock::now();
    if (!telemetry_reply_.empty() && now < next_telemetry_) return telemetry_reply_;
    next_telemetry_ = now + std::chrono::seconds(1);
    SteamNetConnectionInfo_t info{};
    SteamNetConnectionRealTimeStatus_t quick{};
    const bool connected = available_ && peer_ && connection_ &&
        connection_(messages_, identity(peer_), &info, &quick) == k_ESteamNetworkingConnectionState_Connected;
    std::ostringstream out;
    out.imbue(std::locale::classic());
    out << "{\"schema\":1,\"counters_scope\":\"plugin_process\",\"connected\":" << (connected ? "true" : "false")
        << ",\"native_depth\":" << peer_mailbox_limit - poses_.free_slots()
        << ",\"native_high_water\":" << poses_.high_water()
        << ",\"native_oldest_age_ms\":" << poses_.oldest_age_ms()
        << ",\"received_messages\":" << poses_.received_count()
        << ",\"read_messages\":" << poses_.read_count()
        << ",\"sent_messages\":" << sent_pose_messages_
        << ",\"invalid_pose_frames\":" << invalid_pose_frames_;
    const auto metric = [&](const char* name, double value) {
        out << ",\"" << name << "\":";
        if (connected && std::isfinite(value) && value >= 0) out << value;
        else out << "null";
    };
    metric("rtt_ms", quick.m_nPing);
    metric("steam_tx_packets_per_sec", quick.m_flOutPacketsPerSec);
    metric("steam_rx_packets_per_sec", quick.m_flInPacketsPerSec);
    metric("delivery_success_local", quick.m_flConnectionQualityLocal <= 1 ? quick.m_flConnectionQualityLocal : -1);
    metric("delivery_success_remote", quick.m_flConnectionQualityRemote <= 1 ? quick.m_flConnectionQualityRemote : -1);
    metric("pending_reliable_bytes", quick.m_cbPendingReliable);
    metric("pending_unreliable_bytes", quick.m_cbPendingUnreliable);
    metric("unacked_reliable_bytes", quick.m_cbSentUnackedReliable);
    metric("steam_queue_ms", static_cast<double>(quick.m_usecQueueTime) / 1000);
    out << ",\"steam_receive_depth\":null,\"packet_loss_count\":null,\"stale_snapshot_discards\":null,"
        "\"snapshot_age_ms\":null,\"end_to_end_render_ms\":null,\"interpolation_ms\":null}";
    telemetry_reply_ = out.str();
    return telemetry_reply_;
}

void SteamPeerProbe::ping() {
    if (!available_ || !peer_ || exchange_.pending()) {
        return;
    }
    std::uint64_t nonce{};
    if (BCryptGenRandom(nullptr, reinterpret_cast<PUCHAR>(&nonce), sizeof(nonce),
                        BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0 || !exchange_.begin(nonce)) {
        log_("RE2_COOP_STEAM_PEER could not generate probe nonce");
        return;
    }
    const auto result = send(ProbeKind::ping, nonce);
    if (result != k_EResultOK) {
        exchange_.reset();
        log_("RE2_COOP_STEAM_PEER send failed result=%d", static_cast<int>(result));
        return;
    }
    deadline_ = Clock::now() + std::chrono::seconds(15);
    log_("RE2_COOP_STEAM_PEER ping sent to current lobby member");
}

std::string_view SteamPeerProbe::status() const {
    if (!available_) {
        return "peer-api-unavailable";
    }
    if (!peer_) {
        return "peer-waiting-for-member";
    }
    if (exchange_.pending()) {
        return "peer-ping-pending";
    }
    return exchange_.verified() ? "peer-round-trip-verified" : "peer-ready";
}

} // namespace coop
