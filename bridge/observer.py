"""Forward read-only REFramework player samples to the local prototype host."""

import argparse
import json
import math
import os
from pathlib import Path
import re
import socket
from threading import Event
import time

from protocol.v1 import MAX_SAFE_INTEGER
from sync_model import Replica, ResyncRequired, state_digest
from wire import CLIENT_REPLY_TIMEOUT, PROTOCOL_VERSIONS, RECONNECT_DELAY, join_replica, receive, send


MAX_OBSERVATION_AGE = 5


class StaleObservation(ValueError):
    """The observer file predates the current observation window."""


def valid_head_rotation(value):
    return (isinstance(value, list) and len(value) == 4
            and all(type(n) in (int, float) and -1.001 <= n <= 1.001 for n in value)
            and 0.98 <= sum(n*n for n in value) <= 1.02)


def valid_body_model(value):
    return isinstance(value, str) and re.fullmatch(r"pl[01]0[0-9]{2}", value) is not None


def valid_held_equipment(value):
    if not isinstance(value, dict) or not value or value.keys() - {"weapon", "flashlight"}:
        return False
    for slot, part in value.items():
        fields = {"joint", "p", "q", "s"}
        if slot == "flashlight":
            fields.add("lit")
        if not isinstance(part, dict) or set(part) != fields:
            return False
        joint = part["joint"]
        if not isinstance(joint, str) or not re.fullmatch(r"[A-Za-z0-9_]{1,48}", joint):
            return False
        if slot == "flashlight" and (joint != "l_weapon" or type(part["lit"]) is not bool):
            return False
        if not valid_head_rotation(part["q"]):
            return False
        for field, lower, upper in (("p", -2, 2), ("s", 0.05, 4)):
            vector = part[field]
            if not isinstance(vector, list) or len(vector) != 3 or any(
                    type(n) not in (int, float) or not lower <= n <= upper for n in vector):
                return False
    return True


def valid_motion_list(value):
    return (isinstance(value, str) and len(value) <= 240
            and re.fullmatch(r"sectionroot/animation/player/(?:pl00|pl10|common)/"
                             r"(?:[a-z0-9_]+/)*[a-z0-9_]+\.motlist", value) is not None)


def valid_motion(motion):
    required = {"bank", "id", "name", "frame", "end_frame"}
    if not isinstance(motion, dict) or set(motion) not in (
            required, required | {"bank_type"}, required | {"bank_type", "list"}):
        return False
    if "list" in motion and not valid_motion_list(motion["list"]):
        return False
    if "bank_type" in motion:
        bank_type = motion["bank_type"]
        if type(bank_type) is not int or not 0 <= bank_type <= 0xffffffff:
            return False
    if any(type(motion[key]) is not int or not 0 <= motion[key] <= MAX_SAFE_INTEGER
           for key in ("bank", "id")):
        return False
    name = motion["name"]
    if not isinstance(name, str) or not name.isprintable():
        return False
    try:
        name_bytes = name.encode("utf-8")
    except UnicodeError:
        return False
    if not 0 < len(name_bytes) <= 128:
        return False
    if any(type(motion[key]) not in (float, int) or not math.isfinite(motion[key])
           for key in ("frame", "end_frame")):
        return False
    return 0 <= motion["frame"] <= motion["end_frame"]


def valid_campaign_attempt(value):
    return isinstance(value, str) and re.fullmatch(r"[0-9a-f]{32}", value) is not None


def valid_campaign_area(value):
    return (isinstance(value, dict) and set(value) == {"scenario", "map", "area"}
            and type(value["scenario"]) is int and 0 <= value["scenario"] <= 3
            and all(type(value[key]) is int and 0 <= value[key] <= 0x7fffffff for key in ("map", "area")))


def read_sample(path, *, require_fresh=False):
    if require_fresh:
        with Path(path).open(encoding="utf-8") as stream:
            modified_at = os.fstat(stream.fileno()).st_mtime
            sample = json.load(stream)
    else:
        sample = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(sample, dict) or sample.get("schema") != 1 or sample.get("source") != "re2":
        raise ValueError("unsupported observer sample")
    if not isinstance(sample.get("run_id"), str) or not sample["run_id"]:
        raise ValueError("observer run id required")
    sequence = sample.get("sequence")
    if isinstance(sequence, bool) or not isinstance(sequence, int) or sequence < 1:
        raise ValueError("invalid observer sequence")
    if "available" in sample or "observed_at" in sample:
        available, observed_at = sample.get("available"), sample.get("observed_at")
        if (type(available) is not bool or type(observed_at) is not int
                or not 0 < observed_at <= MAX_SAFE_INTEGER):
            raise ValueError("invalid observer presence")
    if require_fresh:
        timestamp = sample.get("observed_at", modified_at)
        if not 0 <= time.time() - timestamp <= MAX_OBSERVATION_AGE:
            raise StaleObservation("observer sample is stale or dated in the future")
    if ("campaign_attempt_id" in sample and (sample.get("available") is not True
            or not valid_campaign_attempt(sample["campaign_attempt_id"]))):
        raise ValueError("invalid campaign attempt in observer sample")
    if "campaign_area" in sample and ("campaign_attempt_id" not in sample
                                      or not valid_campaign_area(sample["campaign_area"])):
        raise ValueError("invalid campaign area in observer sample")
    if "head_rotation" in sample and ("campaign_area" not in sample or not valid_head_rotation(sample["head_rotation"])):
        raise ValueError("invalid observed head rotation")
    if "body_model" in sample and ("campaign_area" not in sample or not valid_body_model(sample["body_model"])):
        raise ValueError("invalid observed body model")
    if "equipment" in sample and ("campaign_area" not in sample or not valid_held_equipment(sample["equipment"])):
        raise ValueError("invalid observed held equipment")
    if sample.get("available") is False:
        if sample.get("position") is not None or sample.get("rotation") is not None:
            raise ValueError("unavailable observer sample contains a pose")
        if sample.get("motion") is not None:
            raise ValueError("unavailable observer sample contains motion")
        return sample
    for name, size in (("position", 3), ("rotation", 4)):
        values = sample.get(name)
        if not isinstance(values, list) or len(values) != size or any(
            isinstance(value, bool) or not isinstance(value, (int, float))
            or not math.isfinite(value) for value in values
        ):
            raise ValueError(f"invalid {name}")
    if sample.get("motion") is not None and not valid_motion(sample["motion"]):
        raise ValueError("invalid motion")
    return sample


