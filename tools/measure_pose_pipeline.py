"""Reproducible E2 pose scheduling model; never connects to Steam or the game.

Uses real PoseHost/PoseGuest and v1 serialization. Engine frame delivery,
file polling, Steam transit/loss/retransmission and interpolation are modeled.
CPU codec timings are measured locally; modeled RTT is NOT a network reading.
Run: python tools/measure_pose_pipeline.py
"""
from collections import deque
import heapq
import json
import math
from pathlib import Path
import statistics
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bridge"))
from protocol import v1
from steam_pose_bridge import PoseHost, PoseGuest, _encode


def distribution(values):
    ordered = sorted(values)
    if not ordered:
        return {"mean": None, "p95": None, "max": None}
    return {"mean": round(statistics.mean(ordered), 3),
            "p95": round(ordered[math.ceil(len(ordered) * .95) - 1], 3),
            "max": round(ordered[-1], 3)}


def simulate(*, fps=60, transport_ms=100, sample_frames=6, marker_frames=6,
             blend_floor_ms=65, duration_ms=10000, one_way_ms=20,
             retransmit_every=0, stall_start_ms=3000, stall_ms=0,
             sample_period_ms=None, marker_period_ms=None):
    """One host-to-guest stream, clocks shared ONLY inside this E2 model.

    The idle Python reader sleeps 50ms; a pipe request is serviced on the next
    frame. It drains max 4 messages per request, with no sleep between buffered
    frames. Native mailbox max 32; reliable upstream remains FIFO. A lost first
    transmission incurs a modeled 120ms reliable retransmit/HOL delay.
    """
    host, guest = PoseHost("host", "guest"), PoseGuest("host", "guest")
    assert guest.receive(v1.decode(_encode(host.receive(guest.hello(), now=100)), steam_pose=True))
    frame_ms = 1000 / fps
    sample_ms = sample_period_ms or sample_frames * frame_ms
    marker_ms = marker_period_ms or marker_frames * frame_ms
    pending, steam, mailbox = [], deque(), deque()
    order = 0

    def schedule(at, kind, payload=None):
        nonlocal order
        order += 1
        heapq.heappush(pending, (round(at, 7), order, kind, payload))

    def pipe_at(at):
        return (math.floor((at + 1e-7) / frame_ms) + 1) * frame_ms

    def callback_at(at):
        return math.ceil((at - 1e-7) / frame_ms) * frame_ms

    for i in range(int(duration_ms / sample_ms)):
        schedule(callback_at(i * sample_ms) + 3, "sample", i + 1)
    for i in range(int((duration_ms + 3000) / transport_ms) + 1):
        schedule(i * transport_ms, "drain")
    for i in range(int((duration_ms + 3000) / marker_ms) + 1):
        schedule(callback_at(i * marker_ms) + 7, "render")
    schedule(0, "send_poll")
    schedule(0, "read_request")
    source, sent, latest, last_render = None, None, None, None
    source_at, wire_at = {}, {}
    codec_us, wire_bytes, age, renderer_delivery, planned_completion, interpolation = [], [], [], [], [], []
    source_wait, tx_wait, steam_wait, queue_wait, marker_wait = [], [], [], [], []
    send_count = rx_count = loss_count = stale_count = 0
    max_steam = max_native = max_batch = 0
    reliable_arrival = 0
    last_render_at = None

    while pending:
        now, _, kind, payload = heapq.heappop(pending)
        if now > duration_ms + 2500:
            break
        if kind == "sample":
            source = payload
            source_at[source] = now
        elif kind == "send_poll":
            if source is not None and source != sent:
                sent = source
                source_wait.append(now - source_at[source])
                sample = {"sequence": source, "run_id": "e2-model", "tdb": 70,
                          "observed_at": 100, "position": [source * .1, 0, 0],
                          "rotation": [0, 0, 0, 1]}
                start = time.perf_counter_ns()
                data = _encode(host.local(sample, now=100))
                codec_us.append((time.perf_counter_ns() - start) / 1000)
                wire_bytes.append(len(data))
                schedule(pipe_at(now), "send", (source, data, now))
            if now < duration_ms:
                schedule(now + 50, "send_poll")
        elif kind == "send":
            seq, data, polled_at = payload
            send_count += 1
            tx_wait.append(now - polled_at)
            delay = one_way_ms
            if retransmit_every and send_count % retransmit_every == 0:
                delay += 120
                loss_count += 1
            reliable_arrival = max(now + delay, reliable_arrival)
            wire_at[seq] = now
            schedule(reliable_arrival, "arrive", (seq, data))
        elif kind == "arrive":
            steam.append((*payload, now))
            max_steam = max(max_steam, len(steam))
        elif kind == "drain":
            for _ in range(min(16, 32 - len(mailbox), len(steam))):
                seq, data, arrived = steam.popleft()
                steam_wait.append(now - arrived)
                mailbox.append((seq, data, now))
            max_native = max(max_native, len(mailbox))
        elif kind == "read_request":
            if stall_start_ms <= now < stall_start_ms + stall_ms:
                schedule(stall_start_ms + stall_ms, "read_request")
            else:
                schedule(pipe_at(now), "read_reply")
        elif kind == "read_reply":
            batch = [mailbox.popleft() for _ in range(min(4, len(mailbox)))]
            max_batch = max(max_batch, len(batch))
            for seq, data, drained in batch:
                start = time.perf_counter_ns()
                accepted = guest.receive(v1.decode(data, steam_pose=True))
                codec_us.append((time.perf_counter_ns() - start) / 1000)
                assert accepted, "model must retain every authoritative event"
                rx_count += 1
                queue_wait.append(now - drained)
                age.append(now - source_at[seq])
                latest = (seq, now)
                # Replaying the exact verified event must not move the replica.
                stale_count += not guest.receive(v1.decode(data, steam_pose=True))
            schedule(now if batch else now + 50, "read_request")
        elif kind == "render" and latest and latest[0] != last_render:
            seq, received = latest
            interval = now - last_render_at if last_render_at is not None else 0
            blend = max(blend_floor_ms, min(interval, 150)) if 0 < interval <= 350 else 0
            interpolation.append(blend)
            marker_wait.append(now - received)
            renderer_delivery.append(now - source_at[seq])
            # An uninterrupted blend budget, NOT actual pixel latency: another
            # target may retarget the blend before this hypothetical endpoint.
            planned_completion.append(now + blend - source_at[seq])
            last_render, last_render_at = seq, now

    # Ping/Pong uses the same modeled transit, two receive gates and pipe
    # requests. Enumerate all 1ms phases; no actual Steam RTT can be inferred.
    rtt = []
    for phase in range(1000):
        sent_at = pipe_at(phase)
        host_gate = math.ceil((sent_at + one_way_ms) / transport_ms) * transport_ms
        replied = pipe_at(host_gate)
        guest_gate = math.ceil((replied + one_way_ms) / transport_ms) * transport_ms
        rtt.append(pipe_at(guest_gate) - sent_at)
    seconds = duration_ms / 1000
    return {"evidence": "E2 optimistic scheduling lower bound; shared send/read pipe occupancy and bidirectional/control contention excluded; not engine/Steam measurements",
            "parameters": {"fps": fps, "sample_frames": sample_frames,
                           "marker_frames": marker_frames, "transport_ms": transport_ms,
                           "one_way_ms": one_way_ms, "stall_ms": stall_ms,
                           "retransmit_every": retransmit_every,
                           "sample_period_ms": sample_ms, "marker_period_ms": marker_ms,
                           "blend_floor_ms": blend_floor_ms},
            "pose_sample_to_renderer_delivery_ms": distribution(renderer_delivery),
            "planned_uninterrupted_blend_completion_ms": distribution(planned_completion),
            "snapshot_age_at_bridge_ms": distribution(age),
            "modeled_rtt_ms": distribution(rtt),
            "sampling_period_ms": round(sample_ms, 3),
            "rendered_targets": len(renderer_delivery),
            "superseded_before_marker_poll": rx_count - len(renderer_delivery),
            "source_to_bridge_poll_ms": distribution(source_wait),
            "tx_pipe_wait_ms": distribution(tx_wait),
            "steam_receive_gate_ms": distribution(steam_wait),
            "native_to_bridge_ms": distribution(queue_wait),
            "marker_poll_wait_ms": distribution(marker_wait),
            "interpolation_ms": distribution(interpolation),
            "tx_hz": round(send_count / seconds, 3), "rx_hz": round(rx_count / seconds, 3),
            "queue_max": {"steam": max_steam, "native": max_native, "python_batch": max_batch},
            "modeled_lost_first_transmissions": loss_count, "unrecovered_loss": send_count - rx_count,
            "injected_duplicate_stale_discards": stale_count,
            "emit_validate_codec_cpu_us_measured": distribution(codec_us),
            "serialized_bytes": distribution(wire_bytes)}


if __name__ == "__main__":
    cases = {}
    for fps in (30, 60):
        for transit in (20, 40):
            for label, interval in (("baseline", 100), ("native_poll_fix", 1000 / fps)):
                cases[f"{fps}fps_{transit}ms_transit_{label}"] = simulate(
                    fps=fps, transport_ms=interval, one_way_ms=transit)
            cases[f"{fps}fps_{transit}ms_transit_50ms_sampling"] = simulate(
                fps=fps, transport_ms=1000 / fps, one_way_ms=transit,
                sample_period_ms=50, marker_period_ms=50)
    cases["60fps_poll_fix_500ms_reader_stall_reliable_loss"] = simulate(
        transport_ms=1000 / 60, stall_ms=500, retransmit_every=10)
    print(json.dumps(cases, indent=2))
