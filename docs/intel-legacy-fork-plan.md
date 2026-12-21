# Plan: Intel Legacy Edition

## Umsetzungsstand

Die erste Quellimplementierung ist vorhanden:

- Deployment Target 12.0 für App und Tests
- unsignierter x86_64-Build über `scripts/build-intel-legacy.sh`
- SSE4.2-Baseline und Binary-Gates für Mindest-OS, Architektur, eingebettete Abhängigkeiten und AVX-Instruktionen
- vereinfachte Sheet-Präsentation und macOS-12-kompatible `onChange`-/Sleep-Aufrufe
- opt-in CPU-/OS-/RAM-/Initialisierungsdiagnose
- kleinere Legacy-Transferchunks und global begrenzte Dateiscan-Parallelität
- CI-Schritt sowie gezielter Konfigurationstest

Offen bleibt der Xcode-build und damit das tatsächlich erzeugte `.app`-Bundle. Dieser Schritt benötigt macOS mit Xcode; die aktuelle Linux-Entwicklungsumgebung bricht das Buildskript absichtlich mit einer klaren Fehlermeldung ab. Die reale Monterey-/Sandy-Bridge-Freigabe ist ebenfalls noch nicht durchgeführt.

## Ziel

Der Fork soll IBM Data Shift auf älteren Intel-Macs betreiben, wobei das primäre Referenzsystem ein Sandy-Bridge-Mac mit macOS Monterey 12 und begrenztem RAM ist. OCLP wird nicht vorausgesetzt oder besonders behandelt; die Anwendung muss sich wie auf einem normalen macOS-12-System verhalten.

Verbindliche Kompatibilitätsziele:

- CPU: `x86_64`, Intel Sandy Bridge oder neuer
- CPU-Basis: SSE4.2
- Kein AVX-, AVX2- oder AVX-512-Pflichtpfad
- macOS: 12.0 oder neuer
- Funktion mit kleinerem Speicherbudget, inklusive eines gezielten 2-GB-RAM-Tests
- Apple-Silicon-Verhalten der bestehenden Universal-Builds bleibt erhalten

`SIGILL` darf zunächst nicht automatisch auf eine AVX2-Instruktion zurückgeführt werden. Der in der Beschreibung genannte SwiftUI-Stack `SheetPresentationModifier.body(content:)` ist gleichzeitig ein plausibler Hinweis auf einen UI- bzw. Verfügbarkeitsfehler. CPU- und UI-Ursachen werden deshalb getrennt geprüft.

## Phase 0: Reproduzierbare Referenz und Diagnose

### Vor dem Ändern

1. Die gemeldete 1.4.1-Fassung und den aktuellen Stand jeweils auf einem Monterey-Sandy-Bridge-System starten und den vollständigen Crash-Report sichern.
2. Den Zeitpunkt des Absturzes als reproduzierbaren Schritt dokumentieren:
   - beim Öffnen des Hauptfensters,
   - beim ersten Welcome-Sheet,
   - beim Öffnen eines Resource-Sheets,
   - bei Migration-Setup, Detailansicht oder Architekturwarnung.
3. Mit `atos` und passenden dSYM-Dateien bestimmen, welche konkrete Instruktion und Swift-Funktion fehlschlägt.
4. Die Intel-Slice der betroffenen App prüfen:
   - `lipo -archs`
   - `vtool -show-build`
   - `otool -arch x86_64 -tvV`
   - Suche nach unerwarteten `AVX`, `AVX2`, `FMA`- und `AVX512`-Instruktionen

Das reine Vorkommen einer SIMD-Instruktion ist noch kein Fehler. Entscheidend ist, ob sie ohne Laufzeitprüfung bzw. außerhalb eines AVX-sicheren Dispatchpfads erreichbar ist.

### Diagnosemodus

Einen opt-in-Diagnosemodus ergänzen, ohne den normalen Logumfang oder die normale Startzeit zu beeinflussen:

- CPU-Modell und Prozessarchitektur
- Hardware-CPU-Features aus `sysctl`, insbesondere SSE4.2, AVX, AVX2 und AVX-512
- physischer RAM, aktiver Prozessorzähler und macOS-Version
- Rosetta-Status
- Deployment-Target-Buildnummer und Git-Revision
- letzte abgeschlossene Initialisierungsphase

Haupt-Dateien:

- `migrator/AppDelegate.swift`: Startphasen und Hardwarediagnose beim Launch
- `migrator/Controllers/MLogger.swift`: strukturierte, begrenzte Diagnoseausgabe
- `migrator/AppContext.swift`: Konfigurationsschalter für den Diagnosemodus
- `migrator/Model/`: kleines, testbares Hardware-/Build-Informationsmodell

