"""Export one remote player's verified pose to a local REFramework diagnostic."""

import argparse
from contextlib import closing
import json
import math
import os
from pathlib import Path
import sys
import tempfile
import threading
import time

from observer import MAX_OBSERVATION_AGE, valid_head_rotation, valid_body_model, valid_campaign_area, valid_campaign_attempt, valid_motion
from protocol.v1 import MAX_SAFE_INTEGER
from observer import valid_held_equipment
from wire import follow_replica


HEARTBEAT_SECONDS = 1
REPLACE_ATTEMPTS = 5
REPLACE_RETRY_SECONDS = 0.02
FLOAT32_MAX = 3.4028234663852886e38
MAX_PLAYER_ID_BYTES = 128


def _vector(value, size):
    if (not isinstance(value, list) or len(value) != size
            or any(type(component) not in (float, int) or not -FLOAT32_MAX <= component <= FLOAT32_MAX
                   for component in value)):
        return None
    return value


def _pose(value):
    if not isinstance(value, dict):
        return None
    position = _vector(value.get("position"), 3)
    rotation = _vector(value.get("rotation"), 4)
    if position is None or rotation is None:
        return None
    length = math.hypot(*rotation)
    if length == 0:
        return None
    pose = {"position": position, "rotation": [component / length for component in rotation]}
    motion = value.get("motion")
    if valid_motion(motion):
        pose["motion"] = motion
    if valid_campaign_attempt(value.get("campaign_attempt_id")):
        pose["campaign_attempt_id"] = value["campaign_attempt_id"]
        run, sequence = value.get("observer_run_id"), value.get("observer_sequence")
        if (valid_campaign_area(value.get("campaign_area")) and isinstance(run, str) and 0 < len(run) <= 128
                and type(sequence) is int and 1 <= sequence <= MAX_SAFE_INTEGER):
            pose["campaign_area"] = value["campaign_area"]
            if valid_head_rotation(value.get("head_rotation")):
                pose["head_rotation"] = value["head_rotation"]
            if valid_body_model(value.get("body_model")):
                pose["body_model"] = value["body_model"]
            if valid_held_equipment(value.get("equipment")):
                pose["equipment"] = value["equipment"]
            pose["observer_run_id"] = run
            pose["observer_sequence"] = sequence
    return pose


def validate_player_id(player_id):
    if (not player_id or len(player_id.encode("utf-8")) > MAX_PLAYER_ID_BYTES
            or any(not character.isprintable() for character in player_id)):
        raise ValueError("player ID must be printable and fit in 128 UTF-8 bytes")


