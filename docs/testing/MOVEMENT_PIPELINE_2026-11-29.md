# Movement-Pipeline: Befund und Messgrenzen (29.11.2026)

Referenz: `ee6d734`. Die nachstehenden Reparaturen sind getrennt von der
Zwei-PC-Abnahme zu bewerten. Es wurde kein Spiel gestartet oder beendet.

## Pipeline und Ursache

| Grenze | Referenzverhalten | Aussage |
|---|---|---|
| Lokaler Spieler → Observerdatei | Alle 6 `UpdateBehavior`-Ticks; JSON-Datei mit letzter Probe | 5 Hz bei 30 FPS, 10 Hz bei 60 FPS; kein Nachrichtenstau im Observerfile |
| Observerdatei → Python | Letzte `run_id`/`sequence`; im leeren Empfangsloop 50 ms Schlaf | Zwischenstände können vor dem Senden durch die nächste Probe ersetzt werden |
| Serialisierung | Bestehende v1-Validierung, Host-Event und Zustandsdigest | CPU-Kosten im E2-Werkzeug separat gemessen; keine Steam-/Engine-CPU-Messung |
| Python → native Pipe | Einzelner synchroner Request; Bedienung im vorhandenen `UpdateBehavior`-Callback | Ein Request kann bis zum nächsten Engine-Tick warten; mehrere Requests addieren sich |
| Steam-Transport | `ISteamNetworkingMessages`, Kanal 883, `ReliableNoNagle` | Kontrollereignisse und geordnete Player-Events teilen einen zuverlässigen Stream |
| Steam → native Mailbox | Referenz: nur beim 100-ms-Peertick; max. 16 Nachrichten pro Tick, Mailbox max. 32 | Zusätzliche Nachrichten bleiben in Steam. Begrenzte lokale Tiefe bedeutet keinen begrenzten Gesamtstau |
| Native Mailbox → Python | FIFO; Batch max. 4 und max. 4096 Payloadbytes | Jede autoritative Nachricht wird weiterhin verifiziert; kein Schlaf zwischen gepufferten Frames |
| Python → Gastdatei | Atomare letzte Ansicht eines Spielers | `local_clock_lease` verwendet Empfangszeit; sie misst kein Alter am Sender |
| Gastdatei → Renderer | Referenz: alle 6 Engine-Ticks, `advance` dazwischen | Weitere 0–100/200 ms abhängig von FPS und Phase |
| Renderer | Sequenzprüfung, Transform-Interpolation; bisher 65–150 ms, bei Lücke >350 ms ohne Blend | Retargeting kann einen Blend vor dessen geplantem Ende ersetzen |

Bestätigte Codeursache: Der bestehende schnelle Transportcallback entleert Steam
trotzdem erst beim langsameren Lobby-/Peertick. `poll()` entleert nun den bereits
zugelassenen Peer im selben vorhandenen Callback unmittelbar vor den Pipes.
Lobby- und Mitgliedschaftsprüfung bleiben im bisherigen Takt. Es entstehen keine
neuen Threads oder Callback-Typen. Der Hintergrundtimer bleibt unverändert.

Ein langsamer Leser oder zuverlässige Wiederholungen können weiterhin alte
Movement-Events vor neuen Events halten. Diese Änderung behauptet keine Lösung
dieser übrigen Ursache. Ungeprüftes Verwerfen im nativen FIFO wäre unsicher:
`PoseGuest` erwartet die vollständige Hash-/Sequenzkette; Lücken führen zu Resync.
Eine Trennung in verwerfbare Zustände und zuverlässige Kontrolle benötigt ein
eigenes Protokoll mit eigener Abnahme. Sie wird hier nicht eingeführt.

## Reproduzierbare E2-Messung

`python tools/measure_pose_pipeline.py` führt echte `PoseHost`-/`PoseGuest`-
Validierung und v1-Codecs aus. Frames, Dateien/Pipes, Transit, Steam-Queue,
Wiederholung und Rendererabfrage werden deterministisch modelliert. Es sind
keine Messungen im Spiel oder über zwei PCs. Die 10-s-Fälle verwenden feste
Phasen und 20 oder 40 ms einfachen Transit. Der Python-Modellleser schläft bei
Leerlauf 50 ms; ein Piperequest endet am nächsten Engine-Tick. Die 50-ms-Variante
quantisiert die elapsed-time-Abfragen auf den nächsten Engine-Tick.

