# Minimum Viable Coop (MVC)

Maßstab für eine Freigabe ist eine gemeinsam spielbare Kampagne auf zwei PCs. Die erste Abnahme umfasst Lobbybeitritt, identischen Kampagnenstart, Bewegung beider Figuren, sichtbaren Mitspieler, native Szenen und die Rückkehr zur Steuerung. Zusätzliche Funktionen mit wiederkehrenden Blockern vereinfachen oder entfernen. Umfang und Testergebnisse pro Build ausweisen.

Native Engine Integration First gilt für die weitere Umsetzung. Vorhandene native Charakter-, Motion-/FSM-, Equipment-, Licht-, Audio-, Gegner- und Interaktionssysteme zuerst untersuchen und wiederverwenden. APIs in der tatsächlichen RE2-Version prüfen. Ein TDB-Eintrag belegt die Schnittstelle auf E1. Das Verhalten einer zusätzlichen Instanz verlangt eigene Laufzeitevidenz. Player-/NPC-Registrierung, Kamera, Eingaben und bestehende Storyfiguren bei Prefabversuchen getrennt prüfen. Der konkrete Integrationsstand und die nächsten isolierten Versuche stehen in [docs/project/NATIVE_ENGINE_INTEGRATION.md](docs/project/NATIVE_ENGINE_INTEGRATION.md).

Native Methoden benötigen passende Empfängertypen und verifizierte Signaturen. Protokollfixtures müssen den tatsächlichen nativen Beleg abbilden. Lobbyauswahlrevision und Steam-Mitgliedschaftsrevision in Regressionen bewusst unterscheiden. Ein neuer lesender Weltkanal darf keine alte HP-/Hit-Autorisierung aktivieren oder bei Diagnoseverlust die Kampagnenfreigabe entziehen. Storyfreigaben vor dem nativen Auslöser prüfen. Laufende Kamera- und Ladeabläufe bleiben frei von Partnerschranken.

Der Host besitzt den Kampagnenfortschritt. Der normale Steam-Start verwendet die nativen lokalen RE2-Spielstände des Hosts. Im Verbraucherpaket darf der Spielstart auf keinem PC einen separaten Koop-Spielstandordner suchen, anlegen, prüfen oder freigeben. Der Gast startet mit der Auswahl des Hosts. Die Freigabe benötigt auf beiden Seiten eine aktuelle Beobachtung derselben Spielwelt. Private Gastspielstände müssen bei Verbindungsverlust geschützt bleiben.

Bei einem synchronisierten Skip bedient ausschließlich der Host die native Überspringen-Funktion. Der Gast folgt dem bestätigten Ende genau dieser Szene im selben Startversuch. Der Nachweis für eine erfolgreiche Zwei-PC-Abnahme umfasst Bild, Ton und selbständige Steuerung auf beiden PCs. Jede dieser Verhaltensänderungen erhält eigene Regressionstests und eigene Commits. Ein gemeinsames Testpaket ist möglich.

## Entwicklungsregeln während der Stabilisierung

Der Dev-Lead koordiniert die Abnahme mit Maavi. Für Laufzeitänderungen gilt während des Feature-Freeze die Reihenfolge Lobby, Kampagnenstart, native Zwischensequenzen, optionaler synchronisierter Skip. Der Stabilitätsplan und die Testmatrix liegen in [docs/testing/STABILITY_RECOVERY.md](docs/testing/STABILITY_RECOVERY.md) und [docs/testing/TWO_PC_REGRESSION.md](docs/testing/TWO_PC_REGRESSION.md).