class PoseFile:
    """Maintain a lease on an atomic, local view of one player in the guest state."""

    def __init__(self, path, player_id, *, local_clock_lease=False):
        validate_player_id(player_id)
        self.path = Path(path)
        self.local_clock_lease = local_clock_lease
        self.lock = threading.Lock()
        self.stop = threading.Event()
        self.state = {"schema": 1, "player_id": player_id, "connected": False,
                      "session_id": None, "sequence": None, "pose": None}
        self.observed_at = None
        self.export_observed_at = None
        self.observation_key = None
        self.observation_deadline = None
        self.heartbeat = threading.Thread(target=self._heartbeat)

    def __enter__(self):
        self._write()
        self.heartbeat.start()
        return self

    def __exit__(self, exc_type, *_):
        self.stop.set()
        self.heartbeat.join()
        try:
            self.disconnect()
        except OSError as exc:
            if exc_type is None:
                raise
            print(f"Could not clear guest pose file: {exc}", file=sys.stderr)

    def update(self, replica):
        value = replica.state["players"].get(self.state["player_id"])
        pose = _pose(value)
        with self.lock:
            self.observed_at = value.get("observed_at") if pose is not None else None
            if pose is not None and "observed_at" in value and (
                    type(self.observed_at) is not int or not 0 < self.observed_at <= MAX_SAFE_INTEGER):
                pose = None
            if (self.local_clock_lease and pose is not None
                    and (self.observed_at is None
                         or type(value.get("observer_sequence")) is not int
                         or not 0 < value["observer_sequence"] <= MAX_SAFE_INTEGER
                         or not isinstance(value.get("observer_run_id"), str)
                         or not 0 < len(value["observer_run_id"]) <= 128)):
                pose = None
            if pose is not None and self.observed_at is not None:
                key = ((replica.session_id, value.get("observer_run_id"),
                        value.get("observer_sequence"), self.observed_at)
                       if self.local_clock_lease else (replica.session_id, self.observed_at))
                previous = self.observation_key
                if (not self.local_clock_lease and previous is not None
                        and previous[0] == key[0] and key[1] < previous[1]):
                    pose = None
                elif key != previous:
                    self.observation_key = key
                    if self.local_clock_lease:
                        self.export_observed_at = int(time.time())
                        self.observation_deadline = time.monotonic() + MAX_OBSERVATION_AGE
                    else:
                        age = int(time.time()) - self.observed_at
                        self.observation_deadline = time.monotonic() + (
                            MAX_OBSERVATION_AGE - age if age >= 0 else -1)
            self.state.update(connected=True, session_id=replica.session_id,
                              sequence=replica.sequence, pose=pose)
            self._write()

    def disconnect(self):
        with self.lock:
            self.state.update(connected=False, pose=None)
            self._write()

    def _heartbeat(self):
        while not self.stop.wait(HEARTBEAT_SECONDS):
            with self.lock:
                if self.state["connected"]:
                    try:
                        self._write()
                    except OSError:
                        # A failed heartbeat never extends the published lease.
                        continue

    def _write(self):
        data = {**self.state, "written_at": int(time.time())}
        if data["pose"] is not None and self.observed_at is not None:
            exported_at = self.export_observed_at if self.local_clock_lease else self.observed_at
            if (time.monotonic() <= self.observation_deadline
                    and 0 <= data["written_at"] - exported_at <= MAX_OBSERVATION_AGE):
                data["observed_at"] = exported_at
            else:
                data["pose"] = None
                self.observation_deadline = float("-inf")
        temporary = None
        try:
            with tempfile.NamedTemporaryFile("w", dir=self.path.parent, prefix=self.path.name + ".",
                                             suffix=".tmp", encoding="utf-8", delete=False) as stream:
                temporary = Path(stream.name)
                json.dump(data, stream, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
            for attempt in range(REPLACE_ATTEMPTS):
                try:
                    os.replace(temporary, self.path)
                    break
                except PermissionError:
                    # On Windows a reader may briefly hold the file without delete sharing.
                    if attempt + 1 == REPLACE_ATTEMPTS:
                        raise
                    time.sleep(REPLACE_RETRY_SECONDS)
        finally:
            if temporary is not None:
                temporary.unlink(missing_ok=True)


def run_guest(output, port, *, reconnect_attempts, host_heartbeat=False, stop=None, on_connection=None):
    try:
        with output, closing(follow_replica(port, reconnect_attempts=reconnect_attempts,
                                           host_heartbeat=host_heartbeat, stop=stop)) as updates:
            ready = False
            for replica in updates:
                if replica is None:
                    if on_connection is not None:
                        on_connection(None)
                    output.disconnect()
                    ready = False
                else:
                    output.update(replica)
                    if not ready:
                        if on_connection is not None:
                            on_connection(replica.session_id)
                        print("READY", flush=True)
                        ready = True
    finally:
        if on_connection is not None:
            on_connection(None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--output", type=Path, required=True,
                        help="path to reframework/data/re2_coop_guest_pose.json")
    parser.add_argument("--remote-player-id", required=True,
                        help="player ID published by the other instance's observer")
    parser.add_argument("--reconnect-attempts", type=int, default=3,
                        help="total reconnect attempts after the first connection (default: 3)")
    parser.add_argument("--host-heartbeat", action="store_true",
                        help="require application heartbeat replies from a compatible v1 host")
    args = parser.parse_args()
    if args.reconnect_attempts < 0:
        parser.error("--reconnect-attempts must be nonnegative")
    try:
        output = PoseFile(args.output, args.remote_player_id)
    except ValueError as exc:
        parser.error(str(exc))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    try:
        run_guest(output, args.port, reconnect_attempts=args.reconnect_attempts,
                  host_heartbeat=args.host_heartbeat)
    except KeyboardInterrupt:
        return


if __name__ == "__main__":
    main()
