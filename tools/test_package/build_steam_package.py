"""Build the drag-and-drop Steam lobby package from the verified CI package."""

import argparse
from contextlib import ExitStack
from hashlib import sha256
import json
from pathlib import Path, PurePosixPath
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

if __package__:
    from .archive_package import _file
else:
    from archive_package import _file


LOBBY_FILES = (
    'reframework/plugins/re2_coop_steam_lobby_probe.dll',
    'reframework/plugins/re2_coop_steam_save_guard.dll',
    'reframework/autorun/re2_coop_lobby.lua',
    'reframework/autorun/re2_coop_save_catalog.lua',
    'reframework/autorun/re2_coop_observer.lua',
    'reframework/autorun/re2_coop_guest_pose.lua',
    'reframework/autorun/re2_coop_guest_preview.lua',
    'reframework/autorun/re2_coop_guest_equipment.lua',
    'reframework/autorun/re2_coop/guest_equipment.lua',
    'reframework/autorun/re2_coop_cutscenes.lua',
    'reframework/autorun/re2_coop/host_skip.lua',
    'reframework/autorun/re2_coop/cutscenes.lua',
    'reframework/autorun/re2_coop/cutscene_test_peer.lua',
    'reframework/autorun/re2_coop/scene_replay.lua',
    'reframework/autorun/re2_coop/campaign_avatar.lua',
    'reframework/autorun/re2_coop/motion_identity.lua',
    'reframework/autorun/re2_coop/owned_character_controller.lua',
    'reframework/autorun/re2_coop/held_equipment.lua',
    'reframework/autorun/re2_coop/campaign_pose_scope.lua',
    'reframework/autorun/re2_coop/sample_clock.lua',
    'reframework/autorun/re2_coop_campaign_enemies.lua',
    'reframework/autorun/re2_coop/door_state.lua',
    'reframework/autorun/re2_coop/world_item_state.lua',
    'reframework/autorun/re2_coop/interrupted_state.lua',
    'reframework/autorun/re2_coop/death_observer.lua',
    'reframework/autorun/re2_coop/enemy_state.lua',
    'reframework/autorun/re2_coop/damage_observer.lua',
    'reframework/autorun/re2_coop/campaign_hits.lua',
    'reframework/autorun/re2_coop/guest_enemy_readback.lua',
    'reframework/autorun/re2_coop/guest_enemy_hp.lua',
    'reframework/autorun/re2_coop/lobby_input.lua',
    'reframework/autorun/re2_coop/main_menu.lua',
    'reframework/autorun/re2_coop_readonly_save_probe.lua',
    'reframework/autorun/re2_coop_load_state_observer.lua',
    'reframework/autorun/re2_coop/save_guard.lua',
    'reframework/autorun/re2_coop/host_checkpoint.lua',
    'reframework/autorun/re2_coop/checkpoint_catalog.lua',
    'reframework/autorun/re2_coop/checkpoint_admission.lua',
    'reframework/autorun/re2_coop/save_protection.lua',
    'reframework/autorun/re2_coop/readonly_loader.lua',
    'reframework/autorun/re2_coop/new_game.lua',
    'reframework/autorun/re2_coop/prepared_load_pause.lua',
    'reframework/autorun/re2_coop/gameplay_pause.lua',
    'reframework/autorun/re2_coop/load_state.lua',
)
BRIDGE_FILES = (
    'campaign_hits.py', 'campaign_save_copy.py', 'campaign_setup.py', 'campaign_start.py', 'coop_checkpoint.py', 'checkpoint_workspace.py',
    'guest_checkpoint_archive.py',
    'checkpoint_transfer.py', 'checkpoint_transfer_binding.py', 'checkpoint_archive_link.py', 'checkpoint_start.py',
    'door_witness.py', 'enemy_live.py', 'enemy_witness.py', 'guest_enemy_file.py', 'interrupted_checkpoint.py',
    'local_enemy_observation.py',
    'coop_diagnostics.py', 'guest_equipment_format.py', 'guest_equipment_link.py', 'guest_equipment_store.py', 'host_skip_link.py',
    'guest_pose.py', 'load_preflight.py', 'load_witness.py', 'lobby_control.py', 'lobby_sync.py', 'observer.py',
    'pose_bridge.py', 'prepared_checkpoint.py', 'prepared_load_pause.py', 'readonly_save_control.py',
    'save_catalog.py', 'steam_pose_bridge.py', 'steam_snapshot_transfer.py',
    'save_protection.py', 'session.py', 'session_replay.py', 'sync_model.py', 'wire.py', 'world_item_witness.py',
    'protocol/__init__.py', 'protocol/snapshot_transfer.py', 'protocol/v1.py',
)