def player_proposal(player_id, sample):
    proposal = {"type": "propose", "kind": "player", "target": player_id,
                "value": {"position": sample.get("position"),
                          "rotation": sample.get("rotation"),
                          "observer_sequence": sample["sequence"],
                          "observer_run_id": sample["run_id"],
                          "tdb": sample.get("tdb")}}
    if "observed_at" in sample:
        proposal["value"]["observed_at"] = sample["observed_at"]
    if sample.get("motion") is not None:
        proposal["value"]["motion"] = sample["motion"]
    if "campaign_attempt_id" in sample:
        proposal["value"]["campaign_attempt_id"] = sample["campaign_attempt_id"]
    if "head_rotation" in sample and "campaign_area" in sample:
        proposal["value"]["head_rotation"] = sample["head_rotation"]
    if "body_model" in sample and "campaign_area" in sample:
        proposal["value"]["body_model"] = sample["body_model"]
    if "equipment" in sample and "campaign_area" in sample:
        proposal["value"]["equipment"] = sample["equipment"]
    if "campaign_area" in sample:
        proposal["value"]["campaign_area"] = sample["campaign_area"]
    return proposal


def forward_sample(port, player_id, sample, *, protocol_version=0, expected_session=None):
    """Return the matching event or a verified snapshot already containing this sample."""
    proposal = player_proposal(player_id, sample)
    sample_digest = state_digest(proposal["value"])
    with socket.create_connection(("127.0.0.1", port), timeout=CLIENT_REPLY_TIMEOUT) as connection:
        with connection.makefile("rwb") as stream:
            replica = join_replica(stream, protocol_version=protocol_version,
                                   replica=Replica(session_id=expected_session))
            if expected_session is not None:
                current = replica.state["players"].get(player_id)
                if state_digest(current) == sample_digest:
                    # The host accepted the sample before the prior connection lost its reply.
                    return replica.snapshot()
            send(stream, proposal, protocol_version=protocol_version)
            deadline = time.monotonic() + CLIENT_REPLY_TIMEOUT
            while True:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("host did not acknowledge observer sample")
                connection.settimeout(remaining)
                reply = receive(stream, protocol_version=protocol_version)
                if time.monotonic() >= deadline:
                    raise TimeoutError("host did not acknowledge observer sample")
                if reply.get("type") != "event":
                    raise ValueError(reply.get("message", "host rejected sample"))
                event = reply["data"]
                if (replica.apply(event) and event["kind"] == "player"
                        and event["target"] == player_id
                        and state_digest(event["value"]) == sample_digest):
                    return event


def run_observer(path, port, player_id, *, protocol_version=0, once=False, stop=None,
                 active_session=None, reconnect_attempts=0):
    stop = stop if stop is not None else Event()
    last_sequence = 0
    run_id = None
    retries = 0
    while not stop.is_set():
        expected_session = active_session() if active_session is not None else None
        if active_session is not None and expected_session is None:
            stop.wait(0.1)
            continue
        try:
            sample = read_sample(path, require_fresh=True)
        except (FileNotFoundError, PermissionError, json.JSONDecodeError, StaleObservation):
            if once:
                raise
            stop.wait(0.1)
            continue
        if run_id is None:
            run_id = sample["run_id"]
        elif sample["run_id"] != run_id:
            raise ValueError("observer run changed: restart this bridge with a fresh host session")
        if sample["sequence"] < last_sequence:
            raise ValueError("observer sequence reset: restart this bridge with a fresh host session")
        if sample["sequence"] > last_sequence:
            try:
                accepted = forward_sample(port, player_id, sample, protocol_version=protocol_version,
                                          expected_session=expected_session)
            except (EOFError, ConnectionError, TimeoutError, ResyncRequired):
                if retries == reconnect_attempts:
                    raise
                retries += 1
                stop.wait(RECONNECT_DELAY)
                continue
            retries = 0
            print(json.dumps({"observer_sequence": sample["sequence"],
                              "host_sequence": accepted["sequence"]}), flush=True)
            last_sequence = sample["sequence"]
        if once:
            return
        stop.wait(0.1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", type=Path, required=True,
                        help="reframework/data/re2_coop_observer.json")
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--player-id", required=True)
    parser.add_argument("--protocol-version", type=int, choices=PROTOCOL_VERSIONS, default=0,
                        help="match the loopback host's protocol version")
    parser.add_argument("--once", action="store_true")
    args = parser.parse_args()
    run_observer(args.file, args.port, args.player_id,
                 protocol_version=args.protocol_version, once=args.once)


if __name__ == "__main__":
    main()
