"""Read one local RE2 instance's diagnostic snapshots as JSON (or JSON Lines).

Renderer rotations are normalized (x, y, z, w) observations. comparison_deg is
the shortest quaternion orientation difference (q and -q are equivalent), not
a semantic gaze/pitch error. The native camera views along -Z and authored
body/head joint neutral offsets need not match it; zero is not the expected
value by definition. The 1 Hz hook samples before this avatar update applies
its target. Interpolation or a newly received snapshot can explain a difference
between the actual joint and received head. These readings help isolate a
cause; they do not prove native-motion overwrites, incorrect gaze, or an IK fix.
"""
import argparse
import json
import math
from pathlib import Path
import re
import time


def obj(value):
    return value if isinstance(value, dict) else {}


def number(value):
    return type(value) in (float, int) and -1e38 <= value <= 1e38 and math.isfinite(value)


def rotation(value):
    if (not isinstance(value, list) or len(value) != 4
            or any(not number(n) or not -1 <= n <= 1 for n in value)):
        return None
    squared = sum(n*n for n in value)
    if not .98 <= squared <= 1.02:
        return None
    length = math.sqrt(squared)
    return [n / length for n in value]


def rotation_fields(source, out, *keys):
    for key in keys:
        for suffix in ('_available', '_read_error'):
            if type(source.get(key + suffix)) is bool:
                out[key + suffix] = source[key + suffix]
        value = rotation(source.get(key))
        if value is not None:
            out[key] = value


def angular_difference(a, b):
    return round(math.degrees(2 * math.acos(min(1, abs(sum(x*y for x, y in zip(a, b)))))), 3)


def selected(source, *keys):
    return {k: source[k] for k in keys if type(source.get(k)) is bool or number(source.get(k))}


def phase(value):
    phases = {"idle", "armed", "loading", "scene_loaded", "failed", "held", "released",
              "closing_menu", "waiting", "blocked", "preparing", "reheld", "requested"}
    return value if isinstance(value, str) and value in phases else "unknown"


def lobby(data, now):
    details = obj(obj(data.get("lobby")).get("data"))
    out = selected(data, "connected", "bridge_stopped", "game_pid")
    out.update(selected(details, "revision"))
    if data.get("role") in ("H", "G"):
        out["role"] = data["role"]
    if re.fullmatch(r"[a-f0-9]{40}", str(data.get("source_commit"))):
        out["commit"] = data["source_commit"]
    return out


def campaign(data, now):
    hold = obj(data.get("load_hold"))
    return {**selected(data, "active", "protection_active", "in_title", "has_player"),
            "load_phase": phase(data.get("load_phase")), "native_hold": phase(hold.get("native_phase"))}


def pose(data, now):
    result = selected(data, "sequence", "tdb", "connected", "available")
    stamp = data.get("observed_at")
    if type(stamp) is not int or not 0 <= now - stamp <= 5:
        return {**result, "observation": "expired" if type(stamp) is int else "missing"}
    value = obj(data.get("pose")) if "connected" in data else data
    if data.get("connected") is False or data.get("available") is False or not value:
        return {**result, "observation": "unavailable"}
    position = value.get("position")
    if not isinstance(position, list) or len(position) != 3 or not all(map(number, position)):
        return {**result, "observation": "invalid"}
    return {**result, "observation": "sampled", "observed_age_s": now-stamp, "position": position,
            "motion": selected(obj(value.get("motion")), "bank", "id", "frame", "end_frame")}


NATIVE_INTEGERS = frozenset({'role', 'survivor_type', 'vital', 'pad_kind', 'active_banks', 'fsm_layer_count',
                             'fsm_tree_count', 'fsm_tree0_node_hash',
                             'registry_count', 'instance_count', 'count', 'event_id', 'index', 'target', 'bank_type',
                             'scenario', 'map', 'area'})


def native_fields(source, *keys):
    result = {}
    for key in keys:
        value = source.get(key)
        if key in NATIVE_INTEGERS:
            if type(value) is int and -(2**31) <= value <= 2**32 - 1:
                result[key] = value
        elif type(value) is bool:
            result[key] = value
        if source.get(key + '_read_error') is True:
            result[key + '_read_error'] = True
    return result


def native_condition(source):
    row = native_fields(source, 'role', 'survivor_type', 'object_present', 'current_player', 'current_npc', 'receiver_type_unverified',
                        'condition_present', 'vital', 'pad_kind', 'controller_owned', 'active_banks', 'joints_ready',
                        'fsm_owned', 'fsm_layer_count', 'fsm_layers_truncated', 'timeline_controller_owned',
                        'fsm_tree_count', 'fsm_tree0_node_hash', 'registered_actor_matches_object',
                        'registered_actor_matches_condition')
    for family in ('object', 'condition', 'controller', 'timeline_controller', 'motion', 'fsm'):
        for suffix in ('_read_error', '_owner_unverified'):
            if source.get(family + suffix) is True:
                row[family + suffix] = True
    layers = source.get('fsm_layers')
    if isinstance(layers, list):
        row['fsm_layers'] = [native_fields(layer, 'index', 'target', 'bank_type', 'bank_override', 'layer_read_error',
                                           'receiver_type_unverified')
                             for layer in layers[:8] if isinstance(layer, dict)]
    return row


