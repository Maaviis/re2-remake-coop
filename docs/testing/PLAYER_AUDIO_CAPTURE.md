# Native Spielergeräusche erfassen (#189)

Die optionale [Audiosonde](../../reframework/diagnostics/re2_coop_audio_observer.lua) erfasst native Audioanfragen. Sie spielt keinen Ton ab, überträgt keine Ereignisse und verändert keine Wwise-Anfrage. Sie gehört nicht zum Verbraucherpaket. Schritte, Schüsse, Nachladen, Trefferstimmen und Ausrüstungsgeräusche sind damit noch nicht synchronisiert.

## Aufnahme

1. RE2 schließen. Im verwendeten Testprofil eine gegebenenfalls vorhandene Datei `reframework/autorun/re2_coop_audio_observer.lua` sichern. Die Audiosonde aus `reframework/diagnostics/` dorthin kopieren. Das vorhandene Koop-Testpaket und die zugehörige Buildkennung auf beiden PCs dokumentieren.
2. Über Steam starten und die freigegebene gemeinsame Kampagne betreten. Die Sonde wartet bis zur ungepausten Steuerung. Ab diesem Zeitpunkt erfasst sie höchstens 60 Sekunden. Jeder PC schreibt seine eigene Datei `reframework/data/re2_coop_audio_observer.json`; `role` bezeichnet bei vorhandener Kampagnenfreigabe `H` oder `G`, sonst `solo`.
3. Auf beiden PCs getrennt eine kurze Handlungsliste mit lokaler Uhrzeit und dem tatsächlich gehörten Ton führen: fünf Sekunden stillstehen, gehen, laufen, anhalten, zielen, einmal schießen, nachladen, Ausrüstung wechseln. Einen Treffer nur im ohnehin vorgesehenen Kampagnentest aufnehmen. Zwischen den Kategorien jeweils mindestens drei Sekunden Abstand lassen. Eine Bildschirmaufnahme mit Spielton erlaubt später die Zuordnung zum sichtbaren Vorgang.
4. Nach Ablauf der Minute zeigt die Datei `reason: capture_complete`. Beide Dateien vor einem weiteren Lauf getrennt nach Rolle und Build sichern. Für weitere Aufnahmen RE2 regulär schließen und neu starten. Nach dem Test RE2 schließen, die kopierte Sonde entfernen und eine vorherige Datei wiederherstellen.

Die Registrierung der beiden Hooks erfolgt erst im geladenen Spiel. Nach Zeitablauf oder Script-Reset bleiben ihre Callback-Funktionen ohne native Lesezugriffe; die Hooks verschwinden beim Beenden beziehungsweise beim REFramework-Reset. Die Sonde startet nach Ablauf nicht selbständig einen weiteren Lauf.

## Beleg und Grenzen

Die im installierten RE2 TDB 70 nachgewiesenen Methoden sind `app.ropeway.WwiseContainerApp.triggered(GameObject, RequestInfo, String, UInt32)` und `triggeredPosition(GameObject, RequestInfo, UInt32)`. Rückgabe- und Parametertypen werden vor der Registrierung erneut geprüft. Aus `RequestInfo` werden `TriggerId`, `EventId`, `Triggered` und `IsPositioned` kopiert. `via.wwise.WwiseManager.getTriggerIdName(UInt32)` und `getEventIdName(UInt32)` lösen Namen außerhalb des Callbacks auf. Der native Aufruf und sein Rückgabewert bleiben erhalten.

Nur ein Callback mit exakt der aktuellen lokalen Spielerfigur als `GameObject` wird aufgenommen. Waffen, Kopfobjekte, Gegner, Szenen und andere Objekte werden nicht als Spielergeräusch umgedeutet. Fehlt beispielsweise ein Schuss in der Aufnahme, bleibt dessen tatsächlicher Emitter offen. Ein vorhandener Eintrag beweist eine native Anfrage, aber keine hörbare Wiedergabe. `triggered: false`, `event_id: 0` und fehlende Namen bleiben ausdrücklich unbekannt; daraus dürfen keine freigegebenen Wiedergabe-IDs entstehen.

`position` ist die zuletzt außerhalb des Hooks abgetastete Spielerposition, mit `position_source: sampled_local_player` und eigenem `position_observed_at`. Sie ist keine nachgewiesene Wwise-Emitterkoordinate. `positioned` stammt separat aus der nativen Anfrage. Die Bindung läuft ohne Erneuerung nach spätestens zwei Sekunden ab; eine fehlende oder pausierte Spielfigur sperrt die nächste Abtastung. Ein Wechsel der Figur, Rolle, Sitzung oder des Kampagnenversuchs beginnt eine neue Ereignisliste.

Die Datei enthält höchstens 128 Ereignisse, einen Zähler verworfener älterer Einträge und Lesefehler. Gleiche native Request-, Trigger- und Event-IDs innerhalb von zwei Sekunden werden zusammengefasst. Ein wiederverwendeter Request mit anderer Trigger-/Event-ID oder nach diesem Zeitfenster bleibt erhalten. Ein-/Ausgangszeitpunkt und genaue Vollständigkeit aller nativen Audiopfade sind damit nicht nachgewiesen.

Für eine Wiedergabefreigabe pro Kategorie fehlen weiterhin die Zuordnung zur aufgezeichneten Handlung, der tatsächliche Emitter, Material-/Waffen-/Stimmparameter, ein passendes geladenes lokales Audiobestandteil sowie ein Test auf beiden Rollen. Entfernung, Richtung, Abschirmung, doppelte Ereignisse und Verhalten nach Szenenwechsel oder Verbindungsverlust müssen anschließend im Spiel geprüft werden. Diese Sonde ersetzt keinen dieser Hörtests.

## Automatische Prüfung

`tests/test_audio_observer_lua.lua` führt die reale Sonde mit kontrollierten REFramework-Grenzen aus: fremde Emitter, native Durchleitung, doppelte und wiederverwendete Requests, unaufgelöste Ereignisse, Rollen-/Figurwechsel, kopierte Positionen, Ablauf, Fehler, History-Limit, Metadatenabweichung und Reset. Die Prüfung belegt die Diagnosegrenzen, keine echte Wwise-Wiedergabe.
