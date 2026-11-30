# Lokale Laufzeitdiagnose

Aus dem Checkout bei bekanntem RE2-Spielordner starten. Ohne `--watch` liefert der Befehl genau ein JSON-Objekt. Mit `--watch` schreibt er eine JSON-Zeile pro Sekunde. Strg+C beendet die Abfrage.

~~~powershell
python tools/runtime_inspector.py --game "D:\SteamLibrary\steamapps\common\RESIDENT EVIL 2  BIOHAZARD RE2" --watch
~~~

Die Abfrage liest die vorhandenen lokalen Belege für Lobby, native Kampagnenpause und beide Posen. Jede Quelle hat eine eigene Zeit und einen Zustand. Ein frischer Bridge-Heartbeat kann einen abgelaufenen Bewegungsbeleg enthalten. Der Inspektor zeigt in diesem Fall `observation: expired` und lässt die Position weg. Die Momentaufnahme umfasst getrennte Dateilesungen und kann während eines Szenenwechsels unterschiedliche Zeitstände zeigen.

## Modell und Animation im isolierten Entwicklertest

Bei geschlossenem RE2 die [optionale Sonde](../../reframework/diagnostics/re2_coop_runtime_inspector.lua) in den Ordner `reframework/autorun/` des Testprofils kopieren. RE2 über Steam starten und dieselbe Abfrage ausführen. Nach dem Test RE2 schließen und die kopierte Sonde entfernen. Der letzte Beleg unter `reframework/data/re2_coop_dev_inspector.json` läuft nach drei Sekunden ab.

Die Sonde liest unter RE2 TDB 70 höchstens einmal pro Sekunde und Figur. Sie erhält die Objekte direkt vom laufenden Koop-Renderer. Solange er keine Kampagnenfigur oder Vorschau aktualisiert, bleibt der Rendererbeleg aus oder läuft ab. Ein leeres Teilobjekt bedeutet, dass für diese Rolle in der betreffenden Sekunde keine Abtastung vorlag. `renderer.player` bezeichnet die lokale Figur, `renderer.partner` die Figur der gemeinsamen Kampagne und `renderer.preview` die Solovorschau. Je nach vorhandener Komponente meldet die Sonde das DrawSelf-Flag, Mesh-Bereitschaft und Modellkennung, aufgebaute Gelenke sowie Bank, Clip und Frame des dominanten Animationsknotens. DrawSelf ist ein Engine-Flag. Für die tatsächliche Sichtbarkeit in der Kamera braucht es die Beobachtung im Spiel.

Fehlt die Sonde, funktionieren Lobby- und Posenabfrage weiterhin. Alle fünf Quellen stammen vom betrachteten PC. Netzwerkpose und tatsächlich auf diesem PC gerendertes Partnermodell lassen sich so getrennt prüfen. Die Abfrage gibt nur die ausgewählten Diagnosefelder aus und öffnet keinen Netzwerkport.

## Registrierte Figuren in der Tankstelle

Im isolierten Test den Beobachter vor dem Betreten des Ladens mit `--watch` starten. Für Außenbereich, Eingang, Innenraum und Szenenende die Zeit der sichtbaren Abweichung festhalten. `renderer.survivors.area` enthält Szenario, Karte und Bereich aus den lokalen Engine-Gettern. Bei einem Übergang kann die Bereichsangabe fehlen.

`player` enthält den nativen Vitalzustand und die Pad-Zuordnung des aktuellen Spielers. `player_matches_renderer` vergleicht sein GameObject mit der lokalen Figur des Renderers. `camera_on_player_object` prüft ausschließlich, ob die Primärkamera direkt auf diesem GameObject liegt. Daraus lässt sich ihr tatsächliches Verfolgungsziel nicht ableiten.

