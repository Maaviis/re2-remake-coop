# Kontobindung nativer Checkpoints · Untersuchung, 28. November 2026

**Aktualisierung für MVC:** Main `09b98b3` und der Verbraucherentwurf #183
verwenden die nativen lokalen Host-Spielstände. Ein separater Koop-Ordner darf
beim Verbraucherstart auf keinem PC vorausgesetzt werden. Der bisherige
Vorschlag über `CheckpointWorkspace.prepare(..., account_variant=...)` ist
deshalb zurückgestellt. Die folgenden E3-Befunde bleiben historische
Komponentennachweise für `873368c`. Der aktuelle Abstimmungs- und Diagnoseauftrag
steht in [MVC_CONTINUE_CONTRACT.md](MVC_CONTINUE_CONTRACT.md).

## Befund und Abgrenzung

Der native Einzelinstanzvergleich ist jetzt ausgeführt (**E3**):

| Eingabe | Nativer Import | Katalog und Load |
| --- | --- | --- |
| A · ursprüngliche Kontokennung | Drei Dateien bestätigt, Ergebnis 1 | Slot 0, ein erlaubter Load, Welt mit gehaltener Pause |
| B · synthetische andere Kennung in allen drei Hüllen | Drei Dateien bestätigt, Ergebnis 1 | Keine Slot-0-Referenz; `checkpoint_catalog_timeout`, null Loads |
| A′ · dieselbe synthetische Quelle lokal auf die aktuelle Kennung zurückgesetzt | Drei Dateien bestätigt, Ergebnis 1 | Slot 0, ein erlaubter Load, Welt mit gehaltener Pause |

Der erste fehlende Übergang in B ist **abgeschlossener Import → verwendbarer
nativer Katalogbeleg**. Der beobachtete Aufruf
`SaveDataManager.getSaveFileDetail(1, 0)` liefert keine Detailinstanz. Der Katalog
meldet `checkpoint_catalog_timeout`; der Loader wurde nicht aufgerufen. Die
native Schreibsperre bleibt aktiv, ohne verweigerte Schreibaufrufe. A und A′
erreichen Leon A/Standard/Karte 174/Gebiet 0; drei getrennte Zeitproben zeigen
eingefrorene Spieluhren und unveränderten Ort. Alle Läufe enden mit restauriertem
Profil, identitätsgleichem ursprünglichem Testordner, unverändertem Originalarchiv
und stabil geprüftem lokalem Steam-Cache. Jeweils zwölf Audiositzungen sind auf
1 % zurückgelesen. [E3-Messbericht mit Belegauszug](../../validation/native-checkpoint-account-ab-2026-11-28.json).

Geprüft wurde das unveränderte Produktpaket **`873368c`**, RE2 11636119/TDB 70,
REFramework `d1461375`. Lobby, Gast und gemeinsamer Start sind modelliert; der
Controller läuft im privaten Python-Testprozess mit gegen das ZIP geprüften
Quellen. A′ wählt im Modell die lokale abgeleitete Generation. Die gemeinsame
Bindung von Host-Quelldigest und lokaler Variante ist damit noch nicht umgesetzt.
Die Nutzdaten stammen vom selben echten Konto; nur die äußere Kontokennung ist
synthetisch geändert. Die tatsächliche Ladbarkeit fremder Kontonutzdaten, der
Steam-Neustart-/Lobbyablauf und E4 bleiben offen. Dieser Komponententest gibt
weder aktuelles main noch das neue CI-Paket für gemeinsames Spielen frei.

### Vorherige Formatanalyse (E2)

Die drei historischen nativen Testdateien enthalten jeweils eine verschlüsselte
32-Bit-Kontokennung. Im Offline-Versuch stimmt sie mit dem privaten ursprünglichen
Steam-Profilpfad überein. Die äußeren Header sind `DSSS / 2 / 3 / 3`.
Die Archivbytes stimmen mit dem früheren
[E3-Importbeleg](../../validation/native-checkpoint-workspace-2026-11-26.json)
überein. Diese vorausgehende Formatanalyse ist **E2**; ihr Bericht enthält
keinen Spielstart oder zweiten Steam-Account.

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

Zusätzlich stimmt die konkrete Hüllenumsetzung aller drei nativen Testdateien
mit den unabhängig kompilierten unveränderten C#-Referenzklassen überein. Der
Katalogbefund aus E3 beruht damit auf einer gesondert geprüften Umsetzung.

## Vollständiger Dateisatz im Speicher (E2)