def native_inventory(source):
    out = native_fields(source, 'read_error', 'registry_available', 'registry_count', 'instance_count', 'truncated',
                        'player_matches_renderer', 'camera_on_player_object', 'receiver_type_unverified',
                        'actor_slots_read_error', 'actor_slots_truncated', 'actor_type_unverified')
    for key in ('registry', 'current_player', 'entry', 'instantiated', 'npc', 'area'):
        if source.get(key + '_read_error') is True:
            out[key + '_read_error'] = True
    if isinstance(source.get('area'), dict):
        out['area'] = native_fields(source['area'], 'scenario', 'map', 'area')
    if isinstance(source.get('player'), dict):
        out['player'] = native_condition(source['player'])
    entries = source.get('instances')
    if isinstance(entries, list):
        out['instances'] = [native_condition(row) for row in entries[:64] if isinstance(row, dict)]
    slots = source.get('actor_slots')
    if isinstance(slots, list):
        out['actor_slots'] = [
            native_fields(row, 'survivor_type', 'present', 'changed', 'read_error', 'current_player', 'current_npc',
                          'timeline_controller_owned', 'timeline_controller_owner_unverified',
                          'timeline_controller_read_error', 'receiver_type_unverified')
            for row in slots[:8] if isinstance(row, dict)
        ]
    contexts = source.get('actor_contexts')
    if isinstance(contexts, dict):
        out['actor_contexts'] = {}
        for key in ('active', 'stash', 'saved'):
            sample = contexts.get(key)
            if isinstance(sample, dict):
                projected = native_fields(sample, 'count', 'complete', 'truncated', 'read_error', 'receiver_type_unverified')
                rows = sample.get('entries')
                if isinstance(rows, list):
                    projected['entries'] = [native_fields(row, 'survivor_type', 'event_mode', 'event_id', 'map')
                                            for row in rows[:8] if isinstance(row, dict)]
                out['actor_contexts'][key] = projected
    return out


def renderer(data, now):
    if data.get("status") != "sampled":
        return {"status": "scene_unavailable" if data.get("status") == "scene_unavailable" else "read_error"}
    out = {"status": "sampled", **selected(data, 'received_head_bound')}
    if isinstance(data.get('survivors'), dict):
        out['survivors'] = native_inventory(data['survivors'])
    rotation_fields(data, out, 'camera_rotation')
    for key in ('received_head_rotation_available', 'received_head_rotation_read_error'):
        if type(data.get(key)) is bool:
            out[key] = data[key]
    if data.get('received_head_bound') is True:
        rotation_fields(data, out, 'received_head_rotation')
    for key in ("player", "partner", "preview"):
        row = obj(data.get(key))
        out[key] = selected(row, "present", "read_error", "draw_self", "mesh_ready", "joints_constructed",
                            "bank", "clip", "frame")
        if re.fullmatch(r"pl[0-9]{4}", str(row.get("mesh_id"))):
            out[key]["mesh_id"] = row["mesh_id"]
        rotation_fields(row, out[key], 'root_rotation', 'head_rotation')
    comparisons = {}
    for label, a, b in (
        ('camera_to_player_root', out.get('camera_rotation'), out['player'].get('root_rotation')),
        ('camera_to_player_head', out.get('camera_rotation'), out['player'].get('head_rotation')),
        ('player_root_to_head', out['player'].get('root_rotation'), out['player'].get('head_rotation')),
        ('partner_head_to_received', out['partner'].get('head_rotation'), out.get('received_head_rotation')),
    ):
        if a is not None and b is not None:
            comparisons[label] = angular_difference(a, b)
    out['comparison_deg'] = comparisons
    return out


# All timestamps are emitted on this PC, including the receive-side partner pose lease.
SOURCES = {
    "lobby": ("lobby", "written_at", 5, lobby),
    "campaign": ("save_guard", "at", 3, campaign),
    "local_pose": ("observer", "observed_at", 5, pose),
    "partner_pose": ("guest_pose", "written_at", 5, pose),
    "renderer": ("dev_inspector", "at", 3, renderer),
}


def snapshot(directory, now):
    sources = {}
    for key, (name, clock, lease, project) in SOURCES.items():
        try:
            with (directory / f"re2_coop_{name}.json").open("rb") as stream:
                raw = stream.read(65537)
            if len(raw) > 65536:
                raise ValueError("oversized receipt")
            data = json.loads(raw)
            if not isinstance(data, dict) or type(data.get("schema")) is not int or data["schema"] != 1:
                raise ValueError("unsupported receipt")
            stamp = data.get(clock)
            if type(stamp) is not int or stamp <= 0:
                raise ValueError("missing timestamp")
            age = now - stamp
            if age < 0:
                sources[key] = {"state": "future"}
            elif age > lease:
                sources[key] = {"state": "stale", "age_s": age}
            else:
                sources[key] = {"state": "fresh", "age_s": age, **project(data, now)}
        except FileNotFoundError:
            sources[key] = {"state": "missing"}
        except OSError:
            sources[key] = {"state": "unreadable"}
        except (ValueError, RecursionError):
            sources[key] = {"state": "invalid"}
    return {"schema": 1, "sampled_at": now, "sources": sources}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, required=True, help="Local directory containing re2.exe")
    parser.add_argument("--watch", action="store_true", help="Emit a snapshot every second until Ctrl+C")
    args = parser.parse_args()
    data = args.game / "reframework/data"
    if not data.is_dir():
        parser.error("REFramework data directory missing")
    try:
        while True:
            print(json.dumps(snapshot(data, int(time.time())), allow_nan=False), flush=True)
            if not args.watch:
                break
            time.sleep(1)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