Ein Abschlusskriterium dieser Phase ist, dass jeder reproduzierbare Crash mindestens einer initialen Phase und einem konkreten Oberflächenpfad zugeordnet werden kann.

## Phase 1: macOS 12 und Xcode/Swift-Baseline

### Build-Einstellungen

Die Projekt- und Testkonfiguration in `migrator.xcodeproj/project.pbxproj` auf `MACOSX_DEPLOYMENT_TARGET = 12.0` setzen. Danach alle Verfügbarkeitsdiagnosen des Compilers als Liste behandeln; nicht pauschal APIs durch `@available` verbergen, sondern jeweils einen echten Monterey-Fallback ergänzen.

Als erstes zu prüfen:

- moderne `onChange`-Überladungen in `CodeVerificationFieldView.swift`, `ScrollingTextView.swift`, `CodeVerificationView.swift` und `BrowserView.swift`
- aktuelle `alert`-, `sheet`- und `task`-Modifier
- `Task.sleep(for:)` in `AppDelegate.swift`
- Benutzung neuer Swift-Concurrency-Standardbibliothek trotz Swift 6
- alle `#available(macOS 26.0, *)`-Liquid-Glass-Pfade und ihre Fallbacks
- die macOS-13-Fallbacks in `AdvancedSelectionView.swift`, `Scene-Extension.swift`, `AppContext.swift`, `DeviceManagementHelper.swift` und `Utils.swift`

Die gewünschte Swift-Version ist dabei keine Kompatibilitätsgarantie: Falls Swift 6 bzw. die aktuelle Xcode-Version eine einfache macOS-12-Laufzeit nicht erzeugen kann, wird eine explizit dokumentierte ältere Toolchain-/Buildkonfiguration eingeführt. Diese Entscheidung erst nach einem echten Monterey-Buildtest treffen.

### Sheet-Risiken

Die drei überlappenden Sheet-Zustände in `migrator/MigratorApp.swift` zunächst zu einem einzigen Präsentationszustand vereinfachen. Vorbeugend:

- keine gleichzeitige Änderung mehrerer Präsentations-Flags,
- keine Zustandsänderung direkt während `body`-Berechnung,
- Sheet-Inhalte erst nach stabiler Fensterbindung präsentieren.

Danach die übrigen Sheet-Pfade inventarisieren und nach Risiko testen:

- `MigratorApp.swift`: Dokumente aus dem Menü
- `WelcomeView.swift`: Terms/Privacy beim ersten Start
- `MigrationSetupView.swift`: inkompatible Anwendungen
- `MigrationOptionView.swift`: Migration-Details
- `PartialMigrationBadgeView.swift`: Ausschlussregeln

Falls der Crash reproduzierbar ausschließlich in SwiftUI-Sheets liegt, für betroffene Monterey-Pfade AppKit-`NSWindow` bzw. `NSPanel` als Presentationsschicht einsetzen. SwiftUI-Inhalte können als `NSHostingView` erhalten bleiben. Der gesamte restliche UI-Code wird nicht präventiv auf AppKit umgeschrieben.

Abnahmekriterien:

- App startet zehnmal ohne Crash auf macOS 12.
- Jeder Sheet-Pfad lässt sich zehnmal öffnen, schließen und unmittelbar erneut öffnen.
- Start, Fensterbindung, Welcome-Aufgaben, Alerts und automatische Terms-Sheets funktionieren in wechselnder Reihenfolge.
- Kein Monterey- oder Sandy-Bridge-relevanter ungedeckter Availability-Warnhinweis bleibt bestehen.

## Phase 2: CPU-sichere Intel-Builds

Die bestehende Xcode-Konfiguration ergänzen, nicht die normalen Konfigurationen unkontrolliert duplizieren:

- Debug/Release: bestehendes Entwicklerverhalten
- `LegacyIntel-Debug` und `LegacyIntel-Release`: `ARCHS = x86_64`, Deployment Target 12.0
- optionaler späterer Universal-Archive-Schritt aus separat gebauten Intel- und ARM-Slices

Für den Intel-Legacy-Pfad:

