# Native Engine Integration First

## Ausgangslage und Evidenz

Ausgangspunkt ist `5b4f3c9` und das neue Zwei-PC-Feedback vom 29. November
2026. Der verbesserte Bewegungsrenderer und seine Lebenszyklusprüfungen
bleiben die Basis. Der Spieleractor besitzt eigene Meshes, eine native
Motion mit kopierten lokalen Banks und angehängte Ausrüstung. Eine zweite
vollständige native Spielerinstanz ist damit bisher nicht nachgewiesen.
Der gemeinsame Tankstellenabschnitt ist das nächste Abnahmeziel.

Die Architekturprüfung ging den folgenden Reparaturen voraus. Native
Codex-Subagents mit getrennten Schreibbereichen untersuchten die Systeme.
`gpt-6.2-astra/high` prüfte Charakterregistrierung und Prefabs,
`gpt-6.2-sol/high` Animation und Movement und `gpt-6.1-sol/high` die beiden
Bereiche Welt/Events und Gegner/Kampf. Der Koordinator untersuchte Ausrüstung,
Licht und Audio. Die hohen Stufen waren für native Besitzerzuordnung,
Variantenidentität und Freigabebindung erforderlich. Astra überprüft die
fertigen Animations- und Netzwerkänderungen unabhängig. Alle genannten
Modelle wurden tatsächlich als native Subagents aufgerufen.

Die installierte TDB 70 wurde ausschließlich lesend untersucht. Der dabei
geprüfte RE2-Executable-Hash lautet
`6caaa815bf9e95f8a841bc81fdf29fec55e836c87bab8a76d55c69bef9ada941`.
Vorhandene Methoden sind E1-Schnittstellennachweise. Ihr sicheres Verhalten
in einer zweiten nativen Instanz benötigt eigene E3-/E4-Nachweise.

## Externe Referenzen und Lizenzprüfung