def create_steam_archive(package, output):
    package = Path(package).resolve(strict=True)
    output = Path(output).resolve()
    checksum = output.with_suffix('.zip.sha256')
    if output.is_relative_to(package) or output.exists() or checksum.exists():
        raise ValueError('Use a new archive path outside the input package')
    source = json.loads(_file(package, 'bundle-manifest.json').read_bytes())
    hashes = source['files']
    files = {name: name for name in (*LOBBY_FILES, 'LICENSE')}
    files.update({f're2-coop/{name}': name for name in BRIDGE_FILES})
    guard = 'scripts/protect_re2_test_saves.ps1'
    files[f're2-coop/{guard}'] = guard
    files.update({f're2-coop/{name}': name for name in hashes
                  if name.startswith(('runtime/', 'third-party/'))
                  and PurePosixPath(name).suffix.lower() != '.md'})
    payload = {}
    for target, name in files.items():
        content = _file(package, name).read_bytes()
        if hashes.get(name) != sha256(content).hexdigest():
            raise ValueError('Package checksum mismatch: ' + name)
        payload[target] = content
    for name in ('python.exe', 'python313.dll', 'python313.zip', 'python313._pth'):
        if f're2-coop/runtime/{name}' not in payload:
            raise ValueError('Missing portable Python file: ' + name)
    payload['re2-coop/build-info.json'] = json.dumps({'source_commit': source['source_commit']}).encode('ascii')
    payload['ZUERST_LESEN.txt'] = (
        'RE2 Koop – Steam-Entwicklungsbuild für Windows x64\n\n'
        '1. RE2 schließen. REFramework muss installiert sein (dinput8.dll neben re2.exe).\n'
        '2. Die beiden Ordner reframework und re2-coop aus dem ZIP neben re2.exe\n'
        '   kopieren. Gleichnamige alte Koop-Dateien vorher sichern.\n'
        '3. RE2 auf beiden PCs ganz normal über Steam starten und Multiplayer öffnen.\n'
        '   Beide Spieler verwenden dasselbe Mod-Paket.\n'
        '   Der Host erstellt die Lobby. Der Gast öffnet die Einladung in Steam\n'
        '   und bestätigt sie im Multiplayer-Menü.\n'
        '   Der Host sieht „Spiel starten“ dauerhaft. Beide Spieler müssen\n'
        '   bereit sein; danach startet der Host dort die Kampagne.\n\n'
        'MVC-Test mit zwei PCs und getrennten Steam-Konten\n'
        'Vor dem Test bestehende Spielstände bei geschlossenem RE2 sichern und die Sicherung prüfen.\n'
        'Auf beiden PCs isolierte Testprofile verwenden. Ein neues Spiel kann den lokalen\n'
        'Host-Autosave ersetzen. Zum Wiederherstellen RE2 und Steam schließen.\n\n'
        '1. Neues Spiel in der verbundenen Host-Lobby wählen, Geschichte und Schwierigkeit festlegen.\n'
        '   Der Gast bleibt im Titelmenü. Beide drücken Bereit, der Host drückt Spiel starten.\n'
        '2. Synchronisierter Skip ist ausgeschaltet. Beide lassen das Trucker-Intro und Leons\n'
        '   Autofahrt vollständig laufen. Beide lassen Überspringen unberührt und prüfen Bild und Ton.\n'
        '3. An der Tankstelle getrennt gehen und drehen. Beide müssen den Partner gehen sehen.\n'
        '   Gemeinsam zur Ladentür, Eingangsszene vollständig ansehen, danach erneut gehen und drehen.\n'
        '4. Bei Stillstand Uhrzeit und letzte Spielaktion beider Rollen notieren. Vor dem\n'
        '   Neustart die gemeinsame Zeitleiste sichern. Drei erfolgreiche Läufe mit demselben\n'
        '   ZIP dokumentieren. Host-Autosave in RE2 laden und den erwarteten Fortschritt prüfen.\n'
        '   Private Gastspielstände per SHA-256 mit der Sicherung vor dem Lauf vergleichen.\n'
        'Zusatztest in einem eigenen Durchlauf: Nur der Gast bestätigt in Truck und Auto\n'
        '   Überspringen. Beide prüfen fortgesetztes Bild und Ton, Menü und Steuerung.\n'
        '   An der Tankstelle Rollen tauschen beim Beobachten: fünf Sekunden stehen, gehen,\n'
        '   laufen, anhalten und zielen. Outfit, Kopf, VP70 und Taschenlampe vergleichen.\n'
        '   Nach Phase C für den separaten Host-Skip-Test bei geschlossenem RE2 auf beiden PCs in\n'
        '   reframework/data/re2_coop_host_skip_config.json {"schema":1,"enabled":true} speichern.\n'
        '   Neu starten. Nur der Host wählt in Trucker-Intro und Autofahrt nativ Überspringen.\n'
        '   Auf beiden PCs Bild, Ton und Steuerung prüfen. Zum Rückwechsel Testdatei entfernen.\n'
        '   Räumlicher Spielerton ist weiterhin offen.\n'
        'Native-Integrationsstand dieses Kandidaten:\n'
        'Native Motion-Bank-Varianten werden erhalten und Clips vor dem Wechsel geprüft.\n'
        'Lichtaktivierung ist korrigiert; der tatsächliche Partnerlichtkegel braucht eine Spielprüfung.\n'
        'Der neue Gegnerkanal überträgt nur Beobachtungen. Er wendet keine KI, Position,\n'
        'Animation oder HP an. Gemeinsame Gegner, Storyfreigaben vor dem Auslöser,\n'
        'native Waffenaktionen und räumliches Audio sind noch nicht vollständig integriert.\n'
        'Ein unabhängiger vollständiger nativer Partnercontroller ist noch nicht nachgewiesen.\n'
        'Dieser Build erprobt den gemeinsamen Neustart. Das gemeinsame Fortsetzen eines\n'
        'vorhandenen lokalen Host-Spielstands ist noch offen.\n'
        'Gemeinsames Protokoll beim Host: reframework/data/re2_coop_logs/<Sitzungs-ID>/timeline.jsonl.\n'
        'Bei einer Abweichung Szene, Uhrzeit, Rolle sowie Bild und Ton auf beiden PCs festhalten.\n'
        'Die Zwei-PC-Abnahme dieses Builds steht aus.\n\n'
        f'Quellcommit: {source["source_commit"]}\n'
    ).encode('utf-8-sig')
    output.parent.mkdir(parents=True, exist_ok=True)
    with ExitStack() as rollback:
        with output.open('xb') as stream:
            rollback.callback(output.unlink, missing_ok=True)
            with ZipFile(stream, 'w', compression=ZIP_DEFLATED, compresslevel=9) as archive:
                for name, content in sorted(payload.items()):
                    entry = ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 2))
                    entry.create_system = 3
                    entry.external_attr = 0o100644 << 16
                    entry.compress_type = ZIP_DEFLATED
                    archive.writestr(entry, content)
        digest = sha256(output.read_bytes()).hexdigest()
        with checksum.open('x', encoding='ascii', newline='\n') as stream:
            rollback.callback(checksum.unlink, missing_ok=True)
            stream.write(f'{digest}  {output.name}\n')
        rollback.pop_all()
    return {'source_commit': source['source_commit'], 'files': len(payload), 'sha256': digest}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--package', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    print(json.dumps(create_steam_archive(args.package, args.output), indent=2))
