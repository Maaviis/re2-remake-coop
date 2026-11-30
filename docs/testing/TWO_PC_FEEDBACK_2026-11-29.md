# Reparaturplan zum Zwei-PC-Feedback vom 29. November 2026

Ausgangsbuild ist `ee6d73452f0bc7f6bf1e169d2ea7c2914dd75d98` aus PR #183.
Das unveränderte Mod-ZIP hat SHA-256
`aaa88ce068f03ac927aee84aec415858624b8ab7057672f9b43051f27a5490fc`.
Das Paket mit lokalem REFramework hat SHA-256
`1067ae1d76c4e8b0550c1812f6154c461b13ab9e111dd1d741a6f9caf50f39fe`.
Beide Archive bleiben für die Wiederherstellung erhalten. Das neue Feedback
bestätigt Verbesserungen an Animation und Taschenlampenmodell. Es meldet
weiter ausbleibenden Gast-Skip, verzögerte Bewegung, Clipwechsel mit Fehlern,
fehlende Blickrichtung und Lichtkegel sowie zeitweise unsichtbare Figuren.
Die vollständige Spielbarkeit dieses Referenzstands ist offen.

## Verfahren und Modellverteilung

Systematic-debugging dient der Ursachenprüfung. Writing-plans hält die
Reparaturschritte fest. Test-driven-development verlangt ein scheiterndes
Gegenbeispiel vor jedem Runtimefix. Die konkreten Änderungen folgen dem
bestehenden Lua-, Python- und nativen Steam-Pfad.

Der Koordinator bearbeitet Avatarzustand und Lua-Abtastung. Ein nativer
Codex-Subagent mit `gpt-6.2-astra`, `high`, untersucht den Host-Skip.
`gpt-6.1-sol`, `high`, untersucht die gesamte Bewegungspipeline und den
nativen Empfangstakt. `gpt-6.2-sol`, `high`, prüft unabhängig Lebenszyklus,
Blickrichtung und Taschenlampenkomponenten. Die Schreibbereiche sind
abgestimmt. Kritische Änderungen erhalten eine zusätzliche unabhängige
Prüfung vor der Paketfreigabe.

## P0 – Host-Skip

Der Verbraucherpfad beobachtet im Ausgangsbuild kein bestätigtes Host-Ende
für eine Übertragung. Die experimentelle Szenensteuerung ist ausgeschaltet.
Der lokale Steam-Start verwendet keinen aktiven Szenen-Synchronisierer.

- [x] Den Weg von nativer Hostanforderung bis Engine-Ende passiv beobachten.
- [x] Ein bestätigtes Ende je Kampagnenversuch, Szene und Vorkommen übertragen.
- [x] Gastzustellung technisch quittieren und Wiederholungen idempotent behandeln.
- [x] Frühe, verspätete, doppelte und aufeinanderfolgende Ereignisse testen.
- [x] Native Start-, Kamera- und Movieabläufe sowie natürliche Enden durchlassen.
- [x] Den experimentellen Pfad bis zur nativen Abnahme explizit schaltbar halten.

## P1 – Avatar und Animation

Das Hostprotokoll enthält Wechsel von `clip_blending` nach
`clip_readback_pending`. Im Quellcode führt eine vorübergehend unbestätigte
Animation zu `DrawSelf(false)` für Körper, Kopf und Haare und entfernt
angehängte Ausrüstung. Eine fehlende Clipbeobachtung kann den Avatar löschen.
Die konkrete Vorwärtsanimation als erster Auslöser ist offen.

- [x] Schnelle Clipwechsel, vorübergehend fehlende Motion und alte Sequenzen reproduzieren.
- [x] Sichtbarkeit eines bereits bestätigten Modells durch reguläre Clipwechsel erhalten.
- [x] Alte Sequenzen vor Änderungen von Animation und Ausrüstung abweisen.
- [x] Nur bestätigte Engine-Blending-Schnittstellen weiterverwenden.
- [x] Fehlende erste Assets, echte Szenenwechsel und Freigabeverlust weiter sicher behandeln.
- [x] Lua-Regression einschließlich Kopf, Ausrüstung, Rollen und Bereinigung ausführen.

## P1 – Bewegung und Messung