1. `-march=native`, `-mtune=native` und Host-spezifische Flags zentral ausschließen.
2. Für C/C++ eine dokumentierte Baseline `x86-64-v2` bzw. SSE4.2-kompatibles Apple-Ziel verwenden. Eine `-mtune=sandybridge`-Optimierung ist zulässig, darf aber keine neue ISA-Pflicht erzeugen.
3. Swift-Einstellungen und Swift-Runtime-Instruktionsverwendung ebenfalls im resultierenden Binary prüfen.
4. AVX/AVX2 nur in separaten Laufzeit-Dispatchpfaden aktivieren, falls es künftig eine messbare Optimierung gibt. Eine solche Optimierung ist kein Ziel dieser ersten Implementierung.

Hauptdatei:

- `migrator.xcodeproj/project.pbxproj`

Zusätzliche CI-/Release-Prüfungen:

- Intel-Slice enthält zwingend nur x86_64.
- `LC_BUILD_VERSION` verlangt maximal macOS 12.0.
- Testarchive läuft auf Sandy Bridge und Haswell; vorhandene Haswell-/AVX2-CPU wird als zusätzliche, nicht als einzige Referenzmaschine genutzt.
- Das fertige Intel-Binary wird per Disassembly auf AVX2/AVX-512-Pflichten geprüft.

## Phase 3: Abhängigkeiten und Frameworks

Aktuell existieren keine `XCRemoteSwiftPackageReference`-Einträge oder binären Third-Party-Frameworks im Xcode-Projekt. Vor jedem Release diesen Befund erneut automatisch inventarisieren:

- Xcode Swift Packages
- eingebettete Frameworks und Dylibs
- Build-Script-/CLI-Hilfsprogramme
- beigefügte Ressourcepakete mit nativen Komponenten

Die von der App direkt verwendeten System-Frameworks AppKit, SwiftUI, Network, CryptoKit, Security und IOKit müssen auf macOS 12 verfügbar bleiben. Änderungen an Deployment Target müssen daher von:

- Compiler-Verfügbarkeitsprüfung,
- `dyld`-Load-Test auf einem physischen Monterey-System
- und einer Start-/Pairing-/Transfer-Smoke-Suite

begleitet werden. Unbeabsichtigt hinzugefügte externe Pakete verursachen im Legacy-Intel-CI-Job einen Fehler, bis ihre Mindest-OS- und CPU-Anforderungen dokumentiert sind.

## Phase 4: Speicherbudget und Parallelisierung

Der große Datei-Transferpfad ist bereits überwiegend streamingbasiert. `NetworkConnection.swift` liest Dateien chunkweise über `FileHandle`; dieser Ansatz bleibt erhalten. Der aktuelle 32-MiB-Chunk ist auf einem 2-GB-System jedoch eine eigene Messgröße.

### Konfiguration

- Chunkgröße konfigurierbar machen, mit konservativem Intel-Legacy-Standard.
- parallele Netzwerk-/Dateioperationen eng begrenzen,
- `autoreleasepool` bei wiederholten App-/Dateiscan-Schritten gezielt prüfen,
- temporäre Modellkopien und mehrfach gehaltene Pfadlisten reduzieren.

Hauptdateien:

- `migrator/Controllers/NetworkControllers/NetworkConnection.swift`
- `migrator/Model/FileScanner.swift`
- `migrator/Controllers/MigrationController.swift`
- `migrator/Model/MigratorFile.swift`
- `migrator/Model/MigrationOption.swift`

`FileScanner` arbeitet in Task-Groups mit Batches von 10 bzw. 20. Im Intel-Legacy-Modus muss die aktive Parallelität kleiner und explizit begrenzt werden; sie darf nicht allein vom System-Scheduler abhängen. Directory-Snapshots und Scan-Ergebnisse bleiben lazy bzw. batchweise, statt ganze Benutzerverzeichnisse als vollständigen Objektbaum zu halten.

### Messungen

Mit Instruments bzw. `leaks`, Activity Monitor und VM-Stat erfassen:

- Peak Footprint,
- Heap- und Autorelease-Wachstum,
- Swap-/Memory-Pressure-Ereignisse,
- Zeit bis zum ersten Fortschritt,
- Gesamtdurchsatz bei kleinen und 5/20/50-GB-Dateimengen.

Abnahmekriterium ist nicht ein willkürlicher, kleiner Speicherwert, sondern:

- keine OOM-/Jetsam-/Swap-Ausfälle im definierten 2-GB-Referenzszenario,
- stabiler Speicher über mehrere große Dateien,
- messbar begrenzte Parallelität,
- Übertragungsdurchsatz und UI-Reaktionsfähigkeit bleiben praktisch nutzbar.

## Phase 5: Tests und Hardware-Matrix

### Automatisierte Tests

Bestehende `migratorTests` behalten und ergänzen:

