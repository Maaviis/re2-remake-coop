# Zwei-PC-Abnahme

## Aktuelle Abnahme mit nativer Szenenwiedergabe

1. Auf beiden PCs isolierte Testprofile und geprüfte Sicherungen verwenden. Bei geschlossenem RE2 denselben Kandidaten installieren, ZIP-SHA-256 und Quellcommit vergleichen. RE2 über Steam starten. Der Gast tritt der privaten Lobby bei. Host wählt Leon A und Standard, beide werden bereit. Host startet eine neue Kampagne.
2. Auf beiden PCs Trucker-Intro, Übergang zur Autofahrt und Leons Autofahrt vollständig ansehen. Beide lassen die native Überspringen-Funktion unberührt. Für jeden Übergang Bild, hörbaren Szenenwechsel und erste sichtbare Folgeaktion pro PC festhalten.
3. An der Tankstelle erst den Host, dann den Gast jeweils unabhängig gehen und drehen lassen. Beide beobachten die andere Figur. Zusammen zum Laden gehen, die Eingangsszene vollständig ansehen und direkt danach auf beiden PCs die Steuerung erneut prüfen.
4. Bei Stillstand für beide Rollen Szene, lokale Uhrzeit samt Zeitzone, letzten Tastendruck, Bild, Ton und Reaktion auf Eingabe festhalten. Gemeinsame Zeitleiste und REFramework-Logs vor dem Neustart sichern. Ein Stand des Diagnosekanals allein belegt keine Spielsteuerung.
5. Auf beiden PCs die ursprünglichen privaten Spielstände gegen ihre Sicherung prüfen, separat den erwarteten Autosave des isolierten Hosts dokumentieren. Drei erfolgreiche vollständige Durchläufe mit demselben Paket belegen den stabilen Vergleichsstand. Der Host-Skip erhält erst danach einen eigenen Kandidaten und eine eigene Abnahme.


### Separater Phase-D-Versuch für die beiden Kamera-Intros

Nach bestandener Phase C bei geschlossenem RE2 auf beiden Test-PCs in `reframework/data/re2_coop_host_skip_config.json` genau `{"schema":1,"enabled":true}` speichern. Beide starten dasselbe Paket neu. Ohne diese Testdatei bleibt die gemeinsame Skip-Funktion aus. Zum Rückwechsel bei geschlossenem Spiel die Testdatei entfernen.

1. Leon A neu starten. Der Gast lässt seine Eingabe unberührt. Der Host wählt im nativen Menü der Truckerszene (`20011`) und anschließend in der Autofahrt (`10001`) jeweils Überspringen. Ereignis und Vorkommen für beide Rollen protokollieren. In einem zweiten Durchlauf den Gast später in die Szene kommen lassen. In einem weiteren Versuch bleibt der Host in der Szene, während der Gast selbst im Menü Überspringen wählt. Die Wiedergabe muss dann auf beiden weiterlaufen.
2. Pro Vorkommen im lokalen REFramework-Log auf dem Host `host native end` und auf dem Gast `guest native request` sowie `guest cleanup … native_skipped=true` prüfen. Die gemeinsame Zeitleiste zeigt `guest_received` für den technischen Empfang. Zeitpunkte des sichtbaren Schnitts, Ton der Folgeszene und selbstständige Steuerung an der Tankstelle auf beiden PCs festhalten. Fehlenden Cleanup, anhaltende Pause und Schwarzbild separat aufzeichnen.
3. Die übrigen Filmplayer und Kameraereignisse bleiben im nativen Ablauf. Bei einem abgebrochenen oder neu gestarteten Kampagnenversuch darf das vorige Vorkommen keinen Skip auslösen. Die Abnahme umfasst R08–R14 und R17. Für den aktuellen Kandidaten stehen native Einzel- und Zwei-PC-Abnahme aus.

### Zusatzprüfung für die Partnerdarstellung

Die Schritte 1–5 oben bleiben der Abnahmelauf für native Szenen. In einem separaten Versuch öffnet **nur der Gast** während des Trucker-Intros und der Autofahrt jeweils das native Pausenmenü und bestätigt Überspringen. Erwartet werden fortgesetzte Wiedergabe mit Ton auf beiden PCs, ein geschlossenes Gastmenü und danach unabhängige Steuerung. Der Host lässt die Szene laufen. Gemeinsames Überspringen ist deaktiviert.

An der Tankstelle die folgenden Aktionen erst als Host, dann als Gast durchführen. Beide Perspektiven mit derselben Aktion vergleichen.