Das Modell ist eine optimistische Untergrenze: Sende- und Lesevorgänge können
im Modell am selben Frame enden; die reale Pipe bedient nur eine Transaktion
pro Tick. Sequentielle Pythonaufrufe, Gegenrichtung, Kontrollverkehr und
Diagnoseabfragen erzeugen weitere Belegung. Deshalb sind die Zahlen keine
Prognose der tatsächlichen Laufzeit und keine vollständige Simulation des
Bridge-Loops. Jeder ausgegebene Fall enthält diese Einschränkung explizit.

Alle folgenden Zahlen sind p95 in Millisekunden. „Renderer“ ist die Lieferung
einer Probe an den modellierten Renderer, ohne Blend und ohne zusätzliche
Wartezeit zwischen realer Eingabe und lokaler Probenerfassung.

| FPS / einfacher Transit | Variante | Alter bei Python-Empfang | Probe → Renderer | Modell-RTT mit Gates/Pipes | Sende-/Empfangsrate |
|---|---|---:|---:|---:|---:|
| 60 / 40 ms | Referenz | 247.0 | 304.0 | 250.0 | 10 Hz |
| 60 / 40 ms | Nur nativer Pollfix | 163.7 | 204.0 | 133.3 | 10 Hz |
| 60 / 40 ms | Pollfix + 50-ms-Observer/Marker | 147.0 | 154.0 | 133.3 | 20 Hz |
| 30 / 40 ms | Referenz | 230.3 | 204.0 | 266.7 | 5 Hz |
| 30 / 40 ms | Nur nativer Pollfix | 163.7 | 204.0 | 200.0 | 5 Hz |
| 30 / 40 ms | Pollfix + 50-ms-Observer/Marker | 163.7 | 170.7 | 200.0 | 20 Hz |
| 60 / 20 ms | Referenz / nur Pollfix | 147.0 / 147.0 | 204.0 / 204.0 | 233.3 / 100.0 | 10 Hz |

Der letzte Fall ist absichtlich enthalten: Bei günstig zusammenfallenden Phasen
spart der Pollfix für periodische Posen keine Zeit. Eine konstante Verbesserung
pro Paket wäre eine falsche Aussage. Bei 30 FPS/40 ms werden in der Referenz
Zwischenstände vor der Markerabfrage ersetzt; deshalb ist das p95-Alter aller
verifizierten Nachrichten nicht direkt mit dem p95 der tatsächlich ausgewählten
Renderziele vergleichbar. Das Werkzeug gibt beide Zähler aus.

Bei 60 FPS/20 ms, 500 ms Leserpause und jeder zehnten ersten Übertragung verloren
(modellierte zuverlässige Wiederholung nach 120 ms) beträgt das p95-Probenalter
263.7 ms und das Maximum 613.7 ms. Maximale Queue: Steam 2, nativ 6, Pythonbatch 4.
100/100 Events erreichen die Replica; 10 verlorene Erstübertragungen werden
wiederholt. 100 ausdrücklich injizierte Duplikate werden verworfen. Diese Zähler
sind E2-Testdaten, keine ermittelten Paketverluste aus Sashas Verbindung.

Das Werkzeug gibt für Interpolation einen separat geplanten Zeitbedarf aus.
`planned_uninterrupted_blend_completion_ms` ist keine gemessene sichtbare
End-to-End-Latenz: Ein neues Ziel kann den Blend vorher ersetzen. Eine echte
Source-to-Pixel-Messung bleibt offen.

## Begrenzte Laufzeitdiagnostik

Der neue nur lesende Posepipe-Befehl `T` liefert ein kleines JSON ohne Steam-ID,
Epoche, Pose oder Spielstanddaten. Steam-Statusabfragen werden maximal einmal
pro Sekunde ausgeführt und ausschließlich bei angeforderter Telemetrie.
Zähler/In-Queue-Zeitstempel sind begrenzt auf die native FIFO-Größe; die Zähler
gelten für den Pluginprozess. Empfangs-/Lesezähler umfassen den Posekanal mit
dessen Kontrollnachrichten, nicht ausschließlich Positionsänderungen.

