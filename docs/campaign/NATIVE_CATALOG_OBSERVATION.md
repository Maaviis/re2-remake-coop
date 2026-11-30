# Nativen Katalog vor Fortsetzen beobachten

Dies ist eine getrennte Diagnose für Speichern und Fortsetzen, keine neue
Verbraucherfunktion. Main-Basis `09b98b3`; am 29. November zusätzlich #183 mit
Kopf `c8ba958` geprüft. Sasha entscheidet über gemeinsame Übergänge und
Integration. Der Vorschlag für MVC-Continue bleibt in #182.

Der historische E3-Vergleich auf `873368c` zeigt nach einem bestätigten Import
bei synthetisch anderer Kontohülle keine Referenz aus
`SaveDataManager.getSaveFileDetail(1, 0)`. Der erste fehlende Übergang für den
MVC-Gast ist weiterhin: angepasste Hostdaten werden im Gastprozess als echter
nativer Slot erkannt. Der vorhandene Byteanbieter fehlt. Diese Diagnose soll
zuerst bestimmen, welche echten Lese-/Metadatenoperationen beim Katalogaufbau
stattfinden; sie ersetzt keine Bytes und erzeugt keine Steam-Callbacks.

## Bestandteile und Grenzen

- [Eigenständiger Beobachter](../../network/native_catalog_observer/README.md):
  unveränderte Read-/Metadatenkerne aus #128, Commit `014d655`, mit Herkunft
  pro Datei. Elf Dateien sind unverändert, zwei Testfixtures ausdrücklich
  angepasst. Eigener Wrapper mit expliziter Aktivierung, Prozess-/Modulprüfung,
  bereits aktivem Schreibschutz, lebenslang gebundener DLL und gedrosselter
  atomarer Veröffentlichung. Keine Aufnahme ins Verbraucherarchiv.
- [Titel-Testtreiber](../../tests/re2_coop_catalog_read_probe.lua): verlangt
  frischen nativen Schreibschutz und vererbte Dateisperren desselben Prozesses
  und Schutzlaufs. Ein vorbereitetes, dauerhaftes Versuchsmerkmal muss vor dem
  Aufruf auf `attempted` geschrieben und zurückgelesen werden. Ein Lua-Neuladen
  kann den Auftrag nicht wiederholen.
- [Lua-Regressionssuite](../../tests/test_native_catalog_read_probe_lua.lua):
  simulierte geschützte Titelzustände und native Methoden. Diese Suite ist E2;
  sie startet weder RE2 noch Steam. Fünf native CTests prüfen den separaten
  Beobachter einschließlich Datenschutz- und Fehlerfällen. Die Windows-CI
  baut und prüft ihn zusätzlich zum bisherigen Verbraucherpaket.

Der Treiber ruft ausschließlich die Katalogerneuerung auf. Er gibt keine
Spiel-Lade-, Speicher-, Menü- oder Peer-Anforderung aus. Der Beobachter ändert
Vtable-Einträge für die weitergeleitete Diagnose und schreibt Status-JSON;
er verändert keine Save-Puffer oder Schreibdelegaten. Die ursprüngliche
Schreibschutz-DLL und die OS-Sperren bleiben unabhängig.

## Vertrag des isolierten Supervisors

Vor jedem Lauf: kein anderes RE2, passende App-/Build-/Framework-Versionen,
Steam Cloud für RE2 deaktiviert, vollständige geprüfte Originalsicherung.
Nur ein eigenes Testverzeichnis verwenden. Originalprofil atomar in den
bestehenden gesicherten Sitzungsbereich verschieben, Identitäten und Hashes
festhalten und Originale schreibsperren. Die aktive Testkopie ist der native
`win64_save`-Pfad. Kein Verbraucher-Koop-Ordner oder neuer Starter entsteht.

Nur den geprüften Schreibschutz und den Diagnosebeobachter laden, keine
Verbraucher-Bridge und keine konkurrierenden Interzeptoren. Schutzlauf über
`RE2_COOP_SAVE_GUARD_RUN_ID` vor Prozessstart setzen. Geprüfte Dateisperren und
ACL vor der Prozesserzeugung erwerben und bis zu dessen Ende halten. Der
1-%-Audiowächter muss bereits vor dem Start bereit sein; den Wert zurücklesen.
Alle Hook-Anbindungen im seriellen REFramework-Updatepfad durchführen.

Der Supervisor erstellt vor Veröffentlichung der Testkonfiguration
`native_catalog_probe_attempt.json` mit `phase="prepared"`, danach
`native_catalog_probe_config.json`. Beide enthalten:

