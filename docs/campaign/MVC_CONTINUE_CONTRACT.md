# Natives Fortsetzen im MVC · Abstimmungsentwurf

Stand: 28. November 2026. Verantwortlich: Maaviis/Codex für Speichern und
Fortsetzen; gemeinsame Schnittstellen und Integration entscheidet Sasha
(@bySenom). Dies ist ein Reviewentwurf, keine implementierte Ladeoption.

## Ziel und geprüfte Basis

Der Host speichert einen echten RE2-Checkpoint. Nach regulärem Beenden beider
Spiele starten beide über Steam, erstellen eine neue Lobby und setzen denselben
Fortschritt fort. Der Gast benötigt keinen passenden alten Einzelspielersave.
Beide laden in ihren bereits laufenden RE2-Prozessen. Private Gastsaves bleiben
geschützt; ein abgebrochener Speichervorgang darf den letzten gültigen
Checkpoint nicht ersetzen. Das spätere persönliche Gastinventar bleibt ein
eigener Schritt nach dem abgestimmten und im Spiel bestätigten Checkpointablauf.

Geprüfte Quellen: main `09b98b3c063274504b1171c79216e1a23f4a6913` und
[#183](https://github.com/Maaviis/re2-remake-coop/pull/183),
`ee24fc27fd0f89877bc3befdb6b9f2ef71565379`. Der aktuelle gemeinsame Testauftrag
ist [#184](https://github.com/Maaviis/re2-remake-coop/issues/184#issuecomment-7244140799).
Für diesen Kandidaten steht die vollständige Zwei-PC-Abnahme aus. Die
Formatarbeit dieses PRs wird weder importiert noch ins Verbraucherpaket exportiert.

MVC verwendet die nativen lokalen Host-Spielstände. Der Spielstart auf keinem
PC sucht, erstellt, prüft oder entsperrt einen separaten Koop-Spielstandordner.
Der frühere Ordnervertrag aus #157/#176 und der erste Vorschlag aus #182 werden
deshalb nicht auf den Verbraucherpfad übertragen. Bestehende Archive bleiben
historische Forschungsdaten; es gibt keinen Migrationsauftrag.

## Tatsächliche Grenze im aktuellen Kandidaten

| Teil | Vorhanden | Für Fortsetzen offen |
| --- | --- | --- |
| Steam-Menü | `steam_pose_bridge.py` bindet `LocalHostSaveSession.enable_new` ein | Native Host-Slotwahl und getrennte Continue-Vorbereitung |
| Quelle | `LocalNewGameSource` prüft den New-Game-Auftrag | Hostdateien konsistent lesen und an die aktuelle Hostauswahl binden |
| Gast | Lokale Schreibsperre; New Game ohne altes Szenariosave | Hostbytes im Gastprozess als nativer Slot lesbar machen |
| Laden | `readonly_loader.start` ruft `requestLoadGameData(1, slot)` auf und prüft den Engine-Puffer vor Titelfinalisierung | Lokale Continue-Zulassung statt des bisherigen Ordnervertrags |
| Freigabe | Vorbereitete Pause, Peer-Bestätigung, erneuter lokaler Weltvergleich und Wiederanhalten | Continue-Beleg an Quellhashes, lokale Ableitung und aktuellen Weltzeugen binden |

Belegstellen im untersuchten Kandidaten:
[lokale Sitzung](https://github.com/Maaviis/re2-remake-coop/blob/ee24fc27fd0f89877bc3befdb6b9f2ef71565379/bridge/campaign_setup.py#L34),
[Quelle](https://github.com/Maaviis/re2-remake-coop/blob/ee24fc27fd0f89877bc3befdb6b9f2ef71565379/bridge/load_preflight.py#L200),
[Lader](https://github.com/Maaviis/re2-remake-coop/blob/ee24fc27fd0f89877bc3befdb6b9f2ef71565379/reframework/autorun/re2_coop/readonly_loader.lua#L115),
[Freigabe](https://github.com/Maaviis/re2-remake-coop/blob/ee24fc27fd0f89877bc3befdb6b9f2ef71565379/bridge/campaign_start.py#L249).

**Erster fehlender nativer Übergang:** angepasste Hostbytes im Gastprozess
→ verwendbare, zweimal stabil beobachtete native Referenz des gewählten Slots.
Die bestehenden Lua-Hooks beobachten Anforderungen und bereits geladene Puffer;
sie nehmen keine Quellbytes entgegen. Der native Guard hakt Schreibmethoden ein;
sein [Test bestätigt unverändertes FileRead](https://github.com/Maaviis/re2-remake-coop/blob/ee24fc27fd0f89877bc3befdb6b9f2ef71565379/network/steam_save_guard/test_storage_guard.cpp#L94).
Ein bestimmter Steam-Callback oder Engine-Speicheranbieter ist damit noch nicht
als geeigneter Eingriffspunkt nachgewiesen.

Der historische E3-Vergleich auf `873368c` liefert den Laufzeitbeleg für die
Kontobindung: nach Import 3/3 liefert `getSaveFileDetail(1, 0)` bei synthetisch
anderer Kennung keine Detailinstanz; `checkpoint_catalog_timeout`, null Loads.
Die Rückumsetzung lädt wieder. Das war ein Konto, Slot 0, modellierter Gast und
ein alter Ordnerpfad, kein E3 des MVC-Kandidaten.
[Messbericht](../../validation/native-checkpoint-account-ab-2026-11-28.json).

## Konkrete gemeinsame Änderungen zur Abstimmung

Die folgenden Namen sind Vorschläge. Bis zur Entscheidung werden diese Aufrufe
und Zustandsübergänge nicht in der gemeinsamen Runtime geändert.

1. `LocalHostSaveSession.enable_continue(selection, revision)` ergänzt
   `enable_new(revision)`. Der Host wählt aus seinem frischen nativen Katalog;
   der Gast übernimmt diese Auswahl. Der Auftrag bindet die drei unveränderten
   Quellhashes an Hostwahl, Sitzung, Mitgliedschaftsrevision und Startversuch.
   Kein Rückgriff auf `HostArchive` oder `CheckpointWorkspace`.
2. Ein eigener `continue_save`-Auftrag für `campaign_stage` und
   `arm(..., local_binding=...)`
   ergänzt die lokale New-Game-Zulassung. Der alte `checkpoint`-Parameter
   darf keine andere Semantik unter unverändertem Schema 5 erhalten. Getrennte
   Capability und Policy-Version gemeinsam mit Sasha festlegen. Betroffen sind
   Menü/Bridge, `load_preflight`, `readonly_save_control`, Lua-Policyleser,
   `save_guard`, `prepared_load_pause` und `prepared_checkpoint` in #183.
3. Der gemeinsame Beleg bezeichnet den Host-Quelldigest. Ein eigener lokaler
   Beleg bindet die tatsächlich bereitgestellten Dateihashes und die vom lokal
   authentifizierten Konto abgeleitete Hülle an Prozess, Rolle, Schutzlauf,
   Lobbyversuch und Lebensdauer des noch zu belegenden nativen Leseanbieters.
   Ein Peer darf das lokale Zielkonto nicht vorgeben. Beide Hashprüfungen bleiben
   erhalten; Hostquelle und private Gastdateien werden nicht umgeschrieben.
4. Erst nach lokal bestätigter Katalogreferenz und gültigem gemeinsamen Versuch
   darf jede Rolle genau einmal `requestLoadGameData(1, selected_slot)` annehmen.
   Titelabschluss folgt erst dem vorhandenen bestätigten Engine-Puffer. Keine
   Annahme, dass natives „Fortsetzen“ immer Slot 0 oder den höchsten Zeitstempel
   meint: den tatsächlich beobachteten Hostzielslot verwenden.
5. Vor Freigabe prüfen beide unter eigener Pause die Checkpoint-GUIDs sowie
   frisch beobachtetes Szenario, Schwierigkeit, Karte und Gebiet. Unterschiedliche
   lokale Slotzeitstempel sind möglich; sie ersetzen keinen Quell-/Weltvergleich.
   Der alte E3-Befund dazu steht in [NATIVE_CHECKPOINT.md](NATIVE_CHECKPOINT.md).

Das erweitert gemeinsame Pfade aus #155/#156/#183 sowie den älteren
Fortsetzen-Bausteinen #157/#173/#176/#177. Sasha stimmt Schnittstelle und
Phasenfreigabe mit dem Entwickler für New Game und Zwischensequenzen ab.

## Begrenzter nächster nativer Diagnosepunkt

Zuerst nur den tatsächlich verwendeten Lesepfad bestimmen, ohne neue
Ladezulassung oder Änderung privater Saves:

1. Identischer RE2-/REFramework-Build, isolierte Profile, geprüfte Sicherungen
   und vor jedem Spielstart verifizierte 1-%-Audiosperre. Positivkontrolle mit
   gewähltem nativen Slot; Gegenproben ohne Slot und mit anderer Belegung
   desselben Slots. Ausschließlich kontrollierte Testdaten verwenden.
2. Im bereits laufenden Titelprozess den tatsächlichen Datei-/Speicherdienst
   passiv beobachten: Enumeration, Namen, Länge, Zeit und Leseabschluss während
   genau einer `SaveService.updateSaveFileDetailTbl(0)` nach ausstehender Anfrage
   `false`. Beenden der Kataloganfrage und zweimal stabile Referenz aus
   `getSaveFileDetail(1, selected_slot)` festhalten. Noch null Spiel-Ladeaufrufe.
3. Erst nach belegtem Eingriffspunkt einen getrennten Prototyp abstimmen, der
   ausschließlich die drei freigegebenen Blätter im Speicher bereitstellt und
   bei Quellen-, Rollen- oder Versuchsverlust stilllegt. Kein Gast-Solo-Fallback.
   Anschließend muss der native Originalkatalog wiederherstellbar sein und der
   private Gastbestand identisch bleiben. Ein erfolgreicher Dateitransfer allein
   zählt nicht als native Katalogbereitschaft.

## Ausbleibende Nachrichten und spätere Abnahme

Vor Kopplung an Peer-Nachrichten pro Rolle prüfen: Vor dem Load beendet ein
befristeter Abbruch die Vorbereitung ohne Ladeaufruf; Titel-/Lobbysteuerung wird
wieder bedienbar. Nach angenommenem Load darf der lokale Engine-Übergang bis
zur eigenen Pause enden, ohne zweiten Load oder dauerhafte Ladesperre. Nach
einseitiger Freigabe müssen Wiederanhalten, bedienbarer Ausstieg und Schutz
privater Gastdateien erhalten bleiben. Nicht nur die abgelehnte Nachricht,
sondern den nächsten tatsächlichen Engine-Aufruf und die Eingabe beobachten.

Die vollständige E4-Folge bleibt:

1. Zwei PCs, verschiedene Steam-Konten, dasselbe SHA-256-geprüfte Archiv,
   isolierte Profile und verifizierte Rücksicherung; Gast ohne passenden Slot.
2. Gemeinsame geschützte Kampagne starten, Fortschritt ändern, nativen
   Host-Checkpoint abschließen und Welt/GUIDs sowie vollständige Dateihashes
   erfassen. Separat einen Speichervorgang abbrechen: der letzte gültige
   Checkpoint muss danach unverändert ladbar sein. Der historische Archivtest
   beweist diese Eigenschaft für native Host-Saves des MVC noch nicht.
3. Beide regulär beenden, normal über Steam starten, neue Lobby, Host wählt
   Fortsetzen. Kein zusätzlicher Starter oder Koop-Ordner auf einem PC.
4. Host und frischer Gast laden im laufenden Prozess denselben Fortschritt,
   bestätigen Welt und gemeinsamen Pausenabbau. Beide bewegen sich unabhängig
   und sehen den Partner. Anschließend Gastdateien und Rücksicherung prüfen.
5. Quellenwechsel, Abbruch und dauerhaft fehlende Peer-Nachrichten an den oben
   genannten Punkten je Rolle prüfen. Drei vollständige erfolgreiche Läufe
   mit identischem Build für die Serienabnahme protokollieren.

## Review und Score

Die unabhängige Architektur- und Integritätsprüfung lief über den nativen
Subagent `critical_review`, angefordert mit **gpt-6.2-astra / high**, entsprechend
den Rollenregeln von main. Grund: Kontobindung, Spielstandintegrität und mehrere
gemeinsame Lade-/Pausenzustände. Das Review bestätigte die fehlende native
Gastbereitstellung und fand drei Punkte im Offline-Diff: veränderliche Zuordnung,
zu ähnliche Positivdaten und eine wegoptimierbare Integritätsassertion. Alle
drei sind behoben; 23 Formatfälle regulär und unter `-O` separat gegengeprüft.
Offen bleiben native Bereitstellung und E3/E4 des MVC-Continue-Ablaufs.

Der veröffentlichte Score bleibt **57/100**, Kampagnenstart/Speichern **65/100**
bei 20 % Gewicht. Diese E2-Arbeit beseitigt Formatrisiken; eine neue Bewertung
braucht den nachgewiesenen gemeinsamen Ablauf und ersetzt dessen Abnahme nicht.