EMV-Engine wurde auf `a8a89961fde640d542afc72bd66fd8e12f3b82b3`
festgehalten. Der Spawner verwendet den Survivor-Register und dessen
Player-/Npc-/Actor-Prefabs. Er behandelt ausdrücklich auch den Fall, dass
ein neuer Survivor zum aktuellen Spieler wird. Das ist ein untersuchter
Lebenszykluskonflikt. Die Utility-Bibliothek bietet Referenzen für native
MotionInfo-Abfragen und Ressourcen. [EMV-Spawner](https://github.com/alphazolam/EMV-Engine/blob/a8a89961fde640d542afc72bd66fd8e12f3b82b3/Enemy%20Spawner/reframework/autorun/Enemy%20Spawner.lua)

EMV-Engine verwendet MIT, Copyright 2024 alphaZomega. REFramework wurde
für die Quellprüfung auf `22c713cef9372b918c08d3c0550fcec0ea6714e4`
festgehalten und verwendet ebenfalls MIT. Bei einer Codeübernahme sind
Urheber- und Lizenzhinweise mitzuführen. Diese Prüfung übernimmt zunächst
API-Erkenntnisse und eigene Implementierungen. Der vollständige EMV-Init
wird dadurch keine zusätzliche Laufzeitabhängigkeit.
[EMV-Lizenz](https://github.com/alphazolam/EMV-Engine/blob/a8a89961fde640d542afc72bd66fd8e12f3b82b3/LICENSE.md),
[REFramework-Lizenz](https://github.com/praydog/REFramework/blob/22c713cef9372b918c08d3c0550fcec0ea6714e4/LICENSE)

REFramework dokumentiert native Methodenaufrufe, Transform-Zugriff sowie
Callbacks vor und nach Moduleinträgen. Die Reihenfolge ist für die Trennung
von Beobachtung, nativer Animation und abschließender Gelenkanwendung
relevant. Die Existenz eines allgemeinen Callbacks bestätigt noch keine
geeignete Ausführungsstelle für RE2-IK.
[SDK](https://refdocs.praydog.com/api/sdk.html),
[Callbacks](https://refdocs.praydog.com/api/re.html),
[FSM-Editor](https://refdocs.praydog.com/bhvt_editor/bhvt_editor.html)

Die RE2-Taschenlampensteuerung in REFramework verwendet globale
Illumination-/SweetLight-Zustände. Für einen unabhängigen Partner müssen
seine eigenen Lichtobjekte identifiziert werden. Eine globale Aktivierung
kann die lokale Lampe beeinflussen.
[ManualFlashlight](https://github.com/praydog/REFramework/blob/22c713cef9372b918c08d3c0550fcec0ea6714e4/src/mods/ManualFlashlight.cpp)

Das Verbraucherpaket verwendet weiterhin die gepinnten REFramework-Header
`d1461375aee4ec3f313170f8eaad12064eb542d9`. Die neuere Quellreferenz oben
bezeichnet die Untersuchung. Sie bedeutet keinen Austausch des installierten
Frameworks. Das untersuchte Refdocs-Repository stand auf
`5fe725b3e306de787f4ef7b037077f523b64d529`. Es wurde keine eigenständige
Lizenzdatei gefunden. Dokumentation wird verlinkt, ihr Text und Beispielcode
werden nicht übernommen.

## Native Character Integration

Die tatsächliche TDB bestätigt einzelne Player- und Npc-Slots im
SurvivorManager sowie eine Actor-Sammlung. PlayerManager stellt den aktuellen
Spieler, dessen Condition und Eingabe bereit. ActorCondition verweist auf
einen Timeline-SurvivorActorController. Seine Fähigkeit zu unabhängigem
Gameplay und schadensfreier Registrierung ist offen.

Vor einer Instanziierung sind aktueller Player, Npc, Actor-Bestand, Kamera,
Eingabe, Speichereigentümer und Event-Eigentümer zu erfassen. Danach müssen
Registrierung und Entfernung ausschließlich das eigene Objekt betreffen.
Die Entfernung nach SurvivorType verlangt eine Prüfung auf vorhandene
Storyfiguren desselben Typs. Ordner-Resets sind kein geeigneter Rückweg.

Der nächste native Integrationsschritt ist eine explizite isolierte
Actor-Prefab-Probe mit diesen Vorher-/Nachher-Belegen. Bis dahin bleibt
die sichere bestehende Rendererinstanz erhalten. Eine zusätzliche vollständige
native Remote-Controllerinstanz auf demselben PC ist E0, ihre verfügbaren
Schnittstellen sind E1. Der eigene native Controller auf dem Gast-PC ist
davon getrennt; sein Einstieg bei Neues Spiel steht im folgenden Abschnitt.

Die Folgeprüfung zu `c8ba958` bestätigt die zentrale Begrenzung genauer:
`SurvivorManager.Actors` ist eine `Dictionary<SurvivorType, ActorCondition>`.
`onAddActor` erhält die konkrete Condition, `onRemoveActor` nur den Figurentyp.
Zusätzlich führt der native ActorManager aktive, ausgelagerte und gespeicherte
Actor-Kontexte nach demselben Typ. Ein eigener GameObject-Name oder Ordner
belegt deshalb keine unabhängige Registrierung oder sichere Entfernung einer
zweiten Claire. Auch der native Npc-Slot ist eine globale Einzelzuordnung.
Die Existenz von `NpcController.requestMove` und `requestFollow` liefert
keinen zweiten unabhängigen Controller.

`2c752f9` erweitert die bestehende optionale Sonde um den tatsächlichen
Actor-Slot und diese drei Kontextlisten. Die Rolle `ACTOR=3` und die erlaubten
`PL####`-Survivorwerte stammen aus der installierten TDB. Fehlende Manager,
ein wechselnder Slot und unbekannte Typen erzeugen keinen leeren freien Slot.
Es werden höchstens acht Typen mit jeweils zwei Registerabfragen betrachtet.
Prefab- und Kontexteinträge teilen das vorhandene 64er-Budget. Die Sonde
verändert weder Registrierung noch Figurenlebensdauer. Die Einzelabfragen
sind keine atomare Engine-Transaktion. Ein zusätzlicher nativer Actor ist
damit weiterhin nicht implementiert.

`b7c4712` erweitert die vorhandene optionale Laufzeitsonde. Sie erfasst native
Player-/Npc-/Actor-Prefabs, Komponentenbesitzer, Vital-/Pad-Zustand, Motion-Banks
und FSM-Layer. Die Abfrage verlangt passende native Empfängertypen. Sie liest
höchstens 64 Registereinträge und 32 FSM-Layer pro Sekunde. Einzelne Lesefehler
verdrängen keinen bestehenden Rendererbeleg. Es gibt keine Instanziierung,
Registrierungsänderung oder globale Kamera-/Eingabeänderung.
[Aktivierung und Feldgrenzen](../testing/RUNTIME_INSPECTOR.md)

## Animation und Movement

Der Ausgangsbuild überträgt Bank-ID, Motion-ID und Namen, lässt jedoch den
nativen BankType weg. Der Renderer versucht Varianten auf seiner aktiven
Layer. Bei gleichem ID-Paar kann eine andere native Waffen-, Zustands- oder
Situationsvariante sichtbar werden. Ein erhaltener Clipname mit OLF oder
KFF allein beweist keinen Verletzungszustand.

Die TDB bestätigt MotionNodeCtrl.get_MotionBankType und eine typisierte
Motion.getMotionInfo-Abfrage mit MotionInfo.get_MotionName. Native
SurvivorMotionBankSetting berücksichtigt Condition, Vital, Situation,
Kostüm und Waffe. Daher werden native Bankidentität und exakter Clip
erhalten. Eine manuelle Zuordnung aller Verletzungsanimationen entfällt.

1. `44354c1` erhält den optionalen BankType durch Observer, Bridge und beide Empfänger.
2. Vor dem Umschalten wird der tatsächliche native Clipname geprüft und die
   beobachtete Variante bevorzugt. Eine unbestätigte Variante darf keinen
   bereits bestätigten Avatarclip ersetzen.
3. Alte Datenformate behalten einen überprüften Legacy-Pfad. Schnelle
   Wechsel, gleiches ID-Paar mit anderem Namen, fehlende Ressourcen und
   Nachrichtenreihenfolge besitzen Regressionen.
4. Den Eintritt in native Blends separat prüfen. Die aktuelle Phase darf
   beim Dominanzwechsel keine nachträgliche harte Framekorrektur erzeugen.

`cdcb9f9` verwendet `MotionInfo.get_MotionEndFrame` des
tatsächlich gewählten Empfängerclips. Eine Quelle mit 1100 Frames darf auf
einen verifizierten lokalen Alias mit 2560 Frames treffen. Der Startframe
wird deshalb normalisiert übertragen. Nur Schleifen werden am Zyklusende
auf null gewickelt. Bei fehlenden Metadaten oder einer Rücklesung, die den
ausgehenden und eingehenden Clip nicht unterscheiden kann, bleibt der
bisherige Abgleich erhalten. Ein abgelaufenes Blendfenster ist kein Beweis
für den tatsächlichen nativen Clipwechsel. Nach einer eindeutig bestätigten
Überblendung bleibt der normale Abgleich für einen späteren Neustart
desselben einmaligen Clips verfügbar.

Der konkrete Wechsel normal/verletzt innerhalb der Tankstelle braucht
zeitlich gepaarte Quellen für BankType, Clip, Layer, Condition und Vital.
Die bisherige Statuszeile bestätigt nur eine ausstehende Rücklesung.
Die unterschiedliche native Bedeutung von OLF und KFF wird deshalb nicht
als Verletzungsursache ausgegeben. Es wird kein Gesundheitswert verändert.

## World and Event Replication

Tür- und Objektmodule beobachten derzeit Zustände. Der Verbraucherpfad
enthält keine gemeinsame Freigabe vor dem Auslöser eines Storyevents.
Die alte Schranke an der bereits gestarteten Kameraperformance bleibt
ausgeschlossen. Die TDB bestätigt vorgelagerte Director-Order-Anfragen.
Ihre Rückgabe-, Wiederholungs- und Seiteneffektsemantik ist offen.

Der minimale Versuch umfasst genau den Tankstellen-Ladeneingang. Vor
einer aktiven Schranke ist nachzuweisen, welcher native Trigger die Order
erstellt und ob eine Ablehnung vor Seiteneffekten sicher erneut angefragt
wird. Der Start wird nach Sitzung, Versuch, Ort und Ereignis gebunden.
Kamera, laufende Cutscene und Ladebildschirm bleiben beim nativen Ablauf.

## Enemy and Combat Replication

Die vorhandene positive HP-Replikation und nichttödliche Trefferstrecke
gehören zum älteren Referenz-/Checkpoint-Pfad. Beim aktuellen lokalen
Neustart bleibt enemy_reference leer. Der vorhandene Combat-Transport
wird dort nicht gestartet. Die lokale Schutzprüfung lehnt einen solchen
alten Referenzwert ausdrücklich ab. Ein einfaches Aktivieren des alten
Writers würde die neue Bindung umgehen.

Der erste technische Schritt ist eine eigene aktuelle Weltbindung aus
derselben gemeinsamen Kampagnenfreigabe für die vorhandenen Beobachter
und den Transport. Erwartete Reihenfolge sind ein im Abschnitt stabil
zugeordnetes Gegnerpaar, Host-KI, nachgewiesene Unterdrückung der eigenen
Gastentscheidungen, native Positions-/Animationsübernahme und anschließend
Treffer, HP und tatsächlicher nativer Tod. set_ThinkEnable ist vorhanden.
Ob es laufende BT-Aktionen und Schaden vollständig unterbindet, bleibt E3.
Null HP allein ist kein bestätigter Tod.

`ebb73f1` ergänzt den vorhandenen Steam-Transport um das getrennte
Profil `native_local_enemy_observation_v1`. Der Worker startet erst nach der
gemeinsamen nativen Freigabe. Er prüft lokale Rolle, Lauf, Mitgliedschaft,
Freigabe, native Epoche, aktuelle Figur, Szene und Bereich vor und nach der
Erfassung. Die native Kampagnenrevision stammt aus der Steam-Mitgliedschaft,
nicht aus der Revision der Spielauswahl. Vor dem ersten Autosave ist eine
leere SaveGUID zulässig, ausschließlich in diesem lokalen Lesepfad. GameGUID
und Gegner-GUIDs bleiben gültig und nicht leer. Die vorhandenen gespeicherten
Referenzen behalten ihre strengere SaveGUID-Prüfung.

Der Kanal erhält keine Trefferdateien und keine Schadensfreigaben. Der lokale
Neustart aktiviert auch nicht mehr nebenher den alten Trefferbeobachter.
Vorhandene Legacy-Bindungen werden beim Wechsel einmalig bereinigt. Initiale,
laufende und abschließende Statusdateien entstehen innerhalb desselben
Combat-Locks. Ein alter Worker kann die Ausgabe des neuen Besitzers nicht
überschreiben. Ein Ausfall dieses optionalen Kanals entzieht keine gültige
Kampagnenfreigabe.

Der Host schreibt seine lokale Beobachtung, der Gast die mit seinen aktuellen
nativen Gegneridentitäten abgeglichene Hostbeobachtung nach
`reframework/data/re2_coop_local_enemy_observation.json`. `origin` unterscheidet
`local_host` und `received_host`. `native_authority=false` und `applied=false`
kennzeichnen den Stand ausdrücklich. `ba804fa` ergänzt die bestehende
authentifizierte Gastdiagnostik um eine bereinigte Zusammenfassung dieses
Status. Änderungen an Verfügbarkeit, Anzahl und Bereich erscheinen beim Host
als `ENEMY_OBSERVATION` in der gemeinsamen Zeitleiste. Native Identitäten,
Speicheradressen, Kontodaten und Dateipfade werden dabei nicht übertragen.
Der Kanal überträgt Identität, HP und
native Todesbeobachtungen. Er wendet keine Position, Animation, KI, HP oder
Todesaktion an und ist keine vollständig synchronisierte Gegnerwelt.

Die zusätzliche Host-Abfrage läuft beim Warten alle 250 ms, entsprechend dem
vorhandenen Transportintervall und dem 1-Hz-Gegnerpublisher. Der Legacy-Kampfpfad
behält 50 ms. Das verändert weder Netzempfang noch Verbindungsfristen und
verlängert keine Lease. Erfassung und Veröffentlichung prüfen weiterhin die
aktuellen nativen Belege. In E2 waren damit drei statt sechs Abfragen bei
sechs modellierten Leerlaufzeitpunkten über 500 ms erforderlich. Eine reale
Frametime- oder CPU-Messung für diesen Worker steht aus.

Ein weiterer Befund betrifft unveränderte Daten: `EnemyLiveFeed.poll` erhöhte
bei einem frischen gleichartigen Beleg den internen Sequenzzähler, ließ aber
Zeit und Sequenz des bereitgestellten Snapshots stehen. `6336ebf` erneuert
diesen Cache ausschließlich aus neu verifizierten nativen Proben. Der bisherige
Rückgabewert für unveränderten Inhalt bleibt `None`, zusätzliche Zustandsmeldungen
entstehen dadurch nicht. Wiederholtes Lesen derselben Probe verlängert keine
Gültigkeit.

Für die neue gemeinsame Diagnose sind Host- und Gastuhren getrennte Quellen.
Der Gast prüft die eigene Empfangszeit, die laufende Sitzung, den Versuch und
den echten `paired`-Freigabeübergang. Das Alter der Hostprobe bleibt
`source_age=unknown`. Der Host kann seine eigene Probe als frisch prüfen.
Gegenproben mit vier Sekunden Uhrabweichung in beide Richtungen verhindern
stumm verworfene Gastmeldungen. Die optionalen Dateileser öffnen jede Quelle
nur einmal und überspringen eine gesperrte Datei bis zum nächsten regulären
Diagnosetakt. Sie schlafen nicht im Bewegungs-Bridge-Thread. Quittungen,
Wiederholung und Duplikatschutz nutzen den vorhandenen gemeinsamen Logkanal.

## Equipment, Lighting and Audio

Die Diagnose des Ausgangsbuilds erreicht beim lokalen Taschenlampenobjekt
get_OnFlashLight=true, Draw=true und Enabled=true, jedoch Lumen=0.
Der alte Sender leitet daraus lit=false ab. `74e6f5d` bindet die
Aktivierungsentscheidung an den nachgewiesenen nativen Schalt-/Sichtbarkeitszustand.
Lumen bleibt ein eigener Helligkeitsmesswert. Der Empfänger übernimmt
Eigenschaften eines nachgewiesenen lokalen nativen Lichttemplates.
Die sichtbare Leuchtwirkung benötigt danach eine eigene Prüfung.

Waffenmodell und Eingabefelder sind bisher nur begrenzt integriert.
Die native Waffenzustandsfolge, Mündungs-/Nachladeeffekte und rückwirkungsfreie
Anwendung auf einem Partnercontroller sind offen. Der vorhandene passive
Audio-Observer beobachtet Wwise-Ereignisse. Die Consumerstrecke besitzt
bisher keine vollständige Replikation mit eigenem räumlichem Emitter und
native Lifecycle-Bereinigung. Native Ereignisse müssen pro Sitzung,
Versuch, Quelle und Sequenz genau einmal angewendet werden. Eine Kopie
des lokalen Audio-Listeners ist kein geeigneter Partneremitter.

## Umsetzung und Abnahme

Die ersten produktiven Reparaturen betreffen native Bankidentität und
Lichtaktivierung. Der lokale Welt-/Gegnerpfad erhält einen gesonderten
Bindungsentwurf und Regressionen am tatsächlichen neuen Spieleinstieg.
Native Instanziierung, KI-Umschaltung und Storytrigger brauchen vor einer
Consumerfreigabe isolierte Verhaltensbelege. Diese Evidenzgrenzen werden
im Paket ausdrücklich ausgewiesen.

Jede Reparatur erhält einen getrennten Commit, ihre ursprüngliche
Fehlerreproduktion, relevante bestehende Tests und ein unabhängiges Review.
Das aktuelle Paket bleibt als wiederherstellbarer Referenzstand erhalten.
Ein neuer Windowsbuild und Paketvergleich folgen erst nach dem Review.
Ein neuer Known-Good-Eintrag verlangt weiter die gemeinsame Zwei-PC-Abnahme.

Die gemeinsame Python-Suite bestand mit 583 Tests unter Python 3.12.14 und
prozesslokalem RemoteSigned. Alle 43 Lua-Testdateien bestanden unter Lua 5.4
über die vorhandene Lupa-Laufzeit. Nach Ergänzung der Pakethinweise bestanden
zusätzlich die zwölf Paket-/Inspector-Tests. Die unabhängige Schlussprüfung
umfasste 51 Python-Tests, drei Lua-Dateien sowie zwei zusätzliche Gegenproben
für mehrdeutige native Empfängerclips. Die endgültigen Paket- und Installations-
belege werden zusammen mit dem Archivhash in der Abnahme zu PR #183 geführt.
Diese Testzahlen belegen E2, kein natives Koop-Gameplay.

Die Folgeprüfung zu `c8ba958` bestand mit 593 Python-Tests und weiterhin
allen 43 Lua-Dateien. Zusätzlich wurden der unveränderte Quellen-Cache,
die getrennten PC-Uhren, Dateisperren, tatsächliche Freigabeübergänge und
Actor-Belegung vor der Reparatur durch scheiternde Gegenproben festgehalten.
`gpt-6.1-sol/medium` implementierte Gastdiagnostik und Cachekorrektur,
`gpt-6.2-astra/high` die native Besitzerprüfung. Das unabhängige Review durch
`gpt-6.2-sol/high` führte 114 Pythonfälle und die Inspectorprüfungen aus.
Eine zusätzliche Gegenprobe bestätigte 40 Prefab- plus 24 Kontexteinträge
innerhalb des gemeinsamen 64er-Limits. Der Spieltest ist weiterhin offen.

## Fehler beim ersten Paketvergleich und gezielte Lobbykorrektur

Der unveröffentlichte Zwischenkandidat `a88f4e8` bestand zunächst die
Quellsuite, scheiterte aber im entpackten Paket mit Python 3.13 an
`test_connected_bridges_stage_new_game_without_a_save_profile`. Der Host
meldete `bridge_io_error` vor `prepared_start`. Diese erste Störung enthielt
keine Exception-Detailspur und bleibt in ihrer konkreten Fehlernummer offen.
Das Paket wurde daraufhin weder ausgegeben noch installiert.

Die anschließende Gegenprobe fand Dateikollisionen auch im bisherigen
`c8ba958`. Ein tatsächlich offenes Windows-Lesehandle ohne Delete-Sharing
auf der Host-Lobbydatei reproduzierte in beiden Ständen denselben Abbruch.
Der atomare `os.replace` scheiterte mit Winerror 5 in `LobbyFiles.publish`.
Ein Fehler der Statusveröffentlichung gelangte in den allgemeinen
Bridge-I/O-Disconnect und setzte die Bereitschaft trotz intaktem simulierten
Transport zurück. Die bestehenden fünf Dateiversuche blieben erfolglos.
Diese konkrete Ursache ist reproduziert; die uninstrumentierte Erststörung
wird dadurch nicht nachträglich als eindeutig zugeordnet ausgegeben.

`f57c4a6` trennt diesen eng begrenzten Veröffentlichungsfehler vom
Verbindungszustand. Unter bereits bestätigter unveränderter Bindung bleibt
der letzte erfolgreich geschriebene Status erhalten. Ein neuer Start wird
erst mit tatsächlicher Veröffentlichung sichtbar. Der nächste reguläre
Takt versucht den aktuellen Zustand erneut. Fristen und Retrybudgets werden
nicht erhöht. Ein Ausfall erzeugt einmalig eine bereinigte Diagnose.

Die Schnittstelle `LobbyFiles.publish(..., defer_snapshot_errors=False)`
bleibt standardmäßig strikt. Nur normale Aktualisierungen im vorhandenen
Bridge-Loop setzen die Option. Bootstrap, Veröffentlichung der neuen
Transport-Epoche, Widerruf, bereits veröffentlichte Startrechte, Bindungs-
und Rollenwechsel sowie Checkpoint-Freigaben behalten ihre Fehlerbehandlung.
Ein bereits vorbereiteter nativer Start kann nach Entfernen von
`prepared_start` noch den passenden `starting`-Zustand auswerten. Deshalb
bleibt auch dessen Abbruch oder Änderung strikt. Ein gesperrtes altes
Dokument kann nicht augenblicklich physisch entzogen werden; seine bisherige
Lease wird nicht verlängert.

Der persistierte Windows-Regressionstest
`test_first_host_start_survives_a_locked_lobby_status_file` verwendet das
echte Lesehandle und die ursprüngliche Zehn-Sekunden-Grenze. Er scheiterte
gegen den alten entpackten Code und bestand gegen den reparierten Code
mit derselben eingebetteten Python-3.13-Laufzeit. Nach Schließen des Handles
wird derselbe Versuch veröffentlicht, beide simulierten Peers melden keinen
Verbindungsverlust. Dies ist E2 mit simuliertem Steam und RE2.

Die erneute Quellsuite bestand mit 602 Fällen vor Ergänzung dieses letzten
Windows-Integrationstests. Anschließend bestanden alle 23 Lobby-/lokalen
Startfälle einschließlich des neuen Tests. Der unabhängige Review der
nativen Zulassungsgrenzen erfolgte mit `gpt-6.2-astra/high`, die Windows-
Differenzprüfung mit `gpt-6.2-sol/high`, die Implementierung mit
`gpt-6.1-sol/medium`. Ein längerer Dateiausfall kann weiter zu häufigeren
identischen Lobbyübertragungen führen. Echte Spiel- und Zwei-PC-Tests stehen aus.

## Nächster nativer Validierungspunkt

Alle neuen Verhaltensänderungen sind zunächst E2. In diesem Arbeitslauf
wurde RE2 weder gestartet noch bedient. Bestehende Spielstände wurden nicht
geändert. Das neue Paket ist kein Nachweis für eine vollständige native
zweite Spielerinstanz oder eine gemeinsam autorisierte Spielwelt.

Für den nächsten isolierten Versuch verwenden beide PCs dasselbe Paket und
dieselbe Geschichte. Der synchronisierte Skip bleibt zunächst ausgeschaltet.
Nach dem vollständig angesehenen Intro führen Host und Gast draußen und
im Laden dieselbe Folge aus: stehen, gehen, laufen, anhalten, zielen und
wieder gehen. Jede sichtbare Abweichung mit Rolle und Uhrzeit festhalten.
Die optionale Sonde liefert Vital, FSM und Clipidentität passend dazu. Native
Player-/Npc-Zuordnung vor und nach der Eingangsszene vergleichen.

Die Lampe getrennt auf beiden PCs prüfen: eigenes Licht schalten und bewegen,
danach Partnerlampe beobachten. Modell, Aktivierung, Richtung und tatsächlicher
Lichtkegel sind vier getrennte Ergebnisse. Aus `lit=true` folgt keine bestätigte
Beleuchtung. Fehlende Assets oder APIs dürfen die Partnerfigur nicht entfernen.

Die Gegnerprüfung beginnt mit genau einem natürlichen Gegner im Laden.
Identität und Bereich auf beiden PCs zuordnen, ohne HP oder KI zu verändern.
Erst nach dieser Zuordnung folgt ein isolierter nativer Versuch für
ThinkEnable und laufende BehaviorTree-Aktionen. Eine gemeinsame HP-Zahl ohne
übereinstimmendes Verhalten ist keine erfolgreiche Gegnerreplikation.

Anschließend ist die native Director-Order am Ladeneingang passiv zu erfassen.
Erst wenn Ablehnung und erneute Anfrage vor sämtlichen Storyseiteneffekten
belegt sind, darf die gemeinsame Freigabe dort aktiv werden. Eine Sperre in
bereits laufender Kamera, Cutscene oder Ladeszene bleibt ausgeschlossen.

| Funktion | Aktueller Nachweis | Noch erforderliche Bestätigung |
|---|---|---|
| BankType und verifizierte native Clipauswahl | E2 | E3/E4, Wechsel im Tankstellenladen ohne falsche Zustandsanimation |
| Nativer Blend und Phasenübergang | E2 für eindeutig unterscheidbare Clips; mehrdeutige Rücklesung behält bisherigen Abgleich | Sichtbare Glätte und native Dominanz auf beiden PCs |
| Taschenlampen-Aktivierung | E2 | E3/E4 für tatsächlichen Lichtkegel und Richtung |
| Native Register-/Vital-/FSM-Sonde | E2 | E3 mit realen Player-/Actor-Komponenten |
| Tatsächlicher Actor-Slot und aktive/Stash-/Speicherkontexte | E2, passiv und begrenzt | E3 am natürlichen Storyactor; kein Nachweis sicherer zusätzlicher Instanziierung |
| Lokale Gegnerbeobachtung und Steam-Kanal | E2, getrenntes Leseprofil | E3/E4 für natürliche Gegneridentitäten und Bereichswechsel; keine native Anwendung |
| Automatische Gastzusammenfassung beim Host | E2, einschließlich Uhrabweichung, Dateisperre und Log-Quittierung | E3/E4 in der gemeinsamen Zeitleiste des neuen Pakets |
| Eigener nativer Gastcontroller bei Neues Spiel | E2 für den neuen rollen- und titelgebundenen Einstieg; historische isolierte Auswahlprobe E3 | E3/E4 des neuen Pakets für beide Geschichten, eigene Eingabe/Kamera und Szenenwechsel |
| Zusätzlicher vollständiger nativer Remote-Controller auf demselben PC | E0, Kandidatenschnittstellen E1 | Isolierte Besitzer-, Kamera-, Eingabe- und Lifecycle-Probe |
| Gemeinsame Gegner-KI, Position, Treffer und Tod | E0 im nativen lokalen Neustart | Native Gastautorität sicher abgeben und Hostzustand anwenden |
| Storyfreigabe vor nativem Ereignis | E0, Director-Schnittstellen E1 | Sicherer Retry ohne vorgezogene Seiteneffekte |
| Native Waffenaktionen, räumliches Audio, Türanwendung | Teilweise Modelle/Beobachter; vollständige Anwendung E0 | Exakte native Ereignisse und Besitzer, Duplikatschutz, E3/E4 |

## Eigener nativer Controller auf dem Gast-PC

Der nächste produktive Eingriff verwendet den bereits vorhandenen
`new_game.lua`-Treiber. Dessen bisheriger Produktpfad legte Geschichte und
Schwierigkeit fest, wählte für den Gast aber keine Gegenfigur. Der neue Pfad
setzt nach `setupNewGame` und den nativen Menüschließanfragen einmalig
`MainFlowManager.set_LoadSurvivorType`: Leon A bekommt beim Gast Survivor1
(Claire, PlayerType1000), Claire A Survivor0 (Leon, PlayerType0). Nur eine
bestätigte lokale Gastrolle darf dies auslösen. Die Hostgeschichte und
Schwierigkeit bleiben unverändert. Es werden keine Player-Prefabs dupliziert
und keine Kamera-, Eingabe-, Physik- oder Inventarcontroller ersetzt.

Die Signaturen aller sechs zusätzlichen Methoden und beide Enumabbildungen
wurden direkt in der installierten TDB70 gelesen. Vor der Mutation und vor
FINALIZE müssen dieselbe Titelinstanz und ihr vorheriger Zustand bestehen.
Ein Abbruch vor der Übergabe an RE2 stellt die eigene Auswahl zurück, falls
dieser Titel noch dem Versuch gehört. Ein Setter, der erst schreibt und dann
wirft, wird anhand seiner tatsächlichen Rücklesung behandelt.

Native PlayerCondition, registrierter PlayerType, OwnType und vorhandener
PlayerController werden erst bei der bisherigen vollständigen Weltbeobachtung
im nativen Starthalt geprüft. Jede Weltbeobachtung, auch unmittelbar vor
der Freigabe, prüft diese Zuordnung frisch. Es gibt keine neuen Controller-
Getter im Ladecallback. Fehlende oder vorübergehend falsche Werte liefern
keinen Weltbeleg; die bestehende Startfrist bleibt maßgeblich. Zwei Abfragen
im selben nativen Takt sind keine zwei unabhängig bestätigten Fehler. Ein
zunächst vorgeschlagener Zweifachzähler scheiterte an dieser Regression und
wurde vor dem Testpaket vollständig entfernt. Keine neue Wartefrist oder
erzwungene native Erfolgsbestätigung wurde hinzugefügt.

Vorhandene isolierte Primärläufe `consumer-lobby-832f30007be8455385a91e8305bdf81e`
und `consumer-lobby-5c03f59bda72497ab31a81b19f412fc2` belegen die jeweilige
native Gegenfigur mit tatsächlichem Controller und kontrollierter Bewegung
in beiden Geschichten. Diese E3-Belege gehören zum damaligen Auswahlversuch.
Frühere integrierte Kandidaten blieben auch in UpdateBehavior stehen; deren
Ursache ist nicht abschließend zugeordnet. Der neue Einstieg ist daher E2
und kein nachträglicher E3-/E4-Erfolg.

Die unabhängige Anschlussprüfung bestätigt: Der vorhandene Beobachter liest
den tatsächlichen Body und Clip, während die Kampagnenadresse die Geschichte
des Hosts behält. Ein zusätzlicher Test führt beide Geschichten mit beiden
Rollen durch und prüft Bewegung, Animationsphase sowie Widerruf. Der native
Inventarcodec behält die lokale Survivorbindung. Er ersetzt keine fremden
Spielstände und lädt kein lebendes Inventar neu.

Offen bleiben echte Gegenfigur-Motion-Banks in der Partnerdarstellung,
Waffenmodelle außer der VP70 und die erste Ausrüstungsübernahme bei
unterschiedlichem nativen Slotlayout. Dazu kommen die getrennten nativen
Gegner-, Kampf- und Interaktionspfade. Dieser Eingriff erklärt diese Bereiche
nicht als fertig. Der Fortsetzen-/Checkpoint-Pfad von PR #190/#182 wird nicht
verändert. [Konkrete native und Zwei-PC-Abnahme](../testing/NATIVE_GUEST_CONTROLLER.md).

Die Implementierung und die Prüfung der historischen nativen Belege erfolgten
mit `gpt-6.2-astra/high`. `gpt-6.1-sol/medium` prüfte vorhandene Gameplay-
Anschlüsse lesend. Das unabhängige Review durch `gpt-6.2-sol/high` identifizierte
die Titel-Revalidierung, veraltete Controllerbelege und den Same-Tick-Zähler;
die endgültige Fassung enthält für das E2-Testpaket keinen verbleibenden
blockierenden Codebefund. Neue RE2- und Zwei-PC-Läufe stehen aus.

Die vollständige Quellsuite bestand mit 603 Python-Fällen und 43 Lua-Dateien.
Diese Ergebnisse sind automatisierte Prüfungen, keine neue native Abnahme.

## Native Laufbanken des Partners

Der folgende Änderungssatz baut auf `1f901b0` auf. Er repariert den echten
Animationspfad der bestehenden Partnerdarstellung. Eine zusätzliche native
Gameplay-Figur mit eigenem Controller und Kollision ist damit ausdrücklich
noch nicht implementiert. Der Nutzer hat erneut bestätigt, dass in diesem
Arbeitslauf kein Spiel gestartet werden soll. Computer Use bleibt aus.

### Belegte Implementierungsfehler

Die bisherige Kopie dynamischer Bewegungsbanken behielt nur MotionBank und
MotionList. Acht tatsächlich vorhandene Einstellungen aus
`via.motion.DynamicMotionBankBase` gingen verloren: Priority, Order, BankID,
BankType, BankTypeMaskBit und die zugehörigen drei Override-Schalter.
Die rote Regression reproduzierte zuerst eine verlorene Priority. Die
Korrektur liest sämtliche Einstellungen mit ihren tatsächlichen TDB70-Typen,
schreibt sie in einen eigenen referenzgehaltenen Wrapper und prüft die
Rücklesung. Die lokale Spielerbank wird nicht verändert. Dies ist ein
belegter Codefehler, kein abschließender Ursachenbeleg für alle gemeldeten
Ruckler im Zwei-PC-Spiel.

Zusätzlich enthielt die Partner-Motion ausschließlich Kopien lokaler Banken.
Ein fehlender Claire-Clip konnte dadurch beim Leon-Empfänger nicht aus
seiner tatsächlichen Quelle geladen werden. Die neue optionale Angabe
`motion.list` stammt ausschließlich aus der passenden aktiven nativen
MotionBank und deren TargetMotionList-Holder. Bank-ID, Bank-Typ und Clipname
müssen passen; mehrere unterschiedliche passende Ressourcen bleiben
unbekannt. Es werden keine Ressourcenpfade geraten.

### Sender, Transport und native Anwendung

Der Sender liest höchstens 64 aktive Banken. Positive Cachetreffer mit genau
einem Slot werden am tatsächlichen Objekt und Ressourcenpfad erneut geprüft.
Bei mehreren Slots wird die Eindeutigkeit erneut begrenzt untersucht, weil
ein zweiter Slot ohne Änderung der Anzahl denselben Schlüssel erhalten kann.
Fehlende Information kann im Ein-Slot-Fall bis zur nächsten Metadatenprüfung
unbekannt bleiben; sie wird nicht als Ressource bestätigt. Nach eigener
Bankmutation invalidiert der Empfänger seinen Beobachtungscache.

Der bestehende authentifizierte Posenkanal überträgt `motion.list`
unverändert. Erlaubt sind höchstens 240 ASCII-Zeichen mit kanonischen
`sectionroot/animation/player/pl00/`, `pl10/` oder `common/`-Pfaden und
`.motlist`-Endung. Das Feld benötigt einen gültigen BankType. Absolute Pfade,
Versionssuffixe, Traversal, Backslashes und fremde Dateitypen sind ungültig.
Der tatsächliche Lua-Verbraucher reicht das Feld weiter und berücksichtigt
Ressourcenwechsel auch bei unverändertem Clip. Die Regression fand einen
zunächst noch fehlenden Weitergabeschritt vor dem Avatar und scheiterte dort
vor der Korrektur.

Der Empfänger prüft zusätzlich die zur Rollenfigur passende Quelle. Eine
neue Liste wird ausschließlich in die eigene visuelle Motion provisorisch
angehängt. Native Holder-, Property-, Slot- und Anzahlrücklesung müssen
stimmen. Höchstens acht Ressourcenversuche und insgesamt 64 dynamische Slots
sind zulässig. Fremd veränderte Slots werden nicht überschrieben. Ein nicht
sicher rücknehmbarer Fehler beendet weitere Schreibzugriffe und entfernt
ausschließlich den eigenen Avatar.

Erst der exakte typisierte Clip, der tatsächlich gespielte Node samt
BankType, die Phasenrücklesung und ein frischer eindeutiger nativer
Ressourcenbeleg erlauben die Bestätigung. Dies gilt auch für Folgeclips einer
bereits bestätigten Liste. Eine gleichnamige Default- oder andere Bank ist
kein Ersatzbeleg. UInt32 `0xffffffff` bleibt bei typisierten Abfragen von
der bisherigen Default-Abfrage unterscheidbar.

Bei falscher Ressource, Quellenwechsel oder Ablauf des bereits vorhandenen
Avatar-Bereitschaftsfensters wird die provisorische Bank zurückgenommen.
Es gibt keine neue Sitzungs- oder Controllerfrist. Die zuletzt bestätigte
Animation wird, soweit nativ rücklesbar, weiterverwendet. Eine andere Liste
für dieselbe bereits bestätigte Bank-ID/Typ-Kombination wird vor Mutation
abgelehnt. Dieser konservative Konfliktfall ist offen, bis reale
Ressourcenfolgen eine sichere Ersetzungsregel belegen. Er wird nicht als
erfolgreich synchronisierte neue Liste ausgegeben.

### Evidenz und offene native Instanz

Quellsuite: 608 Python-Tests und 44 Lua-Dateien erfolgreich. Der erste
Python-Gesamtlauf eines Subagents hatte zwei Fehler durch die deaktivierte
PowerShell-Skriptausführung. Derselbe Lauf bestand mit der bereits
verwendeten prozesslokalen RemoteSigned-Einstellung; kein Test und kein
Speicherschutz wurden abgeschwächt. Die Simulationen erfassen beide
Geschichten und Rollen, falsche Namen/Pfade/Typen, Same-Tick-Ressourcenwechsel,
partielle Setterfehler, Rollback, A→B→A-Konflikte und den tatsächlichen
Lua-Verbraucher. Testressourcenpfade sind ausdrücklich synthetisch.

Die Code- und TDB-Prüfung liefert E1/E2. Konkrete installierte Listen,
sichtbare Laufglätte, native Übergänge und die Zwei-PC-Darstellung des neuen
Builds benötigen E3/E4. Keine FPS-Verbesserung oder vollständige native
Partnerfigur wird aus diesen Tests abgeleitet.

Die parallele native Untersuchung fand in den geprüften Prefab-Overloads
keine Möglichkeit, eine Figur vor Awake pro Instanz von der Survivor-
Registrierung auszunehmen. ActorContextData enthält Controller-Schalter,
aber keinen privaten Registrierungsmodus. Der Actor-Controller ist ein
Timeline-Controller. Die untersuchte EMV-Referenz deaktiviert den RE2-
Player-Spawn wegen der möglichen Entfernung der Hauptfigur. Generische
Puppet-Typen mit eigener Engine-Netzautorität sind kein belegter Anschluss
an den Steam-Paketpfad der Mod. Diese Befunde erklären die offene
Implementierungsgrenze; sie beweisen nicht, dass RE2 grundsätzlich keinen
zweiten Actor unterstützen kann.

Vor einer aktiven Zusatzinstanz braucht der nächste isolierte E3-Versuch
die objektgenaue natürliche Awake-/Registrierungs-/Kontext-/Abbaufolge und
getrennte Player-, Pad- und Kamera-Belege. Eine sicher zugewiesene eigene
Factory oder ein separat geprüfter Prefab ohne globale Registrierung bleibt
der anschließende Implementierungspunkt. Ein Standby-Handle oder eine
weitere reine Meshfigur wird nicht als fertiger nativer Gastcontroller
ausgegeben. Fortsetzen und PR #190/#182 wurden nicht geändert; der zuletzt
geprüfte #190-Kopf ist `db9e0bf`.

Modellaufteilung: `gpt-6.2-astra/high` für die native Ursachenanalyse,
Bankkopien und unabhängige Gegenproben, `gpt-6.1-sol/medium` für den
Python-Vertrag, `gpt-6.2-sol/high` für die unabhängigen Transaktionsprüfungen
und deren gezielte Korrektur. Der Koordinator verband Quelle, tatsächlichen
Lua-Verbraucher und Avatar und prüfte den Gesamtpfad.

## Korrektur: Unsichtbarkeit im realen Lauf von 4621320

Die aus dem bereits laufenden Spiel passiv gelesenen Host-/Gastdaten zeigten
denselben Startversuch und nativen Bereich (Leon A, Karte 347, Bereich 0)
sowie eine bestätigte gemeinsame Freigabe. Der Partner war nur etwa 2,7 Meter
entfernt. Gleichzeitig wiederholte der Renderer `motion_list_unavailable`
und baute die unsichtbare Figur nach seinem bisherigen Startfenster neu auf.
Diese Beobachtung belegt den Renderblocker; gleiche Bereichsnummern beweisen
keine vollständige Gleichheit sämtlicher Story- und Weltflags.

Die unabhängige Untersuchung der tatsächlich installierten EXE bestätigte
einen Fehler im neuen Listenimport: `DynamicMotionBank.get_MotionList`
erzeugt bei erfolgreicher Rückgabe ein neues verwaltetes Holder-Objekt für
die gespeicherte Ressource. Der vorherige Adressvergleich mit dem ursprünglich
übergebenen Holder muss deshalb scheitern. Die Holder sind Referenztypen;
die zuerst erwogene Value-Type-Erklärung war falsch. Ihr nativer
Gleichheitsvergleich verwendet den Ressourcenpfad. Der DynamicMotionBank-
Slot selbst liefert hingegen den gespeicherten Bankzeiger zurück.

Die Korrektur vergleicht die tatsächlichen kanonischen Ressourcenpfade des
erzeugten und des gespeicherten Holders mit der angeforderten Liste. Eine
andere Ressource bleibt ungültig. Instanzbesitz des Bankslots, typisierte
Konfiguration, Rollback sowie Clip-/Node-/Phasen-/Ressourcenprüfung vor
Wiedergabebestätigung bleiben erhalten. Die Regression scheiterte mit dem
unveränderten `4621320` und besteht mit der Korrektur.

Dies war eine Regression des vorherigen Änderungssatzes. Sie wurde nicht
durch einen fremden Spielzustand oder fehlende Gastdateien erklärt. Der
[maschinenlesbare Nachweis](../../validation/native-motion-holder-readback-2026-11-29.json)
enthält EXE-Hash, relevante native RVAs und die Evidenzgrenzen. Fix E2;
Sichtbarkeit des neuen Pakets in RE2 und auf zwei PCs bleibt offen. Der Agent
hat RE2 weder gestartet noch bedient oder laufende Moddateien ersetzt.

## Eigene native Kapsel ohne Survivor-Registrierung

Der nächste unabhängige Controllerbaustein ist implementiert: Ein eigener
`via.physics.CharacterController` kann an das frisch erzeugte Objekt der
expliziten Solo-Vorschau angehängt werden. Die Factory stellt ihren eigenen
Root nur im Previewmodus bereit. Der normale Kampagnenrenderer liefert
über diese Schnittstelle keinen Root. Aktivierung erfordert zusätzlich
eine lokale strikte Opt-in-Datei und die bestehende F5-/Solo-Freigabe.
Das neue Paket enthält keine solche Konfigurationsdatei.

Der Adapter liest Geometrie und Kollisionsfilter des nativen Originalplayers,
erzeugt eigene Instanzen und prüft 40 tatsächliche TDB70-Signaturen vor
Allokation. Quelle und eigener Besitzer müssen während Einrichtung,
Beobachtung und Abbau eindeutig getrennt bleiben. Unsichere Teilanlagen
fordern ausschließlich die Zerstörung des eigenen Vorschauroots an.
Der unabhängige Review fand eine zunächst fälschlich bestätigte Bereinigung
bei verlorener Komponentenidentität. Die rote Regression und Gegenproben
zu unbekannter Gültigkeit, Exceptions und spätem Szenenwechsel sichern
diesen Rückweg jetzt ab.

Das liefert E1/E2 für eine eigene native Komponente und ihren Lifecycle.
Es bestätigt keine aktive Kampagnenkollision oder vollständige Partner-
Steuerung. Native Kontakte und fortgeschrittene Physicsframes werden getrennt
vom tatsächlichen Stoppen vor einer Wand ausgewiesen. Der bestehende
Preview-Transformpfad bleibt erhalten; ein unabhängiger nativer
Bewegungsmotor ist noch nicht belegt. Die normale Koop-Partnermotion und
ihre Freigaben wurden durch diesen Opt-in-Baustein nicht umgeschaltet.

[Probevertrag und konkreter E3-Test](../testing/NATIVE_COLLISION_PREVIEW.md).
Implementierung und native ABI-Prüfung: `gpt-6.2-astra/high`.
Unabhängige Fehlergegenproben: `gpt-6.2-sol/high`. Vorschauintegration und
späte Scope-Prüfung: Koordinator. Kein Spiel wurde durch einen Agenten
gestartet und keine neue physische Instanz im laufenden Spiel angelegt.

### 30. November 2026: nativer Alias blockiert den Motionlisten-Import

Im später ausdrücklich erlaubten isolierten Versuch liefen zwei echte
RE2-Prozesse auf einem PC. Eine übertragene Leon-Figur war im zweiten
Prozess sichtbar. Beim anschließenden Leon/Claire-Vergleich scheiterte der
Import auf beiden Empfängern an `new_bank.validate_Priority`: erwartet
`1001`, tatsächlich `2`. Beide Prozesse waren in map347/area0; die beiden
nativen Geschichten hatten unterschiedliche Szenariowerte. Der private
Diagnosekanal prüfte gezielt denselben Renderer und erteilte keine
Steam- oder Kampagnenfreigabe.

Der Abgleich beider lokalen EXE-Versionen bestätigt, dass
`via.motion.DynamicMotionBankBase.Priority` und `Order` dasselbe
`System.Int32`-Feld adressieren. Beide Getter registrieren Wrapper-RVA
`0x64CD20`, beide Setter `0x6585A0`. Die Getter-Implementierung bei
`0x52610` liest `[rdx+0x10]`; die Setter-Implementierung bei `0x53670`
schreibt dort unmittelbar den Parameter. Der Loader schrieb erst die
Priorität `1001` und anschließend über deren Alias den Arrayindex `2`.
Die folgende Rückleseprüfung verwarf deshalb die neue Bank vor dem Anhängen.

Der gezielte Fix schreibt und prüft nur `Priority`. Der Slotindex bleibt
unverändert im separaten `setDynamicMotionBank(index, bank)`-Pfad.
Die Regression bildet den gemeinsamen nativen Speicher ab und scheiterte
vor der Änderung mit genau dem beobachteten Fehler. Sie erhält Prüfungen
für Ressourcenidentität, vorhandene Slots, Rückbau, Int32-Grenzen und
ausbleibende Schreibzugriffe auf den lokalen Spieler.

Im nativen Gegenlauf erreichte der Import danach `motion_list_pending`.
Die folgende Clipauswahl meldete jedoch `motion_list_clip_mismatch`.
Damit ist der Aliasfehler behoben, die Unsichtbarkeit im Leon/Claire-Fall
noch nicht vollständig behoben. Die korrekte Auswahlreihenfolge der
importierten Bank ist der nächste isolierte Prüfschritt. Keine Aussage
über Laufanimationen, Kollision, regulären Steam-Koop oder E4 folgt aus
diesem Diagnoseversuch.

EXE-SHA-256 für den statischen Vergleich:
`6caaa815bf9e95f8a841bc81fdf29fec55e836c87bab8a76d55c69bef9ada941`
und `6dc1a5eb0eaead5a807a7f34b1f5316e13f3a3645d4d2c9c71ed70943a8a8160`.
Implementierung und Regression: `gpt-6.1-sol/medium`;
unabhängiger nativer Abgleich und Review: `gpt-6.2-astra/high`;
Runtime-Bedienung und Sichtprüfung: Koordinator. Die zusätzlichen
Messskripte bleiben außerhalb des Verbraucherpakets.

### Getrennte lokale Motion-IDs bei konkurrierenden Charakterlisten

Die nächste native Beobachtung zeigte auf beiden Empfängern verschiedene
Leon-/Claire-Ressourcen unter derselben Bank-ID `1000`, Typ `0`. Eine andere
Priorität allein beseitigte diese Mehrdeutigkeit nicht. Die bestehende
Ressourcenprüfung verweigerte deshalb zu Recht einen eindeutigen Nachweis.
Ein privater, auf den tatsächlichen Idle-Clip begrenzter Versuch mit einer
separaten lokalen Bank-ID zeigte anschließend Claire im Leon-Prozess und
Leon im Claire-Prozess. Das ist ein Sichtnachweis für diesen isolierten
Rendererbaustein in zwei echten Prozessen auf einem PC, kein Steam- oder
Zwei-PC-Abnahmelauf und kein Beleg für Laufanimationen oder Kollision.

Der allgemeine Kandidat übernimmt die Trennung im bestehenden Loader:
Nur bei einer tatsächlich konkurrierenden Ressourcenliste erhält der Clip
eine freie lokale ID. Vor dem Anhängen müssen die aktiven Banken die ID
freigeben und die typisierte native Suche für genau Typ und Clip ausdrücklich
`false` liefern. Quellpose und Netzwerkdaten behalten ihre ursprüngliche
Identität. Ressourcen-, Clip-, Node- und Phasenprüfungen bleiben erhalten.
Beim Rückbau bleibt eine ID reserviert, bis sie sowohl aus den aktiven
Banken als auch aus der typisierten Suche verschwunden ist.

Ein voller Cache darf einen weiteren Clip zunächst nur provisorisch prüfen.
Fehlt dessen Ressource oder stimmt der Clip nicht, bleibt die bisherige
verifizierte Figur bestehen. Erst nach vollständiger Bestätigung wird die
eigene Figur neu aufgebaut; der vorherige Root, seine Anbauteile und die
Ressourcenreferenzen bleiben bis zur bestätigten nativen Entfernung gehalten.
Das gilt auch für Körperwechsel und den normalen Preview-Stopp. Bereits
ungültige Roots erhalten keine Zeichen-, Transform- oder Destroy-Aufrufe.

Der allgemeine Mapper ist automatisiert geprüft (E2). Im anschließenden
180-Sekunden-Lauf bestätigten beide echten RE2-Prozesse die fremde Idle-Liste
auf lokalem Alias `0x70000000`, Node-ID `160`, korrekten Namen und fortlaufende
Frames. Dieser native Teilnachweis gehört zum allgemeinen Mapper. Die
Spielfiguren blieben an ihren tatsächlichen Positionen; der Lauf bestätigt
keine Sichtbarkeit im Kameraausschnitt oder Laufanimation. Beide Prozesse
liefen auf einem PC über den privaten Diagnosekanal, ohne Steam-Lobbyfreigabe.
Vollständige Sicht-, Geh-/Lauf- und Zwei-PC-Abnahme bleiben separat offen.
Implementierung und kritische Rückbauanalyse:
`gpt-6.2-astra/high`. Unabhängige Gegenproben und Lifetime-Review:
`gpt-6.2-sol/high`. Isolierte Laufzeitversuche und Integration: Koordinator.
