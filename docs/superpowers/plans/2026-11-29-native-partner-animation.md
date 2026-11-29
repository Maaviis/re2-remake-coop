# Native Partnerfigur und Bewegungsbanken

> **For agentic workers:** Use superpowers:subagent-driven-development or superpowers:executing-plans; verify each bounded change before integration.

**Goal:** Die Partnerdarstellung erhält die tatsächlichen nativen Bewegungsbanken des anderen Charakters; die vollständige native Gameplay-Instanz bleibt als eigenständiges Abnahmekriterium erhalten.

**Architecture:** Bestehenden Steam-Posenkanal und eigene Avatar-Motion weiterverwenden. Native dynamische Bankeinstellungen vollständig kopieren. Die tatsächliche aktive MotionList des Senders passend zu Bank-ID, Bank-Typ und Clipname beobachten und als begrenzten kanonischen Ressourcenpfad weitergeben. Beim Empfänger ausschließlich der Rollenfigur zugeordnete Ressourcen in die eigene Motion provisorisch laden und erst nach nativen Metadaten-, Node- und Phasenprüfungen bestätigen.

**Tech Stack:** RE2 TDB70, REFramework Lua, vorhandene Python-/Steam-Bridge, Lua54-/Python-Regressionen.

**Spec:** Nutzerauftrag zur vollständigen nativen Partnerfigur und Laufanimationen; [Integrationsbefund](../../project/NATIVE_ENGINE_INTEGRATION.md).

## Grenzen

- Nutzer bestätigt weiterhin: kein Spielstart und kein Computer Use. Keine neue E3-/E4-Evidenz behaupten.
- Keine neue Charakterauswahl, Save-/Fortsetzen-/Lobbyfreigabe oder konkurrierende UI.
- Die native Player-/Npc-/Actor-Registrierung und deren Entfernung müssen vor einem aktiven Partner-Spawn objektgenau isolierbar sein. Die untersuchten APIs allein belegen das nicht. Kein Verbraucher-Spawn durch unbewiesene Awake-Hooks.
- Bei falscher Ressource oder unsicherem Abbau die letzte bestätigte Animation erhalten oder ausschließlich den eigenen Avatar entsorgen. Keine Mutation des lokalen Players, seiner Motion oder globaler Survivorregister.
- Ressourcenpfade nur aus tatsächlich beobachteten installierten MotionList-Holdern. Tests verwenden ausdrücklich synthetische Pfade.

## Aufgaben und Nachweise

- [x] Native Prefab-, Puppet-, Actor-/Npc- und Registrierungsgrenzen direkt an TDB und vorhandenen Primärquellen prüfen.
- [x] Verlust der acht DynamicMotionBankBase-Einstellungen mit scheiternder Regression festhalten und Kopien samt Readback reparieren.
- [x] Optionales `motion.list` strikt validieren und vom Beobachter über Host-/Gastkanal bis zum tatsächlichen Lua-Verbraucher erhalten.
- [x] Native Listenquelle passend zum aktiven Clip lesen; positive Cachetreffer am tatsächlichen Slot und Ressourcenpfad erneut prüfen.
- [x] Fremde Rollenpfade, mehrdeutige Banken, neue Ressourcen nach Budgetende und unvollständige native Signaturen ablehnen.
- [x] Ressource provisorisch anhängen; falsche Clips, fehlende Typrücklesung und alte Default-Bankbestätigungen durch Regressionen trennen.
- [x] Native Slot-/Property-/Holder-Rücklesung und Rücknahme absichern; bei unsicherem Ergebnis keine weiteren Motion-Schreibzugriffe.
- [x] Abschließendes unabhängiges Review; 608 Python-Tests und 44 Lua-Dateien erfolgreich, einschließlich der gemeldeten Gegenproben.
- [ ] Windows-Build, Prüfung des exakten ZIPs und gesicherte lokale Installation bei geschlossenem RE2.
- [ ] E3/E4 für konkrete installierte Gegenfigur-Ressourcen, sichtbare Glätte, Waffen-/Raumwechsel und Aufräumen.
- [ ] Vollständige native Partnerinstanz einschließlich Kollision, Controller und sicherer Registrierungslebensdauer implementieren und nativ abnehmen. Dieser Punkt wird durch die Bewegungsreparatur nicht als erledigt gewertet.

## Zuständigkeiten

`gpt-6.2-astra/high`: native Registrierungsanalyse, Reparatur der Bankkopien und unabhängiges Review des Gesamtpfads. `gpt-6.1-sol/medium`: Python-Validierung und unveränderte Weitergabe. `gpt-6.2-sol/high`: kritische Gegenproben und Reparatur des provisorischen Empfänger-Lifecycles. Koordinator: native Listenquelle, Lua-Sende-/Verbraucherpfad, Avatarintegration, Paketprüfung und Lieferung. Alle Rollen wurden tatsächlich als native Subagents aufgerufen; keine zweite konkurrierende Figurenarchitektur angelegt.