Beobachter und Renderer prüfen im Ausgangsbuild jeden sechsten Behaviorframe.
Der native Steam-Empfang wird zusätzlich durch den 100-ms-Lobbytakt bedient.
Diese Takte und die Interpolation sind getrennte Verzögerungsquellen.
Eine gemessene Zwei-PC-End-to-End-Latenz liegt bislang nicht vor.

- [x] Abtastung, Codec, Bridge, Transportqueue, Empfang und Darstellung einzeln messen.
- [x] Reale Steuerereignisse in ihrem geordneten Hash-Verlauf erhalten.
- [x] Den bereits gebundenen Peer im vorhandenen Transportcallback empfangen.
- [x] Frameratenabhängigkeit mit reproduzierbaren 30-/60-/120-FPS-Modellen prüfen.
- [x] RTT, Alter, Raten, Queuefüllung, Verluste und veraltete Zustände getrennt ausweisen.
- [x] Vorher-/Nachherwerte eindeutig als Simulation oder Laufzeitmessung kennzeichnen.

## P1 – Blickrichtung und P2 – Licht

- [x] Native Körper-, Kopf- und Kamerarotation getrennt im vorhandenen Inspector beobachten.
- [x] Frische gebundene Kopfdaten mit dem tatsächlichen Gelenk vergleichen. Die native Ziel-/IK-Anwendung bleibt offen.
- [x] Existierende native Lichtkomponenten, Schaltzustand und Rücklesefehler in der gemeinsamen Diagnose unterscheiden.
- [ ] Den fehlenden Lichtkegel und die native Blicksteuerung in RE2 reproduzieren und gezielt reparieren.
- [x] Fehlende native Nachweise ausdrücklich als offene Runtime-Abnahme dokumentieren.

## Paket und Abnahme

Je Ursache entstehen ein fokussierter Commit und eine Regression. Windowsbuild,
relevante Lua- und Pythonprüfungen sowie die Dateien des erzeugten Archivs
werden geprüft. Neue Pakete enthalten REFramework und Mod. Persönliche Saves,
Sitzungsdaten und Spieldateien bleiben außerhalb dieser Archive.
Die lokale Installation erfolgt bei geschlossenem RE2 nach Sicherung und
wird mit dem ZIP verglichen. Der aktuelle Spielprozess wird dafür erhalten.

Native Bild-, Ton-, Licht- und Steuerungsbestätigungen benötigen eine echte
RE2-Instanz. Die gemeinsame Freigabe kampagnenrelevanter Events bleibt erhalten.
Die Zwei-PC-Matrix und drei vollständige erfolgreiche Läufe mit demselben
Build bleiben vor einem Known-Good-Eintrag erforderlich.


## Ergebnisse und Evidenz

Die abgehakten Implementierungs- und Messschritte oben gelten für E2 und die
beschriebenen Modellgrenzen. Die aktuelle Reparatur wurde weder in einer
laufenden RE2-Instanz noch mit zwei echten PCs abgenommen.