- Sheet-/Window-Zustandsreduktion isoliert testen.
- Diagnoseauswertung mit simulierten CPU-/OS-Werten testen.
- Legacy-Chunkgrößen und begrenzte Parallelität testen.
- Streaming-Transfer über mehrere Chunks und unter Speicherlimit testen.
- Architekturkommunikation Intel/Silicon weiterhin in beide Richtungen testen.
- Build-Skript testen, das Deployment Target, Slice, Abhängigkeiten und Anweisungsscan überprüft.

### CI

Der bestehende macOS-26-Build in `.github/workflows/main.yml` bleibt als aktuelle Plattformprüfung. Zusätzlich:

1. Legacy-Intel-Build auf dem jüngsten verfügbaren macOS-Runner ausführen und als x86_64-Artefakt archivieren.
2. Falls GitHub keinen macOS-12-Runner bereitstellt, einen selbst gehosteten macOS-12-Intel-Runner ausschließlich für Smoke- und Hardwaretests dokumentieren.
3. `lipo`, `vtool` bzw. `otool` im Workflow als harte Gates ausführen.
4. In einem separaten Schritt arm64 und x86_64 zum Universal Binary zusammenführen; das Universal Binary wird nicht vor einem erfolgreichen Einzelarchitekturtest veröffentlicht.

### Manuelle Matrix

| Referenz | Pflichtprüfung |
| --- | --- |
| Intel Sandy Bridge, macOS 12, 2 GB | Primäre Freigabe |
| Intel Haswell, macOS 12/13 | Intel-Regression |
| Intel Skylake, macOS 12/13 | Intel-Regression |
| Apple Silicon, macOS 12 | ARM-Funktion und Universal-Binary |
| Aktuelles macOS | Smoke-Test der aktuellen Hauptkonfiguration |

Für jede Maschine: Start, Welcome-Sequenz, alle Sheet-Typen, Discovery, Pairing, Mehrdatei-Transfer, Wiederaufnahme/Abbruch, Recap und sauberer Exit.

## Phase 6: Release und Dokumentation

- In `README.md` die aktuelle, fachlich fehlerhafte Angabe „macOS 15.0 (Monterey)“ korrigieren und nach Abschluss die freigegebenen Versionen präzise dokumentieren.
- Intel Legacy Edition als eigene Distribution und Variante bezeichnen, solange der Zielpfad abweichende Build-Einstellungen besitzt.
- `docs/sign-notarize-distribute.md` um Intel-Slice-Prüfung, getrennte Signierung und Universal-Merge erweitern.
- `CHANGELOG.md` ausschließlich nach tatsächlichen Hardwaretests mit konkretem Supportumfang aktualisieren.
- Apple Silicon, Intel ab Sandy Bridge, Mindest-RAM und unterstützte macOS-Versionen getrennt ausweisen.

## Vorgeschlagene Ausführungsreihenfolge

1. Crash reproduzieren und dSYM-Backtrace gegen das konkrete 1.4.1-Binary sichern.
2. Diagnosemodus und Initialisierungsphasen implementieren.
3. Deployment Target 12.0 setzen und Compilerfehler bis zum ersten echten Monterey-Build beseitigen.
4. Drei App-Sheets sowie die Welcome-Startsequenz auf Monterey testen; nur bei reproduzierbarer Ursache AppKit-Panels einführen.
5. LegacyIntel-Release-Konfiguration mit x86_64-Baseline erstellen.
6. Build- und Disassembly-Gates in CI integrieren.
7. Chunkgröße und Task-Parallelität für 2 GB messbar begrenzen.
8. Hardware-Matrix ausführen.
9. Intel- und ARM-Builds separat signieren, testen und anschließend zusammenführen.

## Definition of Done

Die Intel Legacy Edition gilt erst dann als umgesetzt, wenn:

- ein macOS-12-fähiger `x86_64`-Build ohne AVX2-/AVX-512-Pflicht existiert,
- Launch und sämtliche Dialog-/Sheet-Pfade auf einer Sandy-Bridge-Maschine stabil funktionieren,
- ein Transfer großer Datenmengen unter 2 GB RAM ohne Speicherdruck-Abbruch abschließt,
- der Build auf Haswell/Skylake und Apple Silicon in der vorgesehenen Distribution regressionsfrei ist,
- CI die Architektur, das Mindest-OS, keine `-march=native`-Artifakte und unzulässige Abhängigkeiten prüft,
- und die Supportaussage in README und Release-Notizen exakt den getesteten Systemen entspricht.
