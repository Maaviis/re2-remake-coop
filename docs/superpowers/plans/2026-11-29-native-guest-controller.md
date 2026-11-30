# Nativen lokalen Gastcontroller integrieren

> **For agentic workers:** Use superpowers:subagent-driven-development or superpowers:executing-plans; verify each step before proceeding.

**Goal:** Der Gast erhält beim neuen Kampagnenstart den echten nativen Controller der Gegenfigur innerhalb der Geschichte des Hosts.

**Architecture:** Der vorhandene `new_game`-Treiber behält seine Titel-, Rollen- und Startfreigabe. Nach `setupNewGame` und vor `TitleFlow.FINALIZE` wählt ausschließlich die bestätigte lokale Gastrolle `MainFlowManager.LoadSurvivorType`. Native Eingabe, Kamera, Physik, Animation und Inventar bleiben Eigentum des lokalen RE2-Players. Es entsteht kein zusätzlicher globaler Player-/Npc-Slot auf demselben PC.

**Tech Stack:** RE2 TDB70, REFramework Lua, vorhandene lokale Steam-Bridge und Lua-/Python-Regressionen.

**Spec:** Nutzerauftrag vom 29. November 2026; [Native Engine Integration First](../../project/NATIVE_ENGINE_INTEGRATION.md), [AGENTS.md](../../../AGENTS.md).

## Grenzen und Review-Schwerpunkte

- Keine Computerbedienung oder RE2-Laufzeitprüfung in diesem Auftrag; aktuell ist kein Spieltest möglich.
- Keine neue Spielstandkopie, Koop-Ordnerbindung oder Änderung an Maavis Fortsetzen-/Katalogpfad in PR #190/#182.
- Hostgeschichte und Schwierigkeit bleiben gleich. Survivor-Enum `1` ist Claire; nativer PlayerType ist dagegen `1000`.
- Host, Einzelspieler und Legacy-Belege dürfen keine neue Figurenauswahl bekommen.
- Verlorene Rolle, anderer Titel oder abgelöster Start dürfen keine Auswahl beziehungsweise Freigabe bewirken. Keine Spielergetter mitten in nativen Lade-/Kameraabläufen ergänzen.
- Ein geladener Player allein bestätigt noch nicht die richtige native Condition und deren Controller. Rücklesung erst nach der bisherigen nativen Ladebereitschaft.
- Historische isolierte Läufe belegen die native Gegenfigur in beiden Geschichten auf E3; sie belegen weder diesen neuen Integrationsstand noch einen zweiten echten PC.

## Umsetzung und Nachweis

### 1. Nativer Einstieg

Dateien: `reframework/autorun/re2_coop/new_game.lua`, gegebenenfalls ein eng begrenztes Hilfsmodul; `tests/test_new_game_lua.lua`.

- [x] Vorhandene native Metadaten und historische Laufzeitbelege prüfen.
- [x] Regressionen für beide Geschichten, Host-/Legacy-Isolation, Abbruch, falsche Figur und fehlenden Controller zuerst scheitern lassen.
- [x] Gastauswahl titel- und rollengebunden anwenden; vorhandene Freigabe-, Zeit- und Speicherschutzbedingungen erhalten.
- [x] Dieselben Tests und betroffene Lua-/Bridge-Regressionen ausführen: 603 Python-Fälle und 43 Lua-Dateien bestanden.

### 2. Bestehende Gameplay-Anschlüsse

- [x] Beobachter, Body-/Animationsauswahl und Inventarcode auf Leon-Annahmen prüfen.
- [x] Bestätigt: Beobachter erfasst beide Figuren; Storybereich bleibt die Hostgeschichte. Inventarwire überträgt keine Survivor-Eigentümerschaft.
- [x] Offen festgehalten: Renderer kopiert lokale Motion-Banks; Gegenfigurclips sind damit nicht garantiert. Waffenmodellkanal unterstützt VP70. Unterschiedliche Inventarlayouts werden sicher zurückgestellt.
- [x] Diese Grenzen im Integrationsbericht und der nativen Abnahme ausdrücklich erhalten; keine unbelegte Ressource und keinen lebenden Inventory-Reload einführen.

### 3. Review und Testpaket

- [x] Unabhängiges Review durch `gpt-6.2-sol/high`; Titelbesitz, frische Controllerprüfung und Same-Tick-Regression korrigiert und erneut geprüft.
- [ ] Relevante und vollständige automatisierte Prüfungen, Windows-Build und Prüfung des entpackten Pakets.
- [ ] Fokussierter Commit im vorhandenen Branch/PR, versioniertes ZIP, gesicherte lokale Installation nur bei geschlossenem Spiel und vollständiger Dateivergleich.
- [ ] Neue E3-/E4-Abnahme offen ausweisen. Kein Merge als bestätigter spielbarer Stand vor der notwendigen Laufzeitabnahme.

## Tatsächliche Modellaufteilung

`gpt-6.2-astra/high` untersucht und implementiert den nativen Titel-/Controllerübergang wegen der früheren Ladeprobleme. `gpt-6.1-sol/medium` prüft unabhängig die vorhandene Bewegungs-, Darstellungs- und Inventaranbindung lesend. Der Koordinator bewertet die Belege, prüft den Änderungssatz und baut beziehungsweise installiert das Paket. Das abschließende unabhängige Review wird mit seinem tatsächlichen Ergebnis ergänzt.
