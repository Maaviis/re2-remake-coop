# Nativer Gastcontroller: Abnahme eines neuen Kampagnenstarts

Diese Prüfung betrifft **Neues Spiel**. Der Gast soll einen eigenen nativen
RE2-PlayerController mit der Gegenfigur erhalten. Die Geschichte und die
Schwierigkeit gehören weiter dem Host. Der Fortsetzen-/Checkpoint-Pfad ist
nicht Bestandteil dieser Änderung. Die sichtbare Partnerfigur auf dem jeweils
anderen PC verwendet weiterhin den bestehenden Bewegungsrenderer.

## Vorbereitungen

Auf beiden PCs denselben ZIP-Hash und `re2-coop/build-info.json` vergleichen.
Geschlossene Spiele, gesicherte Moddateien und isolierte RE2-Testprofile mit
geprüfter Wiederherstellung verwenden. Der Verbraucherstart erstellt und
prüft keinen separaten Koop-Ordner. Private Originalspielstände bleiben
außerhalb dieses Tests. Den optionalen synchronisierten Skip zunächst
deaktiviert lassen; die Intros vollständig ansehen.

## Getrennte Durchläufe

| Auswahl des Hosts | Nativer Player des Hosts | Nativer Player des Gasts | Gemeinsame Geschichte |
|---|---|---|---|
| Leon, erster Durchlauf | Leon | Claire | Leon A |
| Claire, erster Durchlauf | Claire | Leon | Claire A |

1. Beide starten RE2 regulär über Steam. Host erstellt eine private Lobby;
   Gast tritt bei. Der Host wählt Neues Spiel und die Schwierigkeit. Beide
   setzen ihre Bereitschaft, der Host startet.
2. Nach vollständiger Wiedergabe der Intros müssen beide denselben
   Spielabschnitt erreichen. Eigene Figur, Kamera und lokal gehaltene Waffe
   auf beiden PCs festhalten. Ein korrektes Partnermesh allein bestätigt
   keinen nativen Gastcontroller.
3. Nur der Gast geht, läuft, stoppt, dreht die Kamera und zielt; der Host
   bleibt stehen. Dann dieselbe Folge nur mit dem Host ausführen. Keine
   lokale Figur darf der Eingabe des anderen folgen. Beide Spieler müssen
   weiterhin ihre eigene Kamera bedienen können.
4. Den Tankstellenladen nacheinander betreten. Nach der nativen Szene
   Bewegung, Kamera und Zielfunktion erneut einzeln prüfen. Die Gastfigur
   darf nicht zur Storyfigur zurückwechseln. Die Storyauswahl bleibt auf
   beiden PCs dieselbe Auswahl des Hosts.
5. Partnerdarstellung separat beurteilen: Body, Kopf, Haare, Stand, Gehen,
   Laufen, Übergänge und Waffenhaltung. Ein lokaler nativer Lauf bestätigt
   keine flüssige Partneranimation auf dem anderen PC.
6. Munition und konkrete Waffen vor und nach dem ersten Gast-Inventarangebot
   protokollieren. Bei unterschiedlichen nativen Slotlayouts kann die
   bestehende Inventaranwendung `equipment_layout_requires_campaign_load`
   melden. Das ist offen; nicht durch erneutes Laden eines lebenden
   Inventory-Datensatzes oder durch eine fingierte Bestätigung umgehen.
7. Einen Kampagnenstart vor dem Weltladen durch Lobbyverlassen abbrechen.
   Nach tatsächlicher Rückkehr des nativen Titelmenüs explizit neu starten.
   Danach die Rollen tauschen und beide Geschichten erneut prüfen. Keine
   alte Gastauswahl darf den neuen Host oder Einzelspieler beeinflussen.
8. Spiel regulär beenden. Native Spielstände und Wiederherstellbarkeit
   prüfen. Bei Crash oder neuem Lade-/Kamera-Stillstand den ersten
   abweichenden Übergang, Rolle und Uhrzeit festhalten und die weiteren
   Versuche mit diesem Kandidaten stoppen.

## Evidenzgrenzen

Die automatisierten Prüfungen simulieren native Getter/Setter, Rollenverlust,
Titelwechsel, Auswahlrücklesung und fehlende beziehungsweise falsche
Controller-Zuordnung. Der Beobachtertest prüft für beide Geschichten und
Rollen den tatsächlichen Body-/Clip-Mitschnitt bei unveränderter Hoststory.
Diese Prüfungen emulieren weder native Physik noch Kameras, Interaktionen,
Gegner oder Waffenaktionen.

Historische isolierte Versuche zeigten native Claire in Leon A und nativen
Leon in Claire A samt eigener kontrollierter Bewegung. Sie sind E3 für den
damaligen Auswahlversuch. **Der neue integrierte Kandidat ist zunächst E2**;
seine E3- und E4-Abnahme stehen aus. In diesem Arbeitslauf wurde RE2 nicht
gestartet und kein vorhandener Spielstand geändert.

Nicht als fertig ausgeben: zusätzliche vollwertige native Remote-Instanz
auf dem Host-PC, garantierte Gegenfigur-Motion-Banks, andere Waffenmodelle
als VP70, vollständige Inventarlayoutübernahme, gemeinsame Gegner-KI und
Treffer, native gemeinsame Tür-/Storyaktionen. Drei erfolgreiche vollständige
Läufe desselben Builds auf zwei PCs bleiben Voraussetzung für Known-Good.

## Ergänzung: echte Laufbank-Ressourcen der Partnerdarstellung

Die neue Animationsanbindung ist weiterhin E2. Bei einem später erlaubten
Spieltest auf beiden PCs dieselbe Folge ausführen: stehen, gehen, laufen,
anhalten, zielen und erneut gehen. Zuerst Gast, dann Host bewegen; danach
beide gleichzeitig in unterschiedliche Richtungen. Beide Geschichten und
die Tankstellen-Eingangsszene getrennt prüfen. Die eigene Kamera und native
Steuerung müssen unabhängig bleiben.

Die Partnerfigur muss dabei Body, Kopf und Haare behalten und die tatsächliche
Laufanimation zeigen. Waffenwechsel und einen neuen Bereich separat testen.
Bei `motion_list_pending`, `motion_list_resource_pending`,
`motion_list_unavailable` oder `motion_list_clip_mismatch` Rolle, Uhrzeit,
vorige und neue Aktion festhalten. Ein fehlgeschlagener Ressourcenwechsel
darf keine falsche Animation bestätigen oder eine fremde Spieler-Motion
verändern. Eine bereits bestätigte Figur soll während einer fehlenden neuen
Animation ihre Position weiter darstellen, soweit die native Rücklesung
gültig bleibt.

Bei einer anderen Ressource für dieselbe bereits bestätigte Bank-ID und
denselben Typ hält der aktuelle Kandidat konservativ die vorige Animation.
Das ist ein offener Ersetzungsfall. Erst reale Quellenfolgen können belegen,
welche Listen gemeinsam aktiv sein dürfen. Ein grün durchlaufender Test mit
synthetischen `.motlist`-Namen ist kein Nachweis vorhandener RE2-Ressourcen.

Lobbyverlassen, Wiedereintritt und reguläres Beenden prüfen die Entfernung
der ausschließlich eigenen visuellen Instanz. Diese Abnahme bestätigt keine
zusätzliche native Kollision, Gegnerinteraktion, Schadensinstanz oder eigene
Remote-Spielerphysik. Für die vollständige native Partnerfigur bleibt der
getrennte Registrierungs-/Controller-Versuch erforderlich.