1. Vor der Änderung den exakten Build, die zuerst abweichende Rolle und den verlorenen Übergang bestimmen. Eine reproduzierbare Simulation als solche kennzeichnen. Eine Ursache im Live-Spiel braucht eigene Belege.
2. Einen Fehler je Commit bearbeiten. Abhängige Änderungen an Lobby, Netzwerk, Kampagnenfreigabe, Pause und Kamera jeweils mit dem Dev-Lead koordinieren. Während des Freeze neue Features zurückstellen.
3. Den ursprünglichen Fehler mit einem scheiternden Test festhalten. Nach dem Fix den gleichen Test, die bereits bestätigten betroffenen Funktionen und die Pakettests ausführen. Bestehende Assertions und Schutzbedingungen erhalten.
4. E0–E4, fehlgeschlagene Prüfungen und offene Abnahmen pro Build ausweisen. Zwei-PC-Ergebnisse zu einem alten Commit sind kein Nachweis für ein neues ZIP. Agenten dürfen bei der Runtime-Abnahme am ausdrücklich benannten Validierungspunkt anhalten.
5. Beide PCs verwenden dasselbe SHA-256-geprüfte Archiv. Vor Tests private Spielstände sichern, Wiederherstellbarkeit überprüfen und isolierte Profile verwenden. Nach dem Lauf die Originale mit der Sicherung vergleichen.
6. Einen Laufzeitfix erst nach der phasenspezifischen Abnahme integrieren. Bei einer neuen blockierenden Regression den betreffenden Kandidaten isolieren. Änderungen an einer unbestätigten Reparatur brauchen einen neuen, getrennt prüfbaren Befund.
7. Einen Known-Good-Eintrag erst nach drei erfolgreichen vollständigen Läufen mit demselben Build auf unterschiedlichen PCs und Steam-Konten erstellen. Commit, Archivhash, RE2-/REFramework-Versionen, geprüfte Matrixzeilen, Einschränkungen, Nachweise und geprüften Rückweg festhalten. Der synchronisierte Skip bleibt in einer freigegebenen Stabilitätsversion standardmäßig deaktiviert, solange Phase D offen ist.

## Automatische Modellwahl mit nativen Codex-Subagents

Der koordinierende Agent wählt bei jedem Auftrag selbst Modell, Reasoning-Stufe und Zuschnitt. Direkte Routinearbeit ohne Delegationsgewinn erledigt er selbst. Bei einer sinnvoll abgrenzbaren Teilaufgabe verwende die nativen Subagents mit den Rollen unter `.codex/agents/`. Die benannten Rollen legen Modell und Stufe fest. Für eine andere Stufe oder Modellwahl sowie auf Oberflächen ohne Rollenauswahl einen generischen Subagent mit expliziter Modell-ID, Stufe und dem Rollenauftrag verwenden. Bei isoliertem Kontext gehören Repositorypfad, Build, Ziel, relevante Belege, Schreibbereich und Abnahmekriterium in den Auftrag.

| Rolle | Modell | Ausgangsstufe | Einsatz |
|---|---|---|---|
| triage | gpt-6-luna | low | Suche und begrenzte Logauswertung |
| visual | gpt-6.1-terra | medium | Visuelle Befunde und Exploration |
| implementation | gpt-6.1-sol | medium | Produktive Änderung und Regressionstest |
| second_opinion | gpt-6.2-sol | high | Unabhängige Lösung oder Gegenprobe |
| critical_review | gpt-6.2-astra | high | Architektur, Netzwerk, Nebenläufigkeit und kritisches Review |

Maßgeblich sind die im aktuellen Client für Subagents angebotenen Modelle und Stufen. Bei einer geänderten Umgebung den Laufzeitkatalog prüfen (lokal auch `codex debug models`). Ist eine Wahl nicht verfügbar, eine unterstützte Alternative wählen und die Abweichung nennen. Für einfache Befunde genügt meist low. Für normale Implementierungen mit medium beginnen. Bei widerlegter Hypothese, wiederholtem Fehlschlag oder einem Risiko für Spielstände oder Sitzungsfreigabe mit den bisherigen Belegen gezielt auf high bzw. einen anderen Spezialisten eskalieren. Höhere Stufen brauchen eine konkrete offene Frage.

Wenn Delegation einen konkreten Nutzen hat, genügt gewöhnlich ein Subagent. Zwei parallel laufende Subagents sind für unabhängige Aufgaben vorgesehen. Pro Dateibereich gibt es einen Schreibverantwortlichen. Kritische Änderungen vor Integration möglichst durch ein anderes Modell prüfen lassen. Der Koordinator entscheidet über die Integration anhand von Diff, Regressionstest und der erforderlichen Laufzeitabnahme.

Für delegierte Arbeit im vorhandenen PR, Issue oder Abschlussbericht festhalten: Teilaufgabe, tatsächlich angeforderte Modell-ID und Stufe, Auswahlgrund, Ausführungsergebnis und verbleibende Evidenzlücke. Einen fehlgeschlagenen Aufruf als solchen ausweisen. Die Einrichtung gilt für Codex-Sitzungen, die die Projektanweisungen dieses Checkouts laden.