| Bereich | Implementierung und Nachweis | Offener Nachweis |
|---|---|---|
| Host-Skip | `f937b2d`, E2. Nur Trucker und Autofahrt. Angenommener Host-Menübefehl und echter Cleanup desselben nativen Vorkommens. Wiederholung bis technischer Zustellung, exakte Versuchs-/Ownerbindung, keine Startbarriere. Optionaler Transportfehler erhält den Bewegungspuffer. | E3/E4, Bild, Ton, Folgeereignis und unabhängige Steuerung. Standardmäßig deaktiviert. |
| Modell und Animation | `f223393`, E2. Clip-Readback, fehlende Motion, fehlende optionale Kostümbeobachtung und kurze Alignmentfehler erhalten einen bereits bestätigten Avatar. Alte Sequenzen ändern weder Animation noch Ausrüstung. Erste Assets und echte Szenen-/Leaseverluste behalten ihre Prüfung. | Schnelle Wechsel aller Bewegungs-, Ziel- und Interaktionszustände auf beiden PCs. Verfügbarkeit aller entfernten Motion-Bank-Varianten bleibt offen. |
| Abtastung und Interpolation | `f9cac5f`, E2. Tatsächliche Lua-Callbacks mit 30/60/120 FPS liefern 20 Abfragen pro Sekunde. Ungültige native Uptime erzeugt keine Catch-up-Bursts oder Leaseverlängerung. Der Renderer nutzt den geprüften Zeitwert dieses Callbacks. | Reale CPU-/Datei-/Frametimekosten der erhöhten Abtastrate und sichtbare Glätte. |
| Transport | `a181220`, E2. Empfang pro vorhandenem Transporttick. Alte Lobbybindungen werden vor Poll und Pipeverarbeitung widerrufen. Geordnete Kontrollereignisse bleiben erhalten. | Echte RTT, Queuefüllung, Loss-/HOL-Verhalten und Ende-zu-Ende-Latenz. |
| Taschenlampe | `b403c29`, E2. Schalter, Lichtbindung, Template, Aufbau und Rücklesung getrennt diagnostiziert. Gastmeldungen erscheinen beim Host. Das vorhandene sichtbare Modell bleibt bei Diagnosefehlern bestehen. | Tatsächlicher Lichtkegel. Die genaue native Fehlerstufe verlangt einen neuen Lauf mit dieser Diagnostik. |
| Blickrichtung | `56174ca`, E2. Vorhandener optionaler Inspector erfasst Kamera, Körper, Kopf und frisch gebundenen empfangenen Kopf unabhängig und normalisiert. | Native Look-at-/Aim-/IK-Anwendung. Gelenkneutralstellungen, Kamerablickachse und Interpolation erlauben Orientierungsunterschiede. |

Das lokale Fehlerprotokoll des Ausgangsbuilds zeigt außerdem kurze
`waiting_for_scoped_pose`-Lücken. Ihre Ursache ist anhand der alten
Sammelmeldung offen. Eine separat reproduzierte Dateileseausnahme lässt
künftig den bereits akzeptierten Avatar innerhalb seiner unveränderten
Quell- und Kampagnenleases bestehen. Jeder aktuelle native Bindungs-/Szenen-
oder Freigabefehler wird erneut unabhängig geprüft. Fehlende Dateien,
fehlerhafte JSON-Daten und explizite Trennungen behalten ihren bisherigen
Ablehnungspfad. Der Test prüft zusätzlich Ablauf und neue native Epoche.

## Vergleichsmessung und Grenzen

Das deterministische Modell verwendet die produktiven Python-Replicas und
den Codec. Steam-, Frame-, Datei- und Pipezeitpunkte sind modelliert.
Bei 60 FPS und 40 ms modelliertem Transit fällt das p95-Snapshot-Alter von
247 auf 163,7 ms durch den Empfangstakt und auf 147 ms mit den 50-ms-Abfragen.
Andere Phasenlagen ergeben weniger Gewinn. Die Werte sind optimistische
Untergrenzen. Gemeinsame Pipebelegung und bidirektionale Kontrolllast sind
in diesem Modell ausgeklammert. Sichtbare Source-to-Pixel-Latenz ist daraus
nicht ableitbar. Einzelheiten und die verfügbaren beziehungsweise fehlenden
Messfelder stehen in [der Pipelineuntersuchung](MOVEMENT_PIPELINE_2026-11-29.md).

## Verifikation und nächste Abnahme

Die Python-Gesamtsuite besteht mit 559 Tests unter der eingebetteten
Python-3.12-Laufzeit und prozesslokalem RemoteSigned. Alle 42 Lua-Testdateien
bestehen. Die nativen Empfangs-, Pipe-, Mitgliedschafts- und Fokustests
bestehen mit fünf CTests. Das vollständige Paket wird zusätzlich aus einem
sauberen versionierten Checkout gebaut und gegen sein Manifest geprüft.

Der nächste Lauf folgt [der Zwei-PC-Matrix](TWO_PC_REGRESSION.md).
Zuerst den voreingestellten nativen Szenenablauf bis zum steuerbaren Gameplay
bestätigen. Für Phase D die dort dokumentierte Testdatei auf beiden PCs
explizit aktivieren. Ausschließlich der Host überspringt Trucker und Auto.
Danach auf beiden PCs getrennt gehen, laufen, rückwärts/seitwärts bewegen,
zielen und interagieren. Vor einem Known-Good-Eintrag bleiben drei vollständige
erfolgreiche Durchläufe mit identischem Archiv erforderlich.
