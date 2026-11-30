"""Session-scoped troubleshooting records on the authenticated lobby connection."""
from collections import deque
from datetime import datetime, timezone
from itertools import islice
import json
import re
import time
import unicodedata
from pathlib import Path

from protocol import v1
from load_witness import MAX_AGE, _unique_object
from observer import valid_campaign_area
from enemy_live import validate_live_view


ENGINE_LINE = re.compile(
    rb"^\[([\d-]+ [\d:.]+)\] \[REFramework\] \[(info|warning|error|critical)\] "
    rb"(?:\[Plugin\] )?RE2_COOP_([A-Z_]{1,32}) (.*)$")
CUTSCENE_INTRO_OCCURRENCE = r"(?:20011|10001)/[1-9][0-9]{0,15}"
# Only project-owned diagnostic formats may carry native text across the link.
ENGINE_DETAIL = {
    "CUTSCENE": (
        r"(?:(?:peer |menu )?evt_\d{1,8}/\d{1,8}/(?:waiting/|playing/|ended/)?\d{1,8}/"
        r"(?:none|request|accept|decline|host_skipped)|native skip requested: (?:skipEventPauseUI|skip|requestSkip)|"
        rf"(?:host native end|guest native request) {CUTSCENE_INTRO_OCCURRENCE}|"
        rf"guest cleanup {CUTSCENE_INTRO_OCCURRENCE} native_skipped=(?:true|false))"
    ),
    "CAMPAIGN_POSE": r"[a-z_]{1,64}",
    "CAMPAIGN_AVATAR": r"[a-z_]{1,64}",
    "GUEST_EQUIPMENT": r"[a-z_]{1,64}",
    "HELD_LIGHT": (
        r"(?:source (?:active|switch_off|not_held|lamp_unavailable|controller_unavailable|survivor_unavailable|"
        r"native_read_failed|shell_(?:resources_mismatch|hidden|attachment_mismatch|pose_invalid)|"
        r"ies_(?:unavailable|binding_mismatch|hidden|disabled|no_lumen|read_failed))"
        r"|receiver (?:active|ies_(?:hidden|disabled|no_lumen)|readback_failed|"
        r"template_(?:lamp_unavailable|shell_resources_mismatch|controller_unavailable|attachment_mismatch|"
        r"profile_unavailable|read_failed|ies_(?:unavailable|binding_mismatch))|"
        r"emitter_(?:create|attach|draw)_failed|component_create_failed|switch_(?:on|off)_failed|"
        r"configure_(?:IES|Color|Intensity|Radius|Direction|UseResourceCone|Cone|Spread|UseFalloff|Falloff)_failed|"
        r"remote_(?:sample_unavailable|attachment_unavailable|switch_off)|shell_(?:pending|update_failed)|avatar_hidden))"
    ),
    "NATIVE_SAVE_GUARD": r"(?:(?:campaign_lost|active=[01] reason)=[a-z_]{1,64}|status export failed)",
    "STEAM_LOBBY": (r"(?:revoke_campaign=[a-z_]{1,64}|requested invite dialog|guest membership ended|"
                    r"Steam user is offline|Steam lobby request failed|Steam join failed response=\d{1,4}|"
                    r"create failed result=\d{1,4}|rejecting incompatible lobby or member list|"
                    r"rejecting unexpected lobby or owner|RE2 Steam context unavailable|"
                    r"joined as guest; verified owner and two members|LeaveLobby called for the probe lobby|"
                    r"created app=883710 local_owner=[01] members=\d limit=2)"),
    "STEAM_PEER": r"(?:ping timed out|round trip verified for current lobby member|reply failed result=\d{1,4})",
    "LOBBY_INPUT": r"(?:true|false):[a-z_]{1,48}",
}


def symbol(value):
    return value if isinstance(value, str) and re.fullmatch(r"[a-zA-Z_]{1,64}", value) else "unknown"


def iso(stamp):
    return datetime.fromtimestamp(stamp / 1000, timezone.utc).isoformat(timespec="milliseconds")