| Aktion | Beobachtung am anderen PC |
|---|---|
| Fünf Sekunden stehen, gehen, laufen, anhalten und erneut losgehen | Idle läuft weiter. Beim Wechsel bleiben Figur und Animationsfortschritt sichtbar. Auf harte Neustarts, eingefrorene Schritte und Lücken achten. |
| Den Körper drehen, dann stehen bleiben und den Kopf beim Zielen bewegen | Körper und Kopf getrennt beobachten. Kameraschwenk, tatsächliche Kopfbewegung und Waffenrichtung getrennt bewerten. |
| Leon nach der Autofahrt ansehen, den Laden betreten und wieder ansehen | Rollen, Kostüm, Kopf und Haare vergleichen. Bei einer Lücke Szene und Uhrzeit festhalten. Im Kampagnenmodus darf keine Diagnosepuppe erscheinen. |
| VP70 ziehen und wegstecken, Taschenlampe an- und ausschalten, wenn die Szene es erlaubt | Griff und Lampe müssen der Hand folgen. Lichtkegel, Lampengehäuse und Schatten getrennt beobachten. Ein weggesteckter Gegenstand muss verschwinden. Bei anderen Waffen den genauen Namen angeben. |

Der erste gemeldete Zwei-PC-Lauf auf `78e3748` zeigte den Partner. Die Tester bewerteten die Animation mit 4/10 und meldeten Standbilder, fehlende Gegenstände und fehlenden Ton. Die gemeinsame Zeitleiste enthält auf beiden Rollen dieselbe Buildkennung und wiederholte Wechsel zwischen sichtbarer Figur, Überblendung und ausstehender nativer Rücklesung. Aus diesen Meldungen lässt sich die Dauer eines sichtbaren Rucklers nicht bestimmen. Das Referenz-ZIP hat SHA-256 `aa16a0ca1fdde87a5091ffaab37f1444c61f74f380cba646944c231675eed61c`. Drei vollständige erfolgreiche Durchläufe desselben Builds stehen aus. Für die getrennte Erfassung nativer Spielergeräusche siehe [Audioaufnahme](PLAYER_AUDIO_CAPTURE.md).

## Historischer Vergleich · Phase A

Ziel ist eine belastbare Lobbyprüfung. Die erste neue Version ändert ausschließlich die Verarbeitung bereits abgelöster Gast-Begrüßungen beim Host. Der Nachweis für diesen Fehler ist ein Protokolltest. Es gibt bisher keinen Beleg dafür, dass eure beiden Abstürze dieselbe Ursache hatten.

1. Zwei PCs und zwei Steam-Konten mit isolierten RE2-Testprofilen verwenden. Auf beiden den ZIP-Hash mit `Get-FileHash -Algorithm SHA256 -LiteralPath <ZIP>` vergleichen, bei geschlossenem Spiel installieren und `re2-coop/build-info.json` prüfen. RE2 und REFramework auf beiden protokollieren. Private Save-Dateien und Steam-Cache vor und nach dem Test per SHA-256 vergleichen. Ohne isoliertes Profil und geprüfte Sicherung vor der Vorbereitung anhalten.
2. RE2 über Steam starten. Host öffnet eine private Lobby, Gast nimmt die Einladung an. Auf beiden die Rolle und „verbunden“ prüfen. Ein Klick ins Koop-Menü darf den darunterliegenden RE2-Menüpunkt nicht auslösen. Escape muss die Bedienung kontrolliert zurückgeben.
3. Für die normale Bereitschaft verlangt die aktuelle UI eine gültige Kampagnenwahl. Auf dem Host „Neues Spiel“, Leon A, Normal wählen. Nur bis zur Bereitschaft gehen. Wenn „Koop-Ordner vorbereiten“ hängt oder ein Prozess endet, Uhrzeit, Rolle und letzte Meldung festhalten und den Versuch beenden. Diese Überlappung mit der Vorbereitung ist Teil des Befunds.
4. Gast setzt „Bereit“, nimmt es zurück und setzt es erneut. Nach jedem Schritt beide Anzeigen vergleichen. Dann Host, Gast und schließlich beide nacheinander per Alt+Tab aus dem Spiel und zurück wechseln. Währenddessen Status auf dem anderen PC beobachten. Sitzung und Auswahl müssen erhalten bleiben. Eingabe und Cursor danach mit Maus, Tastatur und, falls verfügbar, Controller prüfen.
5. Gast verlässt die Lobby über das Menü. Auf dem Host muss die bisherige Gastbereitschaft erlöschen. Gast erneut einladen. Eine neue Begrüßung muss angenommen werden, beide Seiten müssen wieder denselben Zustand sehen. Gast setzt die Bereitschaft erneut. Ein neuer Stillstand, Crash oder ungewollter nativer Menüklick beendet den Lauf.
6. Für jeden Lauf Buildhash, Host- und Gaststartzeit samt Zeitzone, IDs von Sitzung und Beitritt, Revision vor/nach Rejoin und Ergebnisse der einzelnen Schritte festhalten. Die gemeinsame `reframework/data/re2_coop_logs/<Sitzung>/timeline.jsonl` vor dem nächsten Versuch sichern. Gastzeit und Empfangszeit beim Host getrennt lesen. Fehlende Gastdaten als Lücke markieren. Bei normalem Testerfolg nach Schritt 5 regulär beenden. Die Kampagne erst nach Freigabe von A testen.