`HeaderCipher.resign_save_set_in_memory(files, slot=..., target=...,
expected_hashes=...)` verarbeitet ausschließlich den ausgewählten nativen
Slot, `data021Slot.bin` und `data00-1.bin`. Slot 0 heißt `data000.bin`,
manuelle Slots 1–20 heißen `dataNNNSlot.bin`. Die Dateiwerte werden zuerst
kopiert; vor der Ableitung müssen alle drei Quellhashes, nativen Signaturen
und Kontokennungen zusammenpassen. Die Rückgabe ist eine unveränderliche
Zuordnung zu unveränderlichen Bytes und entsteht erst vollständig.

23 Formatfälle prüfen unter anderem voneinander verschiedene Nutzdaten,
die unabhängige C#-Referenz, Namensbindung, Quellenverlust, beschädigte
Signaturen und unzulässige Headeränderungen. Sie bestehen auch unter
`python -O`; die Integritätsnachprüfung verwendet keine wegoptimierbare
Assertion. Insgesamt bestehen 50 gezielte Fälle für Format, Archiv und
Transfer. Das unabhängige Review hat die 23 Formatfälle separat bestätigt.

Ein zusätzlicher Offline-Lauf verarbeitet die drei unveränderten historischen
nativen Dateien. Das vollständige Ergebnis stimmt pro Datei mit der bereits
unabhängig kompilierten C#-Referenz überein. Rückumsetzung, Quellidentitäten
und Quellbytes sind geprüft. Es wurde kein Spiel gestartet und keine
Spielstandsdatei geschrieben. [E2-Messbericht](../../validation/checkpoint-save-set-format-2026-11-28.json).

Passende Kontohüllen beweisen keine gemeinsame Speichergeneration. Ein späterer
Aufrufer muss die Quellauswahl, ihren konsistenten nativen Abschluss und ihre
Hashbindung gesondert prüfen. Manuelle Slots sind hier nur durch synthetische
öffentliche Formatdaten geprüft. Der Baustein stellt keine Dateien für RE2
bereit und erteilt keine Ladefreigabe.

## Historischer Importvertrag vor MVC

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

## Zurückgestellter Ordner-Schnittstellenvorschlag · nicht implementiert

Der folgende Vorschlag dokumentiert den Stand vor der MVC-Umstellung. Er ist
kein aktiver Integrationsauftrag mehr. Insbesondere wird der Schreibpfad in
einen Koop-Arbeitsordner nicht in den MVC-Verbraucher übernommen.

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

Der E3-Rückvergleich zeigt, dass der vorhandene native Import bereits eine
lokale abgeleitete Generation mit den bisherigen drei Dateihashes verarbeiten
kann. Dieser Schreibpfad soll weiterverwendet werden. Die Abstimmung betrifft
die darüber liegende Bindung: gemeinsamer Host-Quelldigest einerseits und
lokaler Archiv-/Importdigest andererseits. Die Quelle und die Ableitung müssen
beide geprüft bleiben. Das Zielkonto kommt ausschließlich aus dem lokal
authentifizierten Steam-Kontext; Änderungen außerhalb des Kontoblocks und der
Prüfsumme werden zurückgewiesen. Nur die drei festen Dateien dürfen in den
geschützten Koop-Arbeitsordner gelangen. Eine Hostgeneration wird dabei nie
umgeschrieben.

`CheckpointReadiness._verify()`, `read_prepared_checkpoint` und die native
Checkpoint-Zulassung müssten anschließend sowohl die unveränderte Quelle als
auch die konkrete lokale Variante nachweisen. Die Policy-Version und die
Capability-Aushandlung sind gemeinsam mit Sasha und dem anderen Agenten
festzulegen. Schema 5 darf einen solchen Beleg nicht stillschweigend als
seinen bisherigen bytegleichen Import behandeln. Bisherige Aufrufe und ihre
Schutzbedingungen bleiben bis zu dieser Entscheidung unverändert.

## Nächster Laufzeitnachweis

Die aktuelle gemeinsame Abnahme steht in Sashas
[Issue #184](https://github.com/Maaviis/re2-remake-coop/issues/184#issuecomment-7244140799):
Kandidat `ee24fc2`, gemeinsame Überspringen-Funktion aus, neue Serienabnahme.
Diese Formatuntersuchung ändert weder den Kandidaten noch dessen Freigabe.

Für Fortsetzen fehlt zuerst eine nachgewiesene native Lesebereitstellung am
Gasttitel. Der begrenzte Diagnosepunkt, die betroffenen gemeinsamen Aufrufe
und die vollständige spätere Abnahme sind in
[MVC_CONTINUE_CONTRACT.md](MVC_CONTINUE_CONTRACT.md) beschrieben. Sasha stimmt
den neuen Vertrag und den Zeitpunkt mit dem anderen Entwickler ab. E3 des
neuen MVC-Lesepfads, echter fremder Kontoinhalt, normaler Steam-Neustart und E4
sind weiterhin offen.