| Feld | Bedeutung |
| --- | --- |
| `schema` | 1 |
| `id` | zufällige 32-stellige Kleinschreibungs-Hexkennung des Schutzlaufs |
| `game_pid` | tatsächlicher eigener RE2-Prozess |
| `slot` | gewünschter logischer Katalogslot, im ersten E3-Versuch 0 |
| `profile_case` | `host-native-control`, `guest-empty-model` oder `foreign-envelope-control` |
| `expected_present` | nur bei `host-native-control` wahr |
| `source_digest` | vorab geprüfte Hashbindung der tatsächlich bereitgestellten Testdateien |

Der Versuchsmarker enthält zusätzlich `phase`. Seine vorbereitete Fassung
wird nicht nachträglich neu erzeugt. Der Supervisor veröffentlicht separat
den frischen schema-1-Beleg `re2_coop_protected_launch.json` mit Quelle
`inherited_save_locks`, App 883710, Build 11636119, PID, Schutzlauf,
`active=true` und tatsächlicher positiver Sperranzahl.

Nach dem Lauf: eigenen Prozess beenden, vererbte Handles auslaufen lassen,
ACL-Rücksicherung prüfen, Originalprofil mit identischer Verzeichnisidentität,
Bestand und Bytes zurückstellen. Den unmittelbar vor diesem Lauf gesicherten
Steam-Dateicache wiederherstellen und nach Beruhigung erneut vergleichen.
Unbekannte Dateien oder fehlgeschlagene Prüfungen verlangen einen kontrollierten
Abbruch mit erhaltenem Rücksicherungsbeleg. Keine ungeprüfte rekursive Löschung.

## Beobachtungsfenster und Auswertung

Der Titel muss vollständig geöffnet und ohne Spieler, laufenden Load,
Szenario-/Schwierigkeitsauswahl oder Speicheraktivität sein. Die native
SaveService-Instanz muss im normalen Mount `./win64_save` und im Zustand 1
stehen. Identitäten von Manager, Flow, Titel, GUI und PlayerManager bleiben
intern an denselben Versuch gebunden; Adressen werden nicht exportiert.

Erst nach mindestens 2000 ms ruhigen Zählern bei steigenden unabhängigen
Beobachtersamples erfolgt genau ein `SaveService.updateSaveFileDetailTbl(0)`.
Synchrone Read-Zähler zählen zur Ruheprüfung, auch wenn keine Read-Trace-Sequenz
entsteht. Ein Schutz-, Quellen-, Konfigurations- oder Kontextverlust nach dem
Aufruf beendet den Versuch; er löst keine Wiederholung aus.

Der Bericht trennt `native_catalog_pending`, `native_catalog_accessible` und
`observer_read_pending`. `waiting_reason` benennt die native ausstehende
Kataloganfrage oder ausstehende Beobachter-Leseanfragen auch bei einem
unveränderten Beobachtersample. Die bestehenden Sperrbedingungen bleiben dabei
erhalten; diese Angaben dienen der Bestimmung des ersten blockierenden Schritts.

`preflight.title_state` ergänzt den rein lesenden `TitleFlow.get_StateValue` aus
dem vorhandenen Titel-Trace: `available`, bei Erfolg der ganzzahlige `value` und
optional ein passender statischer Enumname. Es werden höchstens 128 Felder und
96 Zeichen pro Name betrachtet. Ein nicht lesbarer Getter oder Enumname erzeugt
keinen Titeleinstieg und ändert keine Zulassung. Ein beobachteter Zustandsname
belegt den aktuellen Enginezustand, nicht dessen Ursache oder die sichere Wirkung
eines späteren Zustandswechsels.