## Matrix und spätere Abnahme

Alle E4-Felder für einen neuen Kandidaten beginnen offen. Pro Zeile Ergebnis, betroffene Rolle, ersten fehlerhaften Übergang und Beleg festhalten. „Nicht getestet“ und „fehlgeschlagen“ getrennt notieren. Eine gesperrte Phase bleibt offen. Beim standardmäßig deaktivierten synchronisierten Skip den Modus mit ins Protokoll aufnehmen.

| ID | Phase und Aktion | Beobachtbares Bestehenskriterium |
|---|---|---|
| R01 | A · Erstellen und beitreten | Richtige Rollen und gemeinsame Sitzung, beide verbunden. |
| R02 | A · Gast bereit, zurücknehmen, erneut bereit | Jede Änderung erscheint bei beiden einmal für die gültige Auswahl. |
| R03 | A · Fokus einzeln und beidseitig wechseln | Mitgliedschaft und Verbindung bestehen, Eingabe funktioniert nach Rückkehr. |
| R04 | A · Verlassen und wieder beitreten | Veraltete Bereitschaft erlischt, neuer Beitritt bleibt nach erneuter Bestätigung gültig. |
| R05 | B · Neues Spiel ohne Szenario-Slot | Gleiche Geschichte und Schwierigkeit auf beiden, Start im selben RE2-Prozess. |
| R06 | B · Ladebildschirm verlassen | Beide erreichen denselben Spielabschnitt und können unabhängig gehen und drehen. |
| R07 | C · Trucker-Intro und Autofahrt vollständig anschauen | Beide Instanzen zeigen Bild und Ton bis zum nativen Ende. |
| R08 | D · Host fordert Skip an | Der Host führt den nativen Skip aus. Der Gast folgt ausschließlich dem bestätigten Ende dieses Vorkommens. |
| R09 | D · Gast fordert Skip an | Ein Gastversuch hat auf beiden PCs keine Skip-Wirkung. |
| R10 | D · Beide fordern gleichzeitig an | Höchstens ein wirksamer Skip je Vorkommen. |
| R11 | C/D · Versetzte Ankunft, verspätete, doppelte, fehlende und fremde Nachrichten | Fremde und abgelaufene Ereignisse bleiben wirkungslos. Native Wiedergabe bleibt in Phase C auch bei fehlender Szenennachricht möglich. |
| R12 | C/D · Gast trennt während der Szene | Klarer lokaler Zustand und sicherer Ausstieg, Ereignisse aus dem früheren Beitritt bleiben beim Wiedereintritt wirkungslos. |
| R13 | C/D · Trucker, Auto, Ladeneingang in Folge | Richtige Reihenfolge und neues Vorkommen auf beiden, kein Schwarzbild. |
| R14 | B/C/D · Rückkehr aus der Szene | Auf beiden reagiert die eigene Figur auf Bewegung und Kamera. Kein unbeabsichtigtes Pausemenü. |
| R15 | A/B · Netzwerk und Trace | Lobbybindung bleibt konsistent. Im Gameplay folgt die Partnerspur dem anderen Spieler. |
| R16 | Alle · Integrität der Originalstände | Vorher/Nachher-Hashes der privaten Testoriginale stimmen überein, Wiederherstellung geprüft. |
| R17 | B · Kampagne erneut starten | Neuer Versuch erhält eigene IDs, keine alte Pause/Freigabe wird übernommen. |
| R18 | A/C · Einzelspieler mit inaktivem Koop | Titelmenü, native Eingabe und im isolierten Lauf die native Szenenwiedergabe funktionieren. |

Für die Endabnahme drei aufeinanderfolgende vollständige Läufe mit demselben Archiv protokollieren. Ein Buildwechsel beginnt eine neue Serie. Pro Lauf Schritt, Ergebnis beider Spieler und zugehörigen Ausschnitt der Zeitleiste zuordnen. Ein fehlgeschlagener Zwischenlauf unterbricht die Serie.