`instances` enthält die bereits instanziierten Einträge aus der Prefab-Liste des SurvivorManagers mit nativer Rolle und Survivor-Typ. Der aktuelle Spieler verweist über `current_player` auf die getrennte Spielerprobe. Weitere Figuren werden über ihre eigene Condition gelesen. Ein vorhandener Controller, eine Motion oder eine FSM wird anhand ihres Besitzerobjekts geprüft. Bei einem nativen Actor prüft die Sonde zusätzlich den Timeline-Controller. Die Motion meldet Gelenkbereitschaft und Anzahl aktiver Banks. Für die FSM werden der native Ziel-Layer, der konfigurierte BankType und dessen Override-Schalter ausgelesen. Ein konfigurierter BankType ist nur zusammen mit dem Override-Schalter interpretierbar.

Ist mindestens ein FSM-Baum geladen, enthält `fsm_tree0_node_hash` den nativen Namenshash des aktuellen Knotens im ersten Baum. Damit lässt sich ein Zustandswechsel mit dem Vitalzustand und den beobachteten Bank- und Clipwechseln zeitlich vergleichen.

`actor_slots` erfasst die registrierte Figur für höchstens acht beobachtete Survivor-Typen. Die Sonde liest den Enum-Wert `ACTOR` aus TDB 70 und ruft für jeden Typ zweimal `SurvivorManager.getSurvivor(RoleType, SurvivorType)` auf. Bei übereinstimmender Belegung vergleicht sie das Besitzerobjekt mit dem aktuellen Player und Npc und prüft den Timeline-Controller. In der zugehörigen Prefab-Zeile vergleichen `registered_actor_matches_object` und `registered_actor_matches_condition` die tatsächlichen Instanzen. Zwei Figuren können denselben Survivor-Typ haben.

`present=false` bedeutet, dass beide Einzelabfragen für diesen Typ leer zurückkamen. Beim Wechsel während der Stichprobe erscheint `changed=true`, bei einem Lesefehler `read_error=true`. In diesen Fällen fehlt `present`. Die Typauswahl beginnt mit beobachteten Actor-Prefabs und ergänzt Typen aus dem nativen ActorManager. Ein übersprungener Typ hat keine Zeile. `actor_slots_truncated` kennzeichnet das Erreichen des Limits mit weiteren Kandidaten.

Für die Slotabfrage sind ausschließlich die nativen `PL####`-Einträge des SurvivorType-Enums zugelassen. `actor_type_unverified` kennzeichnet eine übersprungene unbekannte Typnummer oder den `Invalid`-Wert. Fehlt ein typgeprüfter SurvivorManager, bleiben die Slotabfragen aus. Bereits gelesene Kontexte sind weiterhin sichtbar.

`actor_contexts.active`, `.stash` und `.saved` stammen aus den Feldern `ActiveActorList`, `StashActorList` und `ActorGameSaveData.ActorContextList` des ActorManagers. Jeder beobachtete Kontext enthält Survivor-Typ, Eventmodus, Event-ID und Karten-ID. `saved` zeigt den gegenwärtigen Datenblock im Arbeitsspeicher. Pro Liste werden höchstens acht Einträge gelesen. `complete=true` setzt eine vollständig lesbare Liste mit gleicher Anzahl vor und nach der Abfrage voraus. Ein fehlender Besitzer, ein Lesefehler oder eine abgeschnittene Liste lässt weitere Kontexte offen. Ein Wechsel bei gleicher Anzahl kann zwischen Einzelabfragen unbemerkt bleiben.

Vor dem Eingang, während des natürlichen Storyevents und nach Rückkehr zur Steuerung die Zeitpunkte für denselben Survivor-Typ vergleichen. Ein leerer Slot kann weiterhin einen Kontext im Stash oder im Speicherdatenblock haben. Auch vollständig gelesene Momentaufnahmen belegen ausschließlich den Zustand am Abtastzeitpunkt. Die Wirkung einer zusätzlichen Figur auf Kamera, Eingabe, Story und Speichervorgang erfordert eine eigene Laufzeitabnahme.

Prefab- und Kontexteinträge teilen ein Budget von 64 Einträgen pro Sekunde. Die Sonde liest maximal acht FSM-Layer je Figur und 32 Layer insgesamt. `truncated` und `fsm_layers_truncated` kennzeichnen abgeschnittene Stichproben, `*_read_error` eine fehlgeschlagene Abfrage und `*_owner_unverified` eine unbestätigte Komponentenzuordnung.