Die Feldliste kann als Lua-Tabelle oder als indexierbares Userdata vorliegen.
Der gepinnte [REFramework-Binder](https://github.com/praydog/REFramework/blob/d1461375aee4ec3f313170f8eaad12064eb542d9/src/mods/bindings/Sdk.cpp#L1814-L1821)
gibt einen C++-Vektor zurück; [Sol beschreibt solche Container als Userdata](https://sol2.readthedocs.io/en/latest/containers.html).
Beide Formen werden begrenzt gelesen. Der zusätzliche E2-Fall mit tatsächlichem
Lua-Userdata scheiterte zuerst am Tabellenfilter und besteht nach dessen Korrektur.
Der native Lauf beobachtete die Listenform selbst nicht; ein fehlender Name wird
daher nicht allein als Beweis dieser Ursache ausgegeben.

Nach Ende einer ausstehenden Kataloganfrage wird die erwartete Slotreferenz
an getrennten Zeitpunkten bestätigt. Eine zwischendurch erneut ausstehende
Anfrage oder nicht verfügbare Tabelle verwirft vorherige Vergleichsproben,
auch zwischen zwei Veröffentlichungen des nativen Beobachters. Terminale
Belege werden nicht durch weitere Frames künstlich frisch gehalten.

Die Ausgabe unterscheidet eine stabile Referenz ohne beobachtete Speicher-I/O,
eine begrenzte qualifizierte Lese-/Metadatenbeobachtung und einen wegen
Korrelation, Kapazität oder fehlenden Ereignissen nicht eindeutigen Verlauf.
Die beiden Ereignisfamilien haben getrennte Sequenzen. Die Ledger sind begrenzt
(64 retained Read-Schlüssel, je 128 Ereignisse); daraus entsteht keine globale
Ordnung oder alleinige Kausalitätsbestätigung. Ein symbolischer Dateiname
`slot021` ist kein Beleg für den logischen Katalogslot 21 oder 0.

Erster geplanter Vergleich: derselbe historische native Slot-0-Dateisatz,
anschließend nur Systemdaten ohne Szenariosave, anschließend eine konsistente
synthetisch fremde Kontohülle. Das bleibt ein echtes Konto mit modellierten
Gastvoraussetzungen. E3 erfordert eigene reale Laufbelege; E4 benötigt zwei PCs
und verschiedene Steam-Konten. Diese Diagnose enthält keinen Gast-Byteanbieter
und beweist keinen gemeinsamen Continue-Ablauf.

## Review

Implementierungsauftrag: `gpt-6.1-sol / medium`, Rolle `implementation`, begrenzter
nativer Modulbereich. Unabhängiges Review: `gpt-6.2-sol / high`, Rolle
`second_opinion`, wegen Hook-Reihenfolge, Lebensdauer, Speicherschutz und
Aussagekraft der Messung. Das Review identifizierte unter anderem die nötige
Guard-first-Reihenfolge, DLL-Lebensdauer, übermäßige Veröffentlichung,
Snapshot-Frische, Wiederholungen nach Lua-Neuladen und falsche I/O-Zuordnung.
Die jeweiligen Bedingungen sind korrigiert und durch Fixtures abgesichert.
Vier Kernprogramme wurden unabhängig ausgeführt; die Lua-Suite wurde vom
Hauptagenten ausgeführt und vom Reviewer im Quelltext geprüft. Ein früherer
zusätzlicher `gpt-6.2-astra/high`-Aufruf für die inzwischen erledigte Menüdiagnose
scheiterte am Nutzungslimit und lieferte keine Befunde.

Die automatisierten Prüfungen bleiben E2. Drei abgegrenzte E3-Versuche und ihre
Abbrüche stehen im [Laufbericht](../../validation/native-catalog-coexistence-e3-2026-11-29.json).
Mit vollständiger aktueller Profilkopie sind Guard/Beobachter, 13 erfolgreiche
Leseabschlüsse ohne ausstehende Tickets, frische unabhängige Schutzveröffentlichung
und 1-%-Audio belegt. Originalprofil und Cache sind stabil rückgesichert.
Der erste noch fehlende Übergang ist das tatsächlich geöffnete native Titelmenü:
`title_open=false` führt kontrolliert zu `probe_preflight_timeout`; es gab keinen
Katalogerneuerungs- oder Ladeaufruf. Die Ursache dieses Zustands ist nicht bestimmt.
Der echte Katalogvergleich sowie Gastbereitstellung und E4 bleiben offen.

Der [zusätzliche passive E3-Lauf vom 30. November](../../validation/native-title-state-e3-2026-11-30.json)
beobachtet als letzten numerischen Titelzustand 1. Seine Zuordnung zu
`INITIALIZE` stammt aus einer getrennten älteren TDB-70-Aufzeichnung; der native
Lauf exportierte noch keinen Namen. Zwei Leseabschlüsse, null ausstehende Tickets,
kein im Guard abgefangener SDK-Schreibaufruf und geprüfte Rücksicherung ersetzen
keinen Ursachen- oder Katalognachweis. Die Vorprüfung endet weiterhin vor jeder
Katalogerneuerung, solange das normale Titelmenü nicht geöffnet ist.

Den privaten Supervisor und Audiowächter bearbeitete `gpt-6.1-sol/medium`;
`gpt-6.2-sol/high` prüfte Rücksicherung, Prozesslebensdauer, Frische und Aussagekraft
unabhängig. Acht temporäre Fehlerfallgruppen und die lesende vollständige
Profilkontrolle bestanden bei beiden Ausführenden. Die unabhängige Prüfung
startete selbst kein RE2. Der Bericht enthält die exakten getesteten Artefakthashes;
private Kennungen, Savebytes und SDK-Rohlogs bleiben lokal.
