# Eigener nativer Kollisionskörper: isolierte Vorschau

Der Adapter `owned_character_controller.lua` erzeugt einen echten nativen
`via.physics.CharacterController` ausschließlich am frisch erstellten
`RE2CoopSoloPreview`-Objekt. Eine zusätzliche Survivor-/Player-/Npc-
Registrierung wird nicht angelegt. Der Originalspieler, dessen Controller,
Kamera, Eingabe und Spielstände bleiben außerhalb des Schreibbereichs.

Das Modul ist standardmäßig inaktiv. Auch F5 allein aktiviert keine Physik.
Die normale Kampagnen-Partnerdarstellung erhält damit noch keine Kollision.
Der vorhandene explizite Solo-Testmodus und dessen Bereitschaftsprüfung
bleiben Voraussetzung. Eine eingehende Netzwerkpose kann diese Probe nicht
einschalten.

## Implementierter Vertrag

Vor der ersten nativen Allokation werden sämtliche 40 verwendeten Methoden
auf deklarierenden Typ, Rückgabe, Parameter und Static-Flag geprüft. Die
Quelle liefert ausschließlich Kapselhöhe, Radius, Offset und Filterwerte.
Ein neues privates FilterInfo und eine neue eigene Component werden erzeugt.
Ein bereits vorhandener Controller am Vorschauroot wird nicht übernommen.
Aliasing zum lokalen Spieler sowie unklare Komponentenbesitzer werden
abgelehnt. Die Ressource des Kollisionsfilters wird anhand ihres tatsächlichen
Pfads geprüft, nicht anhand der Adresse eines Holder-Objekts.

Der Adapter deaktiviert seine eindeutig eigene Komponente vor der
Konfiguration. Geometrie und Filter werden nach Aktivierung und einem
einmaligen initialen `warp()` erneut gelesen. Weitere manuelle Warps oder
`updateManual`-Aufrufe erfolgen nicht. Der normale Engine-Update liefert
Position, OriginalPosition, SystemUpdateFrame und drei Kontaktzähler. Root,
Originalspieler und Szene werden vor und nach der Beobachtung geprüft.

Die Vorschau folgt weiterhin über den vorhandenen Transform-Pfad der
beobachteten Spielfigur. Das ist **kein bewiesener nativer Bewegungsmotor mit
Wandauflösung**. Auf CharacterController wurde keine unabhängige Move- oder
Velocity-Anforderung gefunden. CharacterHandler besitzt Positionsmethoden,
aber deren isolierte Initialisierung mit Motion/IK/GroundFixer ist offen.
Ein nativer Capsule-Sweep wäre ebenfalls nur eine Abfrage, keine fertige
Controller-Bewegung. Diese Grenze wird nicht durch Kontaktzähler verdeckt.

Abbau: erst die eindeutig eigene Komponente deaktivieren und entfernen,
danach den Vorschauroot zerstören. Kann der Komponentenabbau nicht sicher
belegt werden, übernimmt die vorhandene Factory den Abbau ihres eigenen
Roots. Eine fremde oder nicht eindeutig zugeordnete Komponente wird nicht
verändert. Nach einem Fehler ist eine neue ausdrückliche F5-Anforderung
nötig; automatische Wiederanlage unterbleibt.

Auch interne Renderer-Abbrüche rufen die Komponentenbereinigung vor dem
Rootabbau auf. Ein Fehler beim Entfernen eines Mesh-Childs verhindert den
Rootabbau nicht. Bereits erfolgreich angeforderte Zerstörungen werden bei
einem Retry nicht nochmals gesendet; fehlgeschlagene Schritte bleiben
ausdrücklich unbestätigt. Währenddessen sind weitere Transform-Updates
gesperrt. Alte Kontaktwerte werden nicht als laufende Probe weiter angezeigt.

## Späterer isolierter E3-Versuch

In diesem Entwicklungsdurchlauf wurde RE2 nicht gestartet und keine
Testkonfiguration in Sashas Spiel angelegt. Erst bei später erlaubtem
Spieltest mit geprüfter Sicherung und isoliertem Testprofil vorgehen:

1. Im bereits vorhandenen geschützten Solo-Testmodus bis zum freien Gameplay
   gelangen. Die normale Zweispielerlobby ist nicht der Einstiegsweg dieser
   Probe. Bei geschlossenem RE2 ausschließlich im isolierten Testprofil
   `reframework/data/re2_coop_native_collision_preview.json` anlegen:

   ```json
   {"schema":1,"enabled":true}
   ```

2. Nach dem nativen Intro und im freien Spiel F5 drücken. Zuerst muss die
   eigene Vorschaufigur sichtbar werden. Danach wird genau eine eigene
   Controller-Komponente angelegt. Die zusätzliche Anzeige benennt rohe
   Engineframes und Kontakte ausdrücklich als unbestätigt.
3. Unbehinderten Kontrollweg, Boden und Wand getrennt testen. Angeforderte
   Transform-Position, native Position und OriginalPosition vergleichen.
   Auf fortgeschrittene Engineframes achten. **Ein Framewechsel oder ein
   Kontakt allein ist kein Bestehen der Wandblockierung.** Auch ein einfach
   durch die Wand teleportierender Controller ist ein fehlgeschlagener
   Bewegungstest.
4. Interaktion zwischen Vorschaukapsel und lokalem Spieler separat prüfen.
   Der kopierte Filter kann Selbstkollision ausschließen. Aus Weltkontakten
   folgt keine bestätigte Spieler-zu-Spieler-Kollision.
5. F5 erneut drücken, pausieren, den Bereich wechseln, den Solo-Modus
   verlassen und regulär beenden. Es darf kein unsichtbarer Kollisionskörper
   zurückbleiben. Bei unklarem Abbau oder Enginefehler die Probe stoppen.
6. Bei geschlossenem Spiel die Testdatei entfernen und die Sicherung des
   isolierten Profils samt Wiederherstellung prüfen. Für eine aktive
   Kampagnenintegration zuerst diese Ergebnisse auswerten.

## Evidenz

Native Schnittstellen E1, Modul und Vorschauanbindung E2. Die Regressionen
prüfen falsche ABI vor Allokation, Aliasobjekte, fremde Komponenten, verlorene
Szene, verspäteten Quellenwechsel, nachträglich geänderte Filter,
Setterteilfehler und kontrollierten Root-Fallback. Es gibt weder eine neue
E3-/E4-Abnahme noch eine bestätigte vollständige native Partnerfigur.