def _diagnostic_file(path, limit):
    # Optional telemetry must never retry/sleep on the gameplay bridge thread.
    with path.open('rb') as stream:
        payload = stream.read(limit + 1)
    if len(payload) > limit:
        raise ValueError('diagnostic exceeds byte limit')
    return json.loads(payload, object_pairs_hook=_unique_object)


class SessionDiagnostics:
    def __init__(self, data, pid, role, build):
        self.data, self.pid, self.role = data, pid, role
        self.build = build if isinstance(build, str) and re.fullmatch(r"[0-9a-f]{40}", build) else "unknown"
        self.engine = data.parent.parent / "re2_framework_log.txt"
        self.scope = None
        self.pending = deque(maxlen=256)
        self.flight = None

    def bind(self, scope):
        if not all(isinstance(s, str) and v1.REQUEST_ID.fullmatch(s) for s in scope):
            scope = None
        if self.scope == scope:
            return
        self.close("handshake_changed")
        if not scope:
            return
        self.scope = scope
        self.batch = self.received = self.lost = 0
        self.poll_at = self.send_at = self.receive_at = 0
        self.last_status = self.last_selection = self.last_loss = self.last_release = None
        self.last_enemy = None
        self.enemy_cursor = None
        self.receipt_stamps = {}
        self.opened = time.time()
        self.offset = self.file_id = None
        self.fragment = b""
        self.path = self.data / "re2_coop_logs" / scope[0] / "timeline.jsonl"
        self.note("BRIDGE", f"connected pid={self.pid} build={self.build}")
        for name in ("campaign_binding_loss", "campaign_release_status"):
            path = self.data / f"re2_coop_{name}.json"
            try:
                self.receipt_stamps[name] = path.stat().st_mtime_ns
            except OSError:
                pass
        try:
            stat = self.engine.stat()
            self.offset, self.file_id = stat.st_size, stat.st_ino
        except OSError:
            self.offset = 0

    def note(self, component, detail, stamp=None):
        if self.scope:
            if len(self.pending) == self.pending.maxlen:
                self.lost += 1
            if stamp is None or not 0 <= stamp <= 4102444800000:
                stamp = int(time.time() * 1000)
            self.pending.append([stamp, component, re.sub(r"[^ -~]", " ", detail[:220])])

    def error(self, exc):
        # Dynamic exception text can include an entire local path. A literal error
        # authored at the raise site is safe; otherwise report type, code and site.
        trace = exc.__traceback__
        detail = symbol(type(exc).__name__)
        code = getattr(exc, "winerror", None) or getattr(exc, "errno", None)
        if type(code) is int:
            detail += f" system_code={code}"
        if trace:
            while trace.tb_next:
                trace = trace.tb_next
            site = trace.tb_frame.f_code
            detail += f" {symbol(Path(site.co_filename).stem)}.{symbol(site.co_name)}:{trace.tb_lineno}"
            if (Path(site.co_filename).parent == Path(__file__).parent and str(exc) in site.co_consts
                    and not any(c in str(exc) for c in "\\/\r\n")):
                detail += " " + unicodedata.normalize("NFKD", str(exc)).encode("ascii", "ignore").decode()
        self.note("ERROR", detail[:220])

    def _write(self, role, records):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        if self.path.exists() and self.path.stat().st_size >= 2 * 1024 * 1024:
            self.path.replace(self.path.with_suffix(".previous.jsonl"))
        received = iso(int(time.time() * 1000))
        with self.path.open("a", encoding="utf-8") as output:
            for stamp, component, detail in records:
                print(json.dumps(dict(at=iso(stamp), host_received=received, role=role, join=self.scope[1],
                                      component=component, detail=detail)), file=output)

    def close(self, reason="bridge_stopped"):
        if self.scope and self.role == "H":
            try:
                self._engine_changes()
                self.note("BRIDGE", f"{symbol(reason)} guest_batches_received={self.received}")
                self._write("Host", self.pending)
            except OSError:
                pass
        self.scope = self.flight = None
        self.pending.clear()

    def _engine_changes(self):
        try:
            stat = self.engine.stat()
            if stat.st_ino != self.file_id or stat.st_size < self.offset:
                self.file_id, self.offset, self.fragment = stat.st_ino, 0, b""
            if stat.st_size == self.offset:
                return
            with self.engine.open("rb") as stream:
                stream.seek(self.offset)
                raw = stream.read(65536)
                self.offset += len(raw)
        except OSError:
            return
        lines = (self.fragment + raw).split(b"\n")
        self.fragment = lines.pop()[:2048]
        for line in lines:
            match = ENGINE_LINE.fullmatch(line.rstrip(b"\r"))
            if not match:
                continue
            when, level, component, detail = (v.decode("ascii", "replace") for v in match.groups())
            if component == "GUEST_EQUIPMENT" and "missing_method:app.ropeway." in detail:
                detail = "missing_native_method"
            if not re.fullmatch(ENGINE_DETAIL.get(component, r"(?!)"), detail):
                if level == "info":
                    continue
                # Keep the project source location, never the user's full path or
                # arbitrary exception payload (third-party mods share this file).
                site = re.search(r"(?:[/\\])([a-z_]{1,55}\.lua):(\d{1,6}):", detail)
                category = next((name for name in ("native skip", "camera skip", "unavailable", "cleanup failed")
                                 if detail.startswith(name + ":")), "engine error")
                detail = category + (f" at {site[1]}:{site[2]}" if site else " (details local)")
            try:
                stamp = int(datetime.fromisoformat(when).timestamp() * 1000)
            except (ValueError, OSError, OverflowError):
                continue
            if self.opened - 1 <= stamp / 1000 <= time.time() + 1:
                self.note(component, level + " " + detail, stamp)

    def _receipt(self, name):
        path = self.data / f"re2_coop_{name}.json"
        try:
            stamp = path.stat().st_mtime_ns
            if self.receipt_stamps.get(name) == stamp:
                return {}
            with path.open("rb") as stream:
                payload = stream.read(65537)
            if len(payload) > 65536:
                return {}
            value = json.loads(payload)
            self.receipt_stamps[name] = stamp
        except (OSError, ValueError, RecursionError):
            return {}
        return value if isinstance(value, dict) and value.get("game_pid") == self.pid and value.get("role") == self.role else {}

    def _changes(self, status):
        self._engine_changes()
        self._enemy_changes(status)
        if isinstance(status, dict):
            state = (symbol(status.get("steam_lobby")), symbol(status.get("guest_preparation")),
                     status.get("direct_campaign_prepared") is True, status.get("new_game_supported") is True,
                     (status.get("steam_membership") or {}).get("revision"))
            if state != self.last_status:
                self.last_status = state
                self.note("LOBBY", "steam=%s guest_preparation=%s prepared=%s new_game=%s revision=%s" % state)
            lobby = (status.get("lobby") or {}).get("data") or {}
            ready = lobby.get("ready") or {}
            check = lobby.get("load_check") or {}
            selection = (lobby.get("revision"), ready.get(lobby.get("host_id")) is True,
                         ready.get(lobby.get("guest_id")) is True, symbol(check.get("phase")), symbol(check.get("reason")))
            if lobby and selection != self.last_selection:
                self.last_selection = selection
                self.note("LOBBY", "revision=%s host_ready=%s guest_ready=%s load=%s reason=%s" % selection)
        loss = self._receipt("campaign_binding_loss")
        at = loss.get("at")
        if type(at) is int and self.opened <= at + 1 and loss != self.last_loss:
            self.last_loss = loss
            self.note("GUARD", "binding_loss=" + symbol(loss.get("cause")) + " check=" + symbol(loss.get("check")), at * 1000)
        release = self._receipt("campaign_release_status")
        attempt = release.get("attempt_id")
        attempt = attempt if isinstance(attempt, str) and v1.REQUEST_ID.fullmatch(attempt) else "unknown"
        transitions = release.get("transitions")
        if isinstance(transitions, list):
            # The release writer retains a bounded transition history, including short-lived phases.
            recent = []
            for row in transitions:
                if not isinstance(row, dict) or type(row.get("at")) is not int or row["at"] + 1 < self.opened:
                    continue
                reason = row.get("detail")
                if isinstance(reason, str) and "(binding changed: campaign_namespace)" in reason:
                    reason = "campaign_namespace_changed"
                detail = "attempt=" + attempt + " phase=" + symbol(row.get("phase")) + " reason=" + symbol(reason)
                for key in ("heartbeat_sent", "heartbeat_received", "last_peer_ms_ago", "local_pipe_delays"):
                    if type(row.get(key)) is int:
                        detail += f" {key}={row[key]}"
                recent.append((row["at"], detail[:220]))
            marker = (release.get("attempt_id"), recent)
            if marker != self.last_release:
                previous = self.last_release[1] if self.last_release and self.last_release[0] == marker[0] else []
                for stamp, detail in recent:
                    if (stamp, detail) not in previous:
                        self.note("RELEASE", detail, stamp * 1000)
                self.last_release = marker

    def _enemy_changes(self, status):
        """Project bounded observation facts, never native identities or free text."""
        if not isinstance(status, dict):
            return
        lobby = status.get('lobby')
        if not isinstance(lobby, dict) or lobby.get('session_id') != self.scope[0]:
            return
        data = lobby.get('data')
        check = data.get('load_check') if isinstance(data, dict) else None
        attempt = check.get('attempt_id') if isinstance(check, dict) else None
        if not isinstance(attempt, str) or not v1.REQUEST_ID.fullmatch(attempt):
            return
        try:
            release = _diagnostic_file(self.data / 're2_coop_campaign_release_status.json', 65536)
            value = _diagnostic_file(self.data / 're2_coop_local_enemy_observation.json', 262144)
        except (OSError, ValueError, RecursionError):
            return
        if not isinstance(release, dict) or not isinstance(value, dict):
            return
        now = time.time()
        fresh = lambda stamp: type(stamp) is int and 0 <= now - stamp <= MAX_AGE
        request = release.get('load_request_id')
        receipt = value.get('release')
        origin = 'local_host' if self.role == 'H' else 'received_host'
        if (type(value.get('schema')) is not int or value['schema'] != 1
                or value.get('source') != 'steam_enemy_observation'
                or value.get('profile') != 'native_local_enemy_observation_v1'
                or value.get('game_pid') != self.pid or value.get('role') != self.role
                or value.get('origin') != origin or value.get('session_id') != self.scope[0]
                or value.get('attempt_id') != attempt or release.get('attempt_id') != attempt
                or type(release.get('schema')) is not int or release['schema'] != 1
                or release.get('game_pid') != self.pid or release.get('role') != self.role
                or not isinstance(request, str) or not v1.REQUEST_ID.fullmatch(request)
                or not isinstance(receipt, dict) or receipt.get('load_request_id') != request
                or receipt.get('game_pid') != self.pid
                or type(value.get('sequence')) is not int or value['sequence'] < 1
                or not fresh(value.get('received_at')) or value['received_at'] + 1 < self.opened
                or value.get('native_authority') is not False or value.get('applied') is not False):
            return
        transitions = release.get('transitions')
        # The real producer records paired before starting the observation worker;
        # peer_release_received may follow. Healthy periodic paired calls preserve
        # that anchor in the bounded history without requiring a terminal phase.
        if (not isinstance(transitions, list) or not 1 <= len(transitions) <= 16
                or not any(isinstance(row, dict) and row.get('phase') == 'paired'
                           and type(row.get('at')) is int and 0 < row['at'] <= value['received_at']
                           for row in transitions)):
            return
        view = value.get('view')
        if (not isinstance(view, dict) or type(view.get('schema')) is not int or view['schema'] != 1
                or view.get('scope') != 'active_enemy_controller_observations'
                or type(view.get('available')) is not bool or type(view.get('continuous')) is not bool):
            return
        available, reason = view['available'], view.get('reason')
        enemies, deaths = view.get('enemies'), view.get('death_observations', {})
        if (not isinstance(enemies, dict) or len(enemies) > 512
                or not isinstance(deaths, dict) or len(deaths) > 512):
            return
        area = view.get('campaign_area')
        if available:
            try:
                validate_live_view({key: view[key] for key in (
                    'schema', 'scope', 'available', 'reason', 'continuous', 'observer_sequence',
                    'observed_at', 'enemies', 'campaign_area', 'death_observations') if key in view})
            except (ValueError, KeyError, TypeError):
                return
            # Guest source stamps belong to the host's unsynchronized wall clock.
            # Its local receipt is published only after the guarded reader check.
            if (reason != 'ok' or (self.role == 'H' and not fresh(view.get('observed_at')))
                    or not valid_campaign_area(area)
                    or type(view.get('observer_sequence')) is not int or view['observer_sequence'] < 1):
                return
            area = '%s/%s/%s' % (area['scenario'], area['map'], area['area'])
        else:
            if (reason not in ('starting', 'source_unavailable', 'local_source_unavailable',
                    'campaign_area_mismatch', 'checkpoint_changed', 'stopped', 'stream_interrupted')
                    or view['continuous'] or enemies or deaths or area is not None or view.get('observed_at') is not None
                    or view.get('observer_sequence') is not None):
                return
            area = 'unknown'
        cursor = (attempt, request, value['sequence'], value['received_at'])
        if (self.enemy_cursor and self.enemy_cursor[:2] == cursor[:2]
                and (cursor[2] <= self.enemy_cursor[2] or cursor[3] < self.enemy_cursor[3])):
            return
        self.enemy_cursor = cursor
        source_age = 'fresh' if available and self.role == 'H' else 'unknown'
        detail = (f'observation_only origin={origin} available={str(available).lower()} reason={reason} '
                  f'source_age={source_age} '
                  f'enemies={len(enemies)} deaths={len(deaths)} area={area} native_authority=false applied=false')
        marker = (attempt, request, detail)
        if marker != self.last_enemy:
            self.last_enemy = marker
            self.note('ENEMY_OBSERVATION', detail, value['received_at'] * 1000)

    def tick(self, transport, scope, status, message, now):
        self.bind(scope)
        if not self.scope:
            return
        session, join = self.scope
        packet = dict(version=1, session_id=session, request_id=join)
        try:
            if message and (message["session_id"], message["request_id"]) == self.scope:
                n = message["batch"]
                if self.role == "H" and message["type"] == "coop_log" and now >= self.receive_at:
                    self.receive_at = now + .25
                    if n == self.received + 1:
                        self._write("Gast", message["records"])
                        self.received = n
                    if n == self.received:
                        transport.send(dict(packet, type="coop_log_ack", batch=n))
                elif self.role == "G" and message["type"] == "coop_log_ack" and self.flight and n == self.batch:
                    self.flight = None
                    self.send_at = 0
            if now < self.poll_at:
                return
            self.poll_at = now + .5
            self._changes(status)
            if self.lost:
                self.note("BRIDGE", f"diagnostic queue overflow: {self.lost + int(len(self.pending) == self.pending.maxlen)} omitted")
                self.lost = 0
            if self.role == "H" and self.pending:
                self._write("Host", self.pending)
                self.pending.clear()
            elif self.role == "G" and now >= self.send_at and (self.flight or self.pending):
                if not self.flight:
                    self.batch += 1
                    self.flight = list(islice(self.pending, 8))
                    for _ in self.flight:
                        self.pending.popleft()
                self.send_at = now + 2
                transport.send(dict(packet, type="coop_log", batch=self.batch, records=self.flight))
        except (OSError, ValueError, OverflowError):
            # A diagnostic failure never withdraws the protected campaign.
            return
