# Kontobindung nativer Checkpoints · Untersuchung, 28. November 2026

## Befund und Abgrenzung

Die drei historischen nativen Testdateien enthalten jeweils eine verschlüsselte
32-Bit-Kontokennung. Im Offline-Versuch stimmt sie mit dem privaten ursprünglichen
Steam-Profilpfad überein. Die äußeren Header sind `DSSS / 2 / 3 / 3`.
Die Archivbytes stimmen mit dem früheren
[E3-Importbeleg](../../validation/native-checkpoint-workspace-2026-11-26.json)
überein. Diese neue Analyse ist **E2**: kein Spielstart, kein zweites Konto und
kein beobachteter nativer Ladefehler.

Eine Umsetzung der Kontokennung nur im Speicher verändert bei diesen Dateien
ausschließlich den verschlüsselten Block an Offset 24–31 und die abschließende
Murmur3-Prüfsumme. Dieselbe Kennung ergibt unveränderte Bytes. Die Rückumsetzung
von einer synthetischen anderen Kennung ergibt für alle drei Dateien exakt
das Original. Beschädigte Quellen werden vor der Umsetzung zurückgewiesen.
[Bereinigter Messbericht](../../validation/checkpoint-account-envelope-2026-11-28.json).

Die Formatgrundlage stammt aus
[AutostrongSharp, festem Commit `d9956be`](https://github.com/mi5hmash/AutostrongSharp/tree/d9956be69ba353bf28b319cfdd31437eef75c525).
Dessen `AutoStrongDataHeader.UserId` und `SetUserId` beschreiben die Kennung;
`AutoStrongFile.GetFileData` erneuert die Prüfsumme. Die Quelle ist MIT-lizenziert.
Unser Offline-Baustein, die öffentlichen Testdaten und die Herkunftsnachweise
stehen in [tools/checkpoint_account_format.py](../../tools/checkpoint_account_format.py)
und [den Testdaten](../../tests/fixtures/checkpoint_account_format/README.md).
Elf Tests vergleichen unter anderem den veröffentlichten Klartext und ein
separat mit unveränderten C#-Klassen erzeugtes Referenzergebnis. Ein eigener
Roundtrip allein gilt dabei nicht als Referenz.

Die Inkompatibilität eines fremden Kontos im laufenden RE2 ist damit **nicht
nachgewiesen**. Der Zwei-PC-Versuch muss zeigen, ob RE2 die Kennung auf diesem
Build prüft und an welchem Übergang ein unveränderter Host-Checkpoint scheitert.

## Gegenwärtiger Importvertrag

Main `382a7f9` und der Abbruch-Draft #176 verwenden dieselben Quellbytes auf
beiden Rollen. `GuestCheckpointArchive.finish()` veröffentlicht erst nach
Prüfung der drei Host-Dateihashes. `CheckpointWorkspace.prepare()` beauftragt
den nativen Import und verlangt danach erneut `target hashes == manifest.files`.
`CheckpointReadiness._verify()` erhält diesen Vergleich während der Bereitschaft.

Der native `CheckpointImport::tick()` liest die drei archivierten Dateien und
schreibt sie über den bestehenden Guard unverändert. Eine erfolgreiche
Steam-Schreibquittung ist noch keine Bestätigung, dass RE2 diese Dateien unter
einem anderen Konto deserialisiert. Erst danach erneuert
`checkpoint_catalog.lua` über `SaveService.updateSaveFileDetailTbl` den Katalog;
`SaveDataManager.getSaveFileDetail(1, 0)` muss eine nicht leere Referenz liefern.
Anschließend folgen native Ladeanforderung, Weltzeuge und gemeinsame Freigabe.

Ein nachträgliches Umschreiben der Arbeitsdateien wäre mit dem aktuellen
Vorbereitungsbeleg unvereinbar. Die Hashprüfungen dürfen dafür nicht entfallen.
Der Offline-Baustein wird von keiner Bridge, keinem Lua-Skript oder Plugin
importiert und gehört nicht zum Steam-Paket.

## Schnittstellenvorschlag an Sasha · noch nicht implementiert

Betroffen wären #157/#176 und der bereits integrierte native Import-/Katalogpfad
aus #173/#177. Die Lobbyauswahl und der gemeinsame Weltvergleich sollen weiter
den unveränderten **Host-Quelldigest** verwenden. Kontoadaption braucht daneben
einen eigenen lokalen Nachweis.

Der konkrete vorgeschlagene Aufruf ist
`CheckpointWorkspace.prepare(timeout=48, account_variant=None)` statt des
bisherigen reinen `prepare(timeout=48)`. `CampaignSetup.enable_checkpoint()`
würde den Zusatz ausschließlich nach verifizierter unveränderlicher Quelle
und mit der lokal authentifizierten Steam-Kennung erzeugen. Der optionale
Parameter ist ein Entwurf für die Abstimmung, kein existierender Aufruf.

Der zusätzliche lokale Beleg müsste mindestens folgende Bindungen enthalten:

- Host-Namespace und Quelldigest samt drei ursprünglichen Dateihashes;
- deterministische Ableitungsart und Digest der lokalen Variante;
- drei lokale Dateihashes und Bindung an das tatsächliche lokale Steam-Konto;
- dieselbe Prozess-, Schutzlauf-, Mount-, Mitgliedschafts- und Versuchskopplung
  wie die bestehende Vorbereitung.

Der native Import braucht dafür einen gesondert versionierten Variantenpfad.
Sein Zielkonto muss aus dem lokalen Steam-Kontext stammen. Er muss die Quelle
und die Ableitung prüfen und jede Änderung außerhalb des Kontoblocks und der
Prüfsumme zurückweisen. Nur die drei festen Dateien dürfen in den geschützten
Koop-Arbeitsordner gelangen. Eine Hostgeneration wird dabei nie umgeschrieben.

`CheckpointReadiness._verify()`, `read_prepared_checkpoint` und die native
Checkpoint-Zulassung müssten anschließend sowohl die unveränderte Quelle als
auch die konkrete lokale Variante nachweisen. Die Policy-Version und die
Capability-Aushandlung sind gemeinsam mit Sasha und dem anderen Agenten
festzulegen. Schema 5 darf einen solchen Beleg nicht stillschweigend als
seinen bisherigen bytegleichen Import behandeln. Bisherige Aufrufe und ihre
Schutzbedingungen bleiben bis zu dieser Entscheidung unverändert.

## Nächster Laufzeitnachweis

Die Phasenfolge aus [STABILITY_RECOVERY.md](../testing/STABILITY_RECOVERY.md)
und Sashas [Issue #180](https://github.com/Maaviis/re2-remake-coop/issues/180)
gilt weiter. Diese Untersuchung aktiviert keine neue Spieloption.

Nach passender Freigabe auf demselben geprüften ZIP zuerst den unveränderten
Host-Checkpoint auf dem echten Gastkonto importieren. Pro Rolle Importstatus,
Katalogstatus/Referenz, ersten Ladeaufruf und ersten abweichenden Übergang
sichern. Ohne diesen Lauf bleibt die native Kontoprüfung eine offene Frage.
Falls eine Kontoadaption erforderlich ist, folgt ein gesonderter Kandidat mit
unveränderter Hostquelle und nachgewiesener lokaler Ableitung. Erst der
gemeinsame Welt-Wiedereinstieg beider Konten sowie die Wiederherstellungsprüfung
erfüllen die entsprechende E4-Abnahme.
