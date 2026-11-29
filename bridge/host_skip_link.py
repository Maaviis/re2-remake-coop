"""Relay confirmed native camera ends in a local-save campaign, independently of playback."""
from contextlib import suppress

from load_witness import _read_json
from lobby_sync import remove_status_file, write_json
from protocol import v1


MAX_ENDS = 128


def enabled(data):
    try:
        cfg = _read_json(data / "re2_coop_host_skip_config.json", max_bytes=256)
        return (isinstance(cfg, dict) and type(cfg.get("schema")) is int and cfg["schema"] == 1
                and cfg.get("enabled") is True)
    except (OSError, ValueError, RecursionError):
        return False


class HostSkipLink:
    def __init__(self, data, pid, role):
        self.data, self.pid, self.role = data, pid, role.decode()
        self.peer_file = data / "re2_coop_host_skip_peer.json"
        self.local_file = data / "re2_coop_host_skip_local.json"
        self.scope = self.history = self.stage = None
        self.live = False
        self.note = None
        self.ends = []
        self.acked = 0
        self.next_send = self.next_read = self.next_publish = 0
        self.published = None

    def clear(self):
        # Keep in-memory receipts across a transient guard gap in the same attempt.
        self.scope, self.live, self.published = None, False, None
        with suppress(OSError):
            remove_status_file(self.peer_file)

    def bind(self, scope, live, stage=None):
        if not scope or not live:
            if self.live or self.scope != scope:
                self.clear()
            self.scope = scope
            return
        if (scope, stage) != self.history:
            self.clear()
            self.ends = []
            self.acked = 0
            self.history = (scope, stage)
            self.next_send = self.next_read = self.next_publish = 0
            self.published = None
        self.scope, self.stage, self.live = scope, stage, True

    def _binding(self):
        return dict(schema=1, session_id=self.scope["session_id"], attempt_id=self.scope["attempt_id"],
                    game_pid=self.pid, stage=self.stage)

    def _read_ends(self):
        try:
            sample = _read_json(self.local_file, max_bytes=16384)
        except (OSError, ValueError, RecursionError):
            return
        if not isinstance(sample, dict) or any(sample.get(k) != v for k, v in self._binding().items()):
            return
        events = sample.get("events")
        if (isinstance(events, list) and len(self.ends) < len(events) <= MAX_ENDS
                and events[:len(self.ends)] == self.ends
                and all(isinstance(e, dict) and e.keys() == {"event", "occurrence"}
                        and v1.valid_host_skip(e["event"], e["occurrence"]) for e in events)
                and len({(e["event"], e["occurrence"]) for e in events}) == len(events)):
            self.ends = events

    def _send(self, transport, kind, end):
        try:
            transport.send({"type": kind, "version": v1.VERSION, **self.scope, "role": self.role, **end})
            return True
        except OSError:
            # The ordinary bridge owns heartbeat and epoch invalidation.
            return False

    def tick(self, transport, message, now, wall):
        if not self.live:
            return
        end = None
        if (message and message["type"] == ("host_skip_end" if self.role == "G" else "host_skip_ack")
                and message["role"] != self.role and all(message[k] == v for k, v in self.scope.items())):
            end = {"event": message["event"], "occurrence": message["occurrence"]}
        if self.role == "H":
            if now >= self.next_read:
                self.next_read = now + .1
                self._read_ends()
            if self.acked < len(self.ends) and self.ends[self.acked] == end:
                self.acked += 1
                self.next_send = 0
                if self.note:
                    self.note("CUTSCENE", f"guest_received {end['event']}/{end['occurrence']}")
            if self.acked < len(self.ends) and now >= self.next_send:
                self._send(transport, "host_skip_end", self.ends[self.acked])
                self.next_send = now + .25
            return
        delivery = self.ends
        if end is not None and end not in self.ends:
            if len(self.ends) >= MAX_ENDS:
                return
            delivery = [*self.ends, end]
        if delivery and self.published != (wall, len(delivery)):
            if now < self.next_publish:
                return
            self.next_publish = now + .25
            # The optional datagram verifies the local native epoch even when
            # the peer drops it. Its receipt never advances the host's queue.
            if not self._send(transport, "host_skip_probe", delivery[-1]):
                return
            try:
                write_json(self.peer_file, {**self._binding(), "events": delivery, "at": wall})
            except OSError:
                return  # The host will retry. A failed local delivery cannot be acknowledged.
            if delivery is not self.ends and self.note:
                self.note("CUTSCENE", f"host_end_received {end['event']}/{end['occurrence']}")
            self.ends = delivery
            self.published = (wall, len(self.ends))
            self.next_publish = 0
        if end is not None:
            self._send(transport, "host_skip_ack", end)
