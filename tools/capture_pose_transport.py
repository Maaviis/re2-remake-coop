"""Read local pose transport metrics once/second; never sends gameplay commands.

Run from the game directory, or pass --game PATH. PID comes from the fresh native
peer status. Old plugins return an explicit unsupported status; no link reset.
"""
import argparse
from datetime import datetime
import json
import math
from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "bridge"))
from steam_pose_bridge import SteamPipe


METRICS = frozenset("native_depth native_high_water native_oldest_age_ms received_messages read_messages sent_messages invalid_pose_frames rtt_ms steam_tx_packets_per_sec steam_rx_packets_per_sec delivery_success_local delivery_success_remote pending_reliable_bytes pending_unreliable_bytes unacked_reliable_bytes steam_queue_ms steam_receive_depth packet_loss_count stale_snapshot_discards snapshot_age_ms end_to_end_render_ms interpolation_ms".split())


def read_metrics(pipe):
    """Whitelist numeric telemetry only: never emit a peer ID, epoch or payload."""
    result = {key: None for key in METRICS}
    result.update(status="unsupported_or_peer_unavailable", connected=False)
    try:
        payload = pipe.request(b"T")
        value = json.loads(payload)
        if not isinstance(value, dict) or value.get("schema") != 1 or type(value.get("connected")) is not bool:
            return result
        result.update(status="measured", connected=value["connected"])
        for key in METRICS:
            number = value.get(key)
            if type(number) in (int, float) and math.isfinite(number) and number >= 0:
                result[key] = number
    except (OSError, ValueError, UnicodeError):
        pass
    return result


def discover_pid(data, *, now=None):
    value = json.loads((data / "re2_coop_native_peer.json").read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError("Current native RE2 status is required")
    pid, at = value.get("game_pid"), value.get("at")
    now = time.time() if now is None else now
    if (value.get("schema") != 1 or type(pid) is not int or pid <= 0
            or type(at) not in (int, float) or not 0 <= now - at <= 5):
        raise ValueError("Current native RE2 status is required")
    return pid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, default=Path.cwd())
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if not 1 <= args.seconds <= 3600:
        parser.error("--seconds must be between 1 and 3600")
    game = args.game.resolve()
    if not (game / "re2.exe").is_file():
        parser.error("Run in the RE2 directory or pass --game PATH")
    data = game / "reframework" / "data"
    try:
        pid = discover_pid(data)
    except (OSError, ValueError):
        parser.error("Current native RE2 status is required")
    pipe = SteamPipe(pid)
    output = args.output or data / ("re2_coop_transport_metrics_" + datetime.now().strftime("%Y%m%d_%H%M%S") + ".jsonl")
    started = time.monotonic()
    next_query = started
    with output.open("x", encoding="utf-8") as stream:
        for index in range(args.seconds):
            remaining = next_query - time.monotonic()
            if remaining > 0:
                time.sleep(remaining)
            if time.monotonic() >= started + args.seconds:
                break
            try:
                if discover_pid(data) != pid:
                    break
            except (OSError, ValueError):
                break
            result = read_metrics(pipe)
            # Never catch up missed samples by issuing back-to-back requests.
            next_query = time.monotonic() + 1
            stream.write(json.dumps({"elapsed_ms": round((time.monotonic() - started) * 1000, 3),
                                     **result}, allow_nan=False) + "\n")
            stream.flush()
            if result["status"] != "measured":
                break
    print(output)


if __name__ == "__main__":
    main()
