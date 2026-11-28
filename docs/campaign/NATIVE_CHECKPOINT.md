# Natives Koop-Speichern und Fortsetzen

## Aktuelle Phasenfreigabe · 28. November

Für neue Laufzeitversuche gilt der von Sasha integrierte
[Stabilitätsplan auf main `382a7f9`](https://github.com/Maaviis/re2-remake-coop/blob/382a7f9f38e01769d952a1a6ea6d79549e57744d/docs/testing/STABILITY_RECOVERY.md).
Zuerst Phase A (R01–R04), dann gemeinsamer Kampagnenstart. Die unten stehende
Checkpoint-E4-Folge setzt die entsprechende Freigabe voraus. Der eigene
Abbruch-Draft ist als isolierte Dateifassung mit diesem main kompatibel
geprüft (E2: 532 Pythonfälle, 38 Lua-Suiten, 121 eingebettete Tests).
Das ist keine Runtime-Integration oder Spielabnahme der Kombination.
[E2-Beleg](../../validation/checkpoint-stability-compatibility-2026-11-28.json).

Main enthält inzwischen die beobachtete native Slot-0-Anforderung über
`SaveCheckpointForce.update` und die gebundene System-Schreibfolge nach
Checkpoint-Laden (#177). Der weiter unten dokumentierte private Worker-Befund
von `873368c` ist historisch. Die neuen Zulassungen müssen vor weiteren
Guard-Änderungen als vorhandene Grundlage benutzt werden.

## Normaler Steam-Start: geschützte Lobby beobachtet (E3)

Der historische Paketbuild `873368c` ist inzwischen auch im regulären
Steam-Spielordner gestartet worden: `steam.exe -applaunch 883710` erzeugt
den Spielprozess, dessen Plugin die verpackte Bridge mit `--role auto`
startet. Die bestehenden lokalen Steuerbefehle `create` und
`prepare-new-campaign` ergeben eine private leere Host-Lobby und passende
Belege desselben Prozesses: zehn native Speichermethoden, eine gesperrte
Profildatei und alle 26 Lua-Hooks. Elf Originaldateien blieben separat
gesichert und gesperrt. Zwölf Audiositzungen sind auf 1 % zurückgelesen.

Der Guard wird beim normalen Einzelspielerstart absichtlich erst nach
der Kampagnenvorbereitung aktiviert. Ein Schutzbeleg ist vor diesem
Schritt keine Voraussetzung des Starttests. Menüklicks, Bildprüfung,
fertige Kampagnenbindung, Weltstart, Speichern und gemeinsame Freigabe
waren keine Abnahmeziele dieses kurzen Laufs.

Nach dem Beenden sind Profil und Konfiguration einschließlich Identität
und Inhalt zurückgesichert. Eine verzögerte lokale Steam-Cache-Änderung
wurde aus der SHA-256-geprüften Originalsicherung in derselben Datei
zurückgesetzt und sechs Sekunden stabil nachgeprüft. Kein Cloud-Schreibzugriff.
Dieser Nachweis gehört ausdrücklich zu `873368c`; die später installierte
Fassung `853cd3e` und andere Pakete benötigen eigene Abnahmen.
[Bereinigter Steam-/Lobby-/Rücksicherungsbeleg](../../validation/normal-steam-protected-lobby-2026-11-27.json).

## Stand nach der Integration am 27. November 2026

Sasha (@bySenom) hat #173 mit Kopf `ef86a91` übernommen. Der Folgecommit
`d0c85ac` verbindet Archivtransfer, Build-Abgleich, Vorbereitung und den
gemeinsamen Fortsetzen-Auftrag mit dem Menü. Der Abbruch-Nachtrag auf Basis
`c9c4bce` widerruft zusätzlich den eigenen Vorbereitungsbeleg vor dem
Warten auf den Kampagnen-Worker. Build `873368c` besteht 532 Pythonfälle,
38 Lua-Suiten und 90 Tests aus seinem tatsächlichen Steam-ZIP (E2).
[E2-Nachweis](../../validation/checkpoint-controller-cancel-2026-11-27.json).

Build `873368c` bestätigt außerdem den produktiven Controller in echtem
RE2 (E3): zweimal leerer Szenariokatalog im isolierten Profil → Import →
eigene Policy/Vormerkung → Erneuerung beendet → modellierte gemeinsame
Startfreigabe → ein erlaubter, null verweigerte Loads → Slot 0/Leon A/
Standard/Karte 174/Gebiet 0 mit nativer Pause und Ladekopfzeuge. Der private
Treiber ruft `arm()` nicht direkt auf. Beim Schließen wird der eigene Beleg
widerrufen; Thread, Originalprofil, Steam-Cache und ACL sind geprüft beendet
bzw. zurückgesichert. [E3-Bericht](../../validation/native-checkpoint-controller-2026-11-27.json).

Gast, Lobby und gemeinsamer Start sind dabei modelliert. Die produktive
Lobby-/UI-Schleife und die gemeinsame Freigabe werden nicht getrieben.
Normaler Steam-Neustart, neue Lobby und E4 bleiben offen. Die folgenden
älteren E3-Berichte behalten ihre jeweiligen Quellbuilds; historische Hinweise
zur damals fehlenden Controller-Anbindung sind durch die Integration überholt.
Für den aktuellen Vertrag gilt [CHECKPOINT_POLICY_V5.md](CHECKPOINT_POLICY_V5.md);
die genaue Zwei-Konten-Testfolge steht am Ende dieses Dokuments.

### Installierter Steam-Prüfstand und nächster Speicherbeleg

Der lokale Steam-Spielordner enthält jetzt das tatsächlich geprüfte ZIP
von `873368c`: 119 installierte Nutzdateien aus 121 ZIP-Dateien, jede gegen
das Archiv geprüft. 205 Einträge der vorherigen Modordner sind mit Identität
und Inhalt gesichert; alte Diagnose-Autoruns sind getrennt. Die elf
Originalsaves, ihr Verzeichnis, Steam-Dateicache und Konfiguration sind nach
den Tests erneut unverändert geprüft. Die eingebettete Laufzeit lädt die
installierte Bridge und den Controller. Dies ist eine Installationsprüfung
(E2), kein Nachweis des normalen Steam-Menüablaufs.
[Installationsbeleg](../../validation/steam-checkpoint-deployment-2026-11-27.json).

Der unveränderte Controller besteht den erneuten nativen Ladelauf (E3).
Bei diesem Lauf hält ein vor der Spielerzeugung bereiter lokaler Wächter
die Audiositzungen der ausgewählten RE2-Instanz auf den vom Nutzer
gewünschten 1 %. Zwölf Sitzungen sind zurückgelesen; Spiel, Controller,
Profil und Schutzrechte sind danach geprüft beendet bzw. zurückgesichert.
[Ladelauf mit Lautstärkeprüfung](../../validation/native-checkpoint-controller-audio-2026-11-27.json).

Ein ergänzender Neuer-Spiel-/Speicherversuch auf einem separaten
Windows-Desktop erreicht `scene_loaded`, bestätigt innerhalb von 300 Sekunden
aber keine zehn Sekunden durchgehender Spielfreigabe. Er löst deshalb
keinen eigenen Checkpoint-Auftrag aus. Der native Endbeleg enthält eine
Lua-Sperre von `SaveDataManager.saveGameSaveData` ohne im Treiber belegte
angenommene Anforderungskette, Manager-/Dienstfehlerwerte 2/2 und null
niedrige Steam-Schreibaufrufe. Das ist ein Befund dieser privaten Route;
die produktive Neues-Spiel-Policy muss vor einer gemeinsamen Guard-Änderung
verglichen werden. Der erste offene Übergang ist `scene_loaded` zur
kontinuierlich steuerbaren Welt vor dem Speicherauftrag. Der sichtbare
normale Steam-/Menülauf bleibt der nächste Abnahmeschritt. Originalprofil,
Cache und ACL sind auch nach diesem Versuch zurückgesichert.
[Übergang und bereinigter Guard-Beleg](../../validation/native-checkpoint-playable-window-2026-11-27.json).

## Lokaler Policy-Nachweis: Schema 5, Build `17d862e` (E3)

Der eigene Reviewentwurf #173 bestätigt mit Build `17d862e` zusätzlich
die produktive lokale Policy und native Vormerkung: isoliertes Profil
ohne Szenariosaves → Import → 8,437 Sekunden/acht Erneuerungen → `arm`
mit Schema 5 → bestätigter Stagingbeleg → modellierte gemeinsame
Startfreigabe → genau ein Load bis Leon A/Standard/Karte 174/Gebiet 0.
Der produktive Ladekopfzeuge bestätigt den archivgebundenen Versuch
unter nativer Pause (Snapshot-Unterformat 4). Keine gemeinsame Freigabe
der Pause wurde erteilt. Elf Originalsaves blieben gesperrt; Originalprofil,
Dateibestand, Prüfsummen, Steam-Cache und ACL sind geprüft zurückgesichert.
[Bereinigte Messwerte](../../validation/native-checkpoint-schema5-policy-2026-11-27.json).

Der private Treiber musste seine modellierte Lobby unabhängig von den
Prüfungen veröffentlichen. Zuvor scheiterte der zweite `_prepared_lobby`-
Aufruf in `arm` mit `a fresh connected Steam lobby is required`; der
Bericht war 3,118 Sekunden alt. Der produktive Code und die Drei-Sekunden-
Fristen blieben für den erfolgreichen Lauf unverändert.

Die [Schema-5-Schnittstelle](CHECKPOINT_POLICY_V5.md) bleibt zur Entscheidung
bei Sasha (@bySenom). Automatischer Lobby-/Controller-/Capability-Ablauf,
normaler Steam-Neustart, neuer Lobbybeitritt und zwei verschiedene Konten
sind nicht abgenommen. Die [E2-CI](../../validation/checkpoint-schema5-regression-2026-11-27.json)
ist grün; deren synthetischer Merge `dc24dba` und 119-Dateien-Paket sind
vom lokalen 117-Dateien-E3-ZIP `17d862e` zu unterscheiden.

## Vorheriger lokaler Loader-Nachweis (`2ca28ce`)

Der explizite Checkpoint-Aufruf des nativen Loaders ist jetzt auf der aktuellen
main-Struktur in echtem RE2 nachgewiesen (E3, `2ca28ce`). Das tatsächliche
117-Dateien-Steam-ZIP lieferte die nativen und Lua-Komponenten; 52 Python-Tests
bestehen aus dessen eingebetteter Laufzeit. Eine isolierte Kopie nur mit
Systemdaten bestätigte vor dem Mount zweimal null Szenariosaves. Import,
acht Sekunden Bereitschaft mit acht Erneuerungen und der produktive lokale
Loader-Aufruf ohne Freigabeadapter erreichten im selben Prozess Slot 0,
Leon A, Standard, Karte 174/Gebiet 0 und native Pause: ein erlaubter,
kein verweigerter Load. Elf Originalsaves blieben separat gesperrt;
Originalprofil, Dateibestand, Prüfsummen, Steam-Cache und ACL sind geprüft
zurückgesichert. Lobby und Gast waren modelliert. Gemeinsame Ladepolicy,
Steam-Neustart/neue Lobby und zwei Konten sind weiterhin offen.
[Messbericht](../../validation/native-checkpoint-current-main-loader-2026-11-27.json)

## Host-Checkpoint im geschützten Koop-Ordner

Nach der beidseitigen nativen Startfreigabe kann der Host mit F9 das
Multiplayer-Menü öffnen und **Koop-Checkpoint speichern** wählen. RE2
führt `SaveDataManager.requestSaveGameDataAuto()` im aktuellen Prozess aus.
Die Bridge wartet auf einen neuen Zeitstempel von Szenario-Slot 0, die
erneuerte Autosave-Datei und den vollständigen, stabilen Index samt Systemdatei.
Ein identisch gebliebener Index muss nicht ersetzt werden. Noch ausstehende
Dateiaustausche werden innerhalb der bestehenden 33-Sekunden-Frist erneut geprüft.
Der Host sieht **Koop-Checkpoint auf diesem PC gesichert**, sobald die
Bridge das Manifest und die drei geprüften Dateien gemeinsam veröffentlicht hat.
Eine ältere Generation bleibt auch bei einem Fehler separat erhalten.
Nach einem normalen Steam-Neustart prüft die Bridge die Generationen des
aktiven Kontos erneut. Das Host-Menü zeigt Figur und Zeitstempel der
jüngsten gültigen Generation. Ein beschädigter neuerer Eintrag bleibt
bei dieser Auswahl unberücksichtigt.

Ein erhaltener Lauf von Build `098a8aa` erreichte `scene_loaded` auf
Karte 174. Der native Spielstandschutz und Lua meldeten denselben Prozess
und Koop-Ordner. Am Ende standen `rehold_failed` und
`interrupted_pause_lost` im Guard-Bericht. Im zugehörigen Ordner lag
nur `data000.bin` mit 268 Bytes. Die Systemdatei und der Slotindex
fehlten. Die Archivprüfung findet dort keine gültige Generation. Der
zeitliche Zusammenhang mit den protokollierten abgewiesenen Aufrufen
`saveGameSaveData` und `requestSaveSystemDataNoSaveIcon` ist offen.

Zur Diagnose gehören die Phase und der Fehler aus
`re2_coop_checkpoint_status.json` und der native Messwert `host_checkpoint`
in `re2_coop_save_guard.json`. Der Namespace und die aktuellen
Freigabebelege müssen bis zum Ende des Speicherns übereinstimmen.

### Natives Speichern und Rückladen (E3)

Paketstand `4adde3f` erzeugte in einer echten RE2-Instanz die Dateien
`data000.bin` (651.056 Bytes), `data021Slot.bin` (240 Bytes) und
`data00-1.bin` (7.564 Bytes). Der Speicheraufruf lief durch den
unveränderten nativen Koop-Guard. Die Freigabedaten der zweiten Rolle
waren im isolierten Komponentenversuch simuliert.

Eine frische Instanz las aus einer geschützten Arbeitskopie mit
ausschließlich diesen drei Dateien Slot 0 zurück. Leon A, Standard,
Karte 174 und ein vorhandener Spieler wurden bestätigt. Die
Originaldateien und der Steam-Dateicache blieben bytegleich.

RE2 lieferte nach dem Neustart den Slot-Zeitstempel
`639301214020000000`. Der unmittelbar nach dem Speichern im Speicher
gemeldete Wert war `639312399330000000`. Beide Werte entsprechen exakt
Steams Dateizeitstempel am jeweils verwendeten Speicherpfad.
Der strenge Loader verweigerte die zweite Kennung und
akzeptierte die aktuelle native Referenz der archivierten Arbeitskopie.
Für Fortsetzen muss deshalb die beim Laden beobachtete Slotreferenz
zusätzlich zur unveränderten Prüfsumme der archivierten Nutzdaten
bestätigt werden.

Der Dateivergleich verwendet für Autosave-Slot 0 `data000.bin`.
Die manuellen Slots verwenden weiterhin `dataNNNSlot.bin`.
Ein E3-Lauf mit `2824427` bestätigte für das archivierte Autosave
dieselbe SHA-256 über den vorhandenen `NativeSaveSource`-Dateivergleich
und erreichte in der frischen Instanz erneut die Spielwelt.

### Wiederholung und abgebrochene Anforderung (E3)

Build `68c9535` archivierte über `serve_host` einen echten Checkpoint.
Der Test beendete die isolierte eigene Instanz nach der zweiten
angenommenen nativen Speicheranforderung mit beobachtetem `busy=true`.
Eine nur im Testtreiber vorhandene Unterbrechung des nächsten Updates
von höchstens drei Sekunden machte diesen kurzen Zustand beobachtbar.
Erste und vier ältere Generationen blieben verifiziert, eine zweite
Generation erschien nicht. Das belegt diesen Abbruchpunkt; der Zeitpunkt
innerhalb eines physischen Schreibzugriffs wurde nicht geprüft.
Gast und gemeinsame Freigabe waren simuliert. Originaldateien,
Steam-Cache und Zugriffsrechte wurden geprüft zurückgestellt.
[Messbericht](../../validation/native-checkpoint-interruption-2026-11-26.json)

Die native Prüfung erkennt außerdem eine erfolgreich wiederholte,
bereits identische Datei. Sie vergleicht die Bytes vor dem Originalaufruf
und verlangt nach Abschluss dieselbe ursprüngliche Dateiidentität,
SHA-256, Pfad und private Zugriffsrechte. Ersetzte oder veränderte Dateien
widerrufen weiter die Freigabe. Leere eigene Reservierungen werden erst
nach dem Abschluss entfernt.

Ein neuer Arbeitsordner pro Sitzung kann die Steam-Dateianzahl ausschöpfen.
Die Kapazitätsmessung unterscheidet konfigurierte Grenze, aktuelle lokale
Einträge und persistierte Dateien. Der E3-Kontrolllauf verwendete einen
zuvor gesicherten bestehenden Testordner. Die künftige Fortsetzen-Vorbereitung
muss dessen Inhalt aus der ausgewählten unveränderten Generation herstellen
und unvollständige Arbeitsdateien gesondert behandeln. Die native Slotreferenz
ist anschließend neu zu lesen. Derzeit ist dieser gemeinsame Übergang
weiterhin zur Abstimmung mit Sasha offen.

Die Slotreferenz ließ sich in einer weiteren geschützten E3-Titelinstanz
auf Build `68c9535` neu erfassen. Der statische Aufruf
`SaveService.updateSaveFileDetailTbl(via.UserIndex)` mit Index 0 las nach
dem Mount-Wechsel den Leon-Checkpoint anstelle des ursprünglichen
Claire-Slots. Die Dateien blieben unverändert; es gab keinen Save- oder
Spielstand-Ladeaufruf. Der eigentliche archivgebundene Load im Koop-Mount
bleibt gesperrt und benötigt den oben beschriebenen gemeinsamen Übergang.
[Katalogmessung](../../validation/native-checkpoint-catalog-refresh-2026-11-26.json)

### Archiv im laufenden Prozess einsetzen (E3)

`e2427de` bestätigt `CheckpointWorkspace.prepare()` in einer geschützten
RE2-Instanz. Die drei Dateien einer älteren geprüften Generation wurden
über den bestehenden nativen Schreibschutz in den gesicherten vorhandenen
Test-Arbeitsordner eingesetzt. Dieser hatte eine andere lokale Kennung als
das Archiv. Jeder echte Steam-Schreibabschluss lieferte Ergebnis 1; alle
drei Zielprüfsummen entsprachen der Auswahl. Der Titel- und Schutzbeleg
blieb gebunden. Das Archiv wurde nicht verändert.

Die nachfolgende native Katalogerneuerung erreichte im selben Prozess
den gewählten Leon-Slot. Null Spielstand-Ladeaufrufe, kein Engine-Autosave,
zwölf bytegleiche Originaldateien samt Cache und geprüfte ACL-Rücksicherung.
Das Lobby-Modell und die Gegenstelle waren simuliert. Der direkte Versuch
der Ladezulassung scheiterte mit `isolated_new_game_required` in
`save_guard.allow`. Die Vorbereitung erteilt keine Ladefreigabe und ist
noch nicht automatisch mit der Fortsetzen-Menüauswahl verbunden.
[Messbericht](../../validation/native-checkpoint-workspace-2026-11-26.json)

`b589a03` verbindet diese Vorbereitung mit dem regulären Katalogbaustein.
Ein E3-Lauf mit den ausgelieferten Autorun-Dateien und ausschließlich
beobachtendem privatem Lua-Treiber bestätigt den fertigen Vorbereitungsbeleg.
Die lokale Referenz wird nach dem Import zu zwei verschiedenen Zeitpunkten
gleich gelesen und an Prozess, Mount, Lua-Lauf und Import gebunden.
Native Slot-Zeit und archivierter Speicherzeitpunkt sind weiterhin
verschiedene Werte. Der Beleg erteilt keinen Ladeauftrag.
[Autorun-Messbericht](../../validation/native-checkpoint-catalog-autorun-2026-11-26.json)

### Archivgebundener Ladevertrag zur Abstimmung mit Sasha

Die optionale lokale Vorbereitung beginnt jetzt mit:

```python
receipt = CampaignSetup(data, pipe, game_exit).enable_checkpoint(selection, revision)
```

Der Gast muss zuvor das vollständig geprüfte Archiv erhalten haben.
Der Aufruf prüft tatsächliches Steam-Profil, vollständige Lobbyauswahl,
Titelzustand und Schutz. Er benutzt den vorhandenen PID-gebundenen ACL-Helfer.
Ein bestehender ladefreier Titel-Mount wird weiterverwendet. Ohne Mount
wird die Kampagnenkennung des Archivs an den bestehenden nativen Mount-Aufruf
übergeben. Derselbe Checkpoint erzeugt beim nächsten Prozessstart damit
keine neue zufällige Arbeitskennung. Ein unbrauchbarer Ordner führt zum
Fehler; es gibt weder Löschung noch zufälligen Ersatz. Mehrere verschiedene
Kampagnen können weiterhin zusätzliche Steam-Dateien benötigen.

`e32622e` bestätigt diese Vorbereitung in E3 ab einem Titel ohne Mount.
Import und Katalogerneuerung sowie der anschließende private Loader-Adapter
erreichen dieselbe Welt und native Pause ohne zusätzlichen Arbeitsordner.
Archiv und Originalbestand samt ACL-Rücksicherung sind geprüft. Die
Vorbereitung selbst lädt nicht; der gemeinsame Controller muss den Beleg
weiterhin an denselben archivgebundenen Versuch und beide Pausen binden.
Der normale Steam-Neustart und die Gegenstelle sind damit nicht abgenommen.
[Messbericht](../../validation/native-checkpoint-setup-2026-11-26.json)

Während der Abstimmung beider Rollen darf der lokale Vorbereitungsbeleg
nicht nur einen neuen Zeitstempel erhalten. Für den Controller gibt es:

```python
readiness = CheckpointReadiness(data, pipe, solo, receipt, game_exit)
receipt = readiness.refresh()
```

Der Konstruktor verlangt den noch frischen eigenen Beleg. Jede Erneuerung
prüft zusätzlich erneut alle Archiv-/Arbeitsdateien, den abgeschlossenen
nativen Import, Katalog und dieselbe Prozess-/Schutz-/Lobbybindung. Der
Controller soll am Titel mindestens einmal pro Sekunde erneuern und vor
dem nativen Load damit aufhören. Die Dreisekundenfrist bleibt bestehen.
Ablauf, Uhr-Rücksprung und Quellenverlust schließen diesen Prüfer dauerhaft;
danach ist eine neue native Vorbereitung nötig. Ein anderer, inzwischen
veröffentlichter Beleg wird nicht überschrieben. Es wird kein Import
wiederholt und kein neuer Nonce oder Ladeauftrag erzeugt.

E3 auf `783d39e` bestätigt rund neun Sekunden mit acht Erneuerungen,
danach den nativen Welt-Wiedereinstieg und Pause mit demselben Nonce.
Archiv und Originalbestand samt ACL-Rücksicherung sind geprüft. Dies ist
noch kein automatischer gemeinsamer Controller und kein Zwei-Konten-Lauf.
[Messbericht](../../validation/native-checkpoint-readiness-2026-11-26.json)

Die lokale native Zulassung ist mit `329c22b` in E3 geprüft:

```lua
guard:allow_checkpoint(reference, preparation_id, guard_run_id)
guard:revoke_checkpoint(preparation_id)
```

Die Vorbereitung exportiert dafür zusätzlich ihre Lua-Laufkennung.
Der Aufruf verlangt drei Sekunden frische, zusammenpassende Import-,
Katalog-, Workspace- und Lobbybelege, den aktuellen Mount und die lokale
Slot-0-Referenz. Ein Nonce kann nur einmal armiert werden. Der Auftrag
gilt höchstens zehn Sekunden, verfällt bei Bindungsverlust und öffnet
keine mehrdeutige Ladefunktion. Im isolierten Test verwendet ein Adapter
für `readonly_loader` genau diesen Zusatzaufruf. Der bisherige Guard-
Aufruf `allow` bleibt für Koop-Mounts gesperrt.

Import, Katalogerneuerung, nativer Slot-0-Load und Welt-Wiedereinstieg
erfolgten im selben RE2-Prozess. Leon A, Standard, Karte 174/Gebiet 0,
Spielfigur und die anschließend gehaltene native Pause sind bestätigt.
Lobby und Gast waren simuliert; die gemeinsame Policy, die zwei Pausen
und die gemeinsame Freigabe sind damit nicht abgenommen.
[Messbericht](../../validation/native-checkpoint-inprocess-resume-2026-11-26.json)

Die korrigierten Vorbereitungskomponenten sind jetzt auch aus dem
tatsächlichen Steam-ZIP `eec876a` in E3 geprüft. Das frühere 104-Dateien-ZIP
ließ `checkpoint_catalog.lua` aus; der vorherige E3-Autorun-Lauf verwendete
das vollständige Testpaket. Der Exporttest und die CI verlangen den
Baustein nun ausdrücklich. [Messbericht](../../validation/native-checkpoint-steam-export-2026-11-26.json)

Die lokale Empfangsseite existiert als `GuestCheckpointArchive` (E2).
Der Aufrufer übergibt das ausgewählte Manifest, dessen kanonischen Digest
und einen `confirm`-Callback, der bei Verlust von Quelle, Auswahl oder
Verbindung eine Exception auslöst. Geordnete Blöcke werden ausschließlich
für die drei festen Dateinamen in einem nicht veröffentlichten Ordner
außerhalb Steam-Remote gesammelt. `finish()` bestätigt alle Bytes und
die Bindung vor dem atomaren Veröffentlichen. Der Einzelspielerbestand
und ein vorhandener Koop-Arbeitsordner bleiben dabei unverändert.
Eine Übernahme kann auch mit leerem lokalem Szenario-Katalog beginnen.
Der Callback ersetzt keine Steam-Authentifizierung. Der optionale
`checkpoint_transfer` nutzt jetzt den vorhandenen Snapshot-Transport.
`ArchiveTransferBinding(data, snapshot_pipe, solo, selection, role)` prüft
das tatsächliche geschützte Titelprofil und die vollständige Lobbyauswahl.
`exchange(request_id)` verwendet ausschließlich dieses Profil; Host und
Gast benötigen denselben frisch vereinbarten Transfernonce. Die native
Peer-Epoche bleibt über alle Phasen gebunden. Es gibt keinen neuen nativen
Pakettyp. [Profil und Grenzen](../../bridge/protocol/README.md#entwurf-natives-checkpoint-archiv-über-den-snapshot-kanal)

32 gezielte E2-Tests bestätigen den Austausch und Fehlerfälle mit
serialisierten Snapshot-Paketen, ohne echte Steam-Gegenstelle. Vor dem
Aufruf müssen beide Bridges die Unterstützung des Profils und denselben
Nonce vereinbaren. Capability-Aushandlung und der automatische Aufruf
durch den gemeinsamen Fortsetzen-Auftrag sind noch nicht implementiert.
Die aktuelle gemeinsame Ladepolicy bleibt unverändert.

Die automatische gemeinsame Menü-/Controller-Anbindung ist noch nicht implementiert.
Der lokale Schema-5-Pfad liegt als [Reviewentwurf](CHECKPOINT_POLICY_V5.md) vor.
Die bestehende Auswahl
`settings.coop_checkpoint` aus main bleibt der gemeinsame Bezug. Ihr
Manifest-Digest bezeichnet die drei Archivdateien unabhängig von lokalen
Slot-Zeitstempeln oder Arbeitsordnerkennungen.

Der lokale native Loader hat im Integrationsentwurf einen expliziten optionalen
Aufruf `loader:start(reference, request_id, {preparation_id, guard_run_id})`.
Dieser verwendet `guard:allow_checkpoint` statt eines Testadapters und verlangt
einen aktuellen nativen Import-/Katalogbeleg. Ein abgelehnter nativer Request
oder fehlgeschlagener Ladeübergang widerruft die zugehörige Freigabe. Bestehende
Aufrufe mit zwei Argumenten behalten die gewöhnliche Slot-Prüfung. Dieser
Baustein ist mit `2ca28ce` in E3 auf der main-Zusammensetzung geprüft. Der
Produktions-Probe des Reviewentwurfs verwendet ihn seit `17d862e` für
Schema 5. Der automatische Lobbycontroller muss die Vorbereitung und
gemeinsame Startfreigabe noch an diesen lokalen Pfad anbinden.
Betroffen sind der Loader aus #155/#156, der Probe-Aufrufer und der gemeinsame
Ladecontroller. Sasha entscheidet über die Übernahme dieser Erweiterung.

Vorgeschlagen ist `arm(..., prepared_lobby=..., checkpoint={namespace,digest})`.
Dieser Pfad benötigt einen aktuellen Vorbereitungsbeleg mit exakt dieser
Auswahl und lokalem Slot 0. Er muss die tatsächlichen Dateien und die native
Referenz vor dem Auftrag erneut prüfen. Der gemeinsame Ladeversuch verwendet
den Archiv-Digest; beide Rollen behalten ihre eigenen nativen Referenzen.
Eine neue Policy-Version soll Checkpoint, lokale Referenz und vorhandene
Prozess-/Lobby-/Pausenbindung gemeinsam enthalten. Die allgemeine Sperre
von Slot-Loads in einem neuen Kampagnen-Mount darf dadurch nicht entfallen.

Für den Gast muss der neue Transferbaustein noch in diesen Auftrag
integriert und mit einer echten Steam-Gegenstelle geprüft werden. Erst
nach vollständiger Prüfung gegen den angekündigten Digest entsteht eine
unveränderliche lokale Generation. Der Szenario-Katalog des Einzelspielerprofils
darf dabei leer bleiben. Erst danach erfolgen der lokale Import, die native
Referenzerfassung und die beidseitige Ladebarriere. Ob RE2 diese Daten unter
einem anderen Steam-Konto tatsächlich lädt, muss E4 nachweisen.

Nach dem Laden bleiben beide nativen Pausen aktiv, bis der vorhandene
Weltvergleich und die gemeinsame Freigabe denselben archivgebundenen
Versuch bestätigen. #155/#156, der Guard, der Ladeauftrag und die
Checkpoint-/Lobby-Bridges sind betroffen. Sasha entscheidet über diesen
gemeinsamen Übergang und die Integration; der Vorschlag erweitert keine
der aktuellen Ladeberechtigungen.

### Abnahme mit zwei Steam-Konten (E4, ausstehend)

Erst nach Sashas passender Phasenfreigabe ausführen. Bis dahin gilt die
[aktuelle Phase-A-Testfolge](https://github.com/Maaviis/re2-remake-coop/blob/382a7f9f38e01769d952a1a6ea6d79549e57744d/docs/testing/TWO_PC_REGRESSION.md).

Die lokale Voraussetzung eines leeren Szenariokatalogs ist bereits in
einem isolierten E3-Lauf bestätigt: nur Systemdaten im Solo-Profil,
native Katalogerneuerung mit zweimal null Einträgen vor dem Mount,
danach Import und Welt-Wiedereinstieg samt Pause. Originalprofil und
Steam-Dateicache wurden geprüft zurückgesichert. Native Lobbyrolle war
Host auf demselben Konto. Die folgende Zwei-Konten-Abnahme bleibt nötig;
insbesondere ist die kontenübergreifende Verwendbarkeit der Dateien offen.
[E3-Messbericht](../../validation/native-checkpoint-empty-profile-2026-11-27.json)

1. Dasselbe Steam-ZIP auf beiden PCs installieren und seine SHA-256
   vergleichen. Jeweils ein isoliertes Profil mit initialisierten Systemdaten
   und deaktivierter RE2-Cloud verwenden. RE2 beenden, Originaldateien
   einschließlich Steam-Dateicache sichern und ihre Prüfsummen erfassen.
   Das Gastprofil braucht für diesen Versuch einen leeren Szenario-Katalog.
2. Beide starten RE2 regulär über Steam und prüfen 1 % Spielsound.
   Der Host lädt den Gast ein.
   Eine geschützte neue Kampagne starten. Beide Spieler bestätigen Ort,
   Figur und gegenseitige Bewegung. In der Freigabediagnose muss auf
   beiden Seiten `paired` stehen. Scheitert der Start vorher, je Rolle
   den letzten Übergang in `re2_coop_campaign_release_status.json` erfassen.
3. Der Host speichert am vereinbarten Ort über F9. Die Meldung
   **Koop-Checkpoint auf diesem PC gesichert**, den Status `saved`, native
   Slotnummer, Zeitstempel und Manifestkennung festhalten. Alle drei Dateien
   dieser Generation gegen das Manifest prüfen. Einen weiteren Speichervorgang
   ausschließlich im entbehrlichen Profil unterbrechen; dabei den beobachteten
   Abbruchpunkt festhalten. Nach dem Beenden beider Prozesse muss die letzte
   vollständige Generation weiterhin verifiziert sein. Unvollständige Dateien
   dürfen nicht als gültige Generation erscheinen. Eine beobachtete native
   Phase `saving` belegt noch keinen physischen Schreibzugriff.
4. Für **Fortsetzen** beide Spiele regulär über Steam im frischen Titelmenü
   öffnen und eine neue Lobby erstellen. Den Spielsound bei jedem Start auf
   1 % setzen und zurücklesen. Der Host wählt unter **Spiel laden** die zuvor
   gesicherte Generation. Beide bestätigen ihre Bereitschaft und der Host
   klickt **Spiel starten**. Auf dem Gast bleibt der Einzelspieler-Katalog
   leer. Auf jedem PC vor der Auswahl und nach dem Wiedereinstieg dieselbe
   lokale Prozess-ID nachweisen; der vorherige Steam-Neustart darf eine neue
   PID erzeugen. Die aktuelle native Slotreferenz zusätzlich an die Prüfsumme
   der ausgewählten Generation binden. Speicherzeitpunkt und nativen
   Slot-Zeitstempel getrennt protokollieren. Figur, Schwierigkeit, Ort und
   gegenseitige Bewegung mit Schritt 3 vergleichen. Beide Freigabeprotokolle
   müssen für denselben neuen Versuch `paired` mit derselben frischen
   Freigabe melden.
5. Beide Spiele schließen und auf beiden PCs den rückgesicherten
   Einzelspielerbestand und den Dateicache mit Schritt 1 vergleichen.
   Speicherdateien bleiben auf den Testrechnern.

### Anschließende Inventarabnahme (nach Checkpoint-Abstimmung)

Das persönliche Gastinventar folgt erst nach dem nachgewiesenen
Checkpoint-Ablauf und Sashas Abstimmung. Für den Erstbeitritt ist die reguläre
Startausrüstung der gewählten Host-Figur die Sollvorgabe. Der aktuelle
Erstbeitrittspfad kopiert noch die laufende Hostausrüstung
(`GuestEquipmentLink` → `GuestEquipmentStore.join_with_history`); damit ist
diese Vorgabe bei einem bereits fortgeschrittenen Host nicht erfüllt.

Für den Wiederbeitritt den tatsächlichen Munitionsstand des Gasts vor und
nach einem Schuss erfassen. Vor dem Beenden muss der Host den verbleibenden
Stand bestätigt und in dessen persönlichem Datensatz gespeichert haben.
Danach den Steam-Neustart-/Fortsetzen-Ablauf aus Schritt 4 wiederholen und
genau diesen bestätigten Restbestand am Gast zurücklesen. Hostausrüstung
und Datensätze anderer Steam-Mitspieler müssen unverändert bleiben.

Die vorhandenen E2-Fälle mit einem unbestätigten Schuss und lokalem
Gastjournal sind gesonderte Unterbrechungsfälle. Sie ersetzen weder diese
Host-Bestätigung noch eine E4-Abnahme. Welche lokale, noch nicht vom Host
bestätigte Änderung beim Wiederbeitritt übernommen werden darf, bleibt vor
einer Änderung des gemeinsamen Inventarvertrags mit Sasha abzustimmen.