Verfügbar sind Steam-RTT, Paket-/Sekundenraten, lokale/ferne Zustellqualität,
ausstehende zuverlässige/unzuverlässige Bytes, nicht bestätigte Bytes und
geschätzte Steam-Sendewartezeit. Hinzu kommen native Tiefe, Höchststand, Alter der
ältesten lokal wartenden Nachricht und Nachrichten-/ungültige Framezähler.
Die bewiesene bestehende `GetSessionConnectionInfo`-Signatur und der vorhandene
SDK-Statusstruct werden verwendet. Bei fehlender Verbindung oder ungültigem
Status steht `null`. Steam-Zustellqualität ist keine exakte Anzahl verlorener
Movement-Snapshots.

Nicht beobachtbar und deshalb ausdrücklich `null`: Steam-Empfangsqueue-Tiefe,
exakte Verlustanzahl, Bridge-Stale-Zähler, echtes Snapshot-Alter zwischen PCs,
Interpolation im Renderer und Source-to-Pixel-Latenz. `observed_at` hat nur
Sekundenauflösung und die PC-Uhren sind unabhängig. Aus einer lokalen
Empfangslease darf keine genaue Einweglatenz errechnet werden.

`python tools/capture_pose_transport.py --game "<RE2-Ordner>"` zeichnet standardmäßig
60 Sekunden einmal pro Sekunde in eine neue lokale JSONL-Datei unter
`reframework/data` auf. Im Spielordner kann `--game` entfallen. Die PID stammt
aus dem frischen nativen Status; veralteter Status beendet die Aufzeichnung.
Das Tool führt keine Gameplaykommandos aus, setzt keinen Stream zurück und
filtert ausschließlich bekannte numerische Felder. Ein alter Pluginstand
liefert `unsupported_or_peer_unavailable`; fehlende Metriken werden nicht als
Nullwerte im Sinne von „0 ms/0 Verluste“ ausgegeben.

Die Abfrage teilt die einzelne Posepipe mit der Bridge und belegt höchstens
eine zusätzliche Transaktion pro Sekunde. Bei 30/60 FPS kann diese Transaktion
einen zusätzlichen Frame Wartezeit verursachen; ein voller/beschäftigter
Pipe-Endpunkt kann länger warten. Vergleichsläufe deshalb mit gleicher
Diagnosekonfiguration durchführen. Das Capturetool ist opt-in und wird nicht
automatisch von der regulären Bridge gestartet.

Eine einzelne nur lesende Abfrage der aktuell installierten Version ergab
`unsupported_or_peer_unavailable`. Somit liegen noch keine echten RTT-, Queue-
oder Zwei-PC-End-to-End-Werte dieses Kandidaten vor.

## Verifikation und offene Abnahme

- E2: Nativer Mock mit echter `SteamPeerProbe` und Windows-Pipe-Tests. Frisches
  Paket ohne erneute Lobbyprüfung; FIFO/Backpressure bei 40 Nachrichten; max.
  32 native Einträge, max. 16 pro Drain; suspendierter Peer wird nicht gelesen.
  Der erste Reproduktionstest scheiterte vor dem Pollfix.
- E2: Telemetrie-Mock: RTT 42 ms, Sendewartezeit 1.5 ms, Cache maximal 1 Hz,
  bekannte Zähler, keine private Peer-ID, fehlende Verbindung liefert `null`.
  Dieser Regressionstest scheiterte vor dem Diagnosebefehl.
- E2: Deterministische Pipelinefälle und Verlust-/Leserpause; oben explizit
  beschriebene Modellgrenzen. Python-Tests prüfen echte Replica-Integrität,
  Queuegrenzen und Legacy-/Datenschutzverhalten des Capturetools.
- E3/E4 offen: Aktuelle lokale Laufzeitmessung nach Installation, danach zwei
  PCs mit identischem Archiv, Bild/Ton/Steuerung, schnellen Zustandswechseln,
  FPS-Wechseln, Last und Wiederverbindung. Automatisierte Tests ersetzen diese
  Abnahme nicht.
