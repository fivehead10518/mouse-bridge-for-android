# Mouse Bridge for Android – Schnelltest (80/20, ca. 15 Minuten)

Prüft die **installierte** Fassung (`%LOCALAPPDATA%\Programs\MouseBridgeForAndroid`) mit dem gekoppelten Tablet,
vollautomatisch und ohne Änderungen an der Bridge:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File schnelltest.ps1
```

Ergebnisse: `progress.txt` (Verlauf) und `ergebnisse.csv` (jede Messung). Bausteine: `harness.ps1` (Maus, Tablet-Abfragen,
Protokoll), `harness2.ps1`, `config.ps1` (Monitor-Anordnungen), `entry.ps1` (ein Wechsel mit Messung).
Die Bridge schreibt nur während eines Tests ein Protokoll: Die Skripte legen dafür `log.on` in
`%LOCALAPPDATA%\MouseBridgeForAndroid` an und entfernen die Datei am Ende wieder.

**Rahmen:** Windows entsperrt, Monitor oben (K3), Laptop und Tablet am Netzteil. Während des Tests hält „wach bleiben
beim Laden“ das gesperrte Tablet an; danach wird es zurückgestellt, ebenso automatische Drehung und Lautstärke (auf den
vorher gemessenen Wert). Latenz-Ausreißer über 30 ms gelten als Hinweis, nicht als Fehler.

**Grundregel seit 28.11.2026:** Bewertet wird die Zeigerposition **sofort** nach dem Wechsel (gemessen, bevor die Bridge
nachschieben könnte – das braucht mindestens 100 ms Ruhe und zwei gleiche Abfragen). Muss die Bridge nach dem Aufwecken
nachschieben, gilt der Fall als **Fehler**: Dann war die Positionierung falsch und nur die Korrektur hat es gerettet.

| # | Block | Was kombiniert geprüft wird | Bestanden, wenn | Dauer |
|---|---|---|---|---|
| Q1 | **Kern: Eintritt und Rückkehr** | 2 Ränder (Laptop rechts, extern links) × 2 Drehungen × 3 Höhen × 2 Tempi; Klicks aufs Tablet mitgeschnitten | Tablet-Zeiger sofort auf Höhe, Rückkehr auf Höhe, Windows-Zeiger auf dem Tablet unsichtbar und danach sichtbar, kein Doppelwechsel, Fokus zurück, 0 Klicks, Zeiger danach in der Ecke geparkt | 2 min |
| Q2 | **Erstes Festlegen, Sperre, Rand-Anzeige** | neu verbinden → bewusste Geste mit Rand-Anzeige → Display aus und an → andere Ränder gesperrt | Anzeige erscheint, Wechsel nach ~0,9 s; nach Display aus ist die Seite offen; ist sie festgelegt, wechseln andere Ränder nicht | 1,5 min |
| Q3 | **Display aus und Aufwecken, Maus ruhig** | Geste bei dunklem Tablet an 3 Stellen (inkl. Ecke unten), dann Neu-Festlegen an der Gegenkante | Tablet wacht auf, **Zeiger sofort richtig, ohne Nachschieben**, Rückkehr richtig; neue Kante gilt, alte gesperrt | 1,5 min |
| Q3b | **Aufwecken und sofort weiterbewegen** (neu) | Geste bei dunklem Tablet, direkt danach 1,5 s gleichmäßig ins Tablet hinein und nach unten bewegen (wie ein Mensch, ohne Pause); 3× an verschiedenen Rändern/Höhen | jede Messung **während** der Bewegung liegt am Eintrittspunkt plus bisheriger Bewegung (Toleranz 25 px + 5 % des Wegs), Endpunkt ebenso, kein Nachschieben, Rückkehr auf Höhe | 1 min |
| Q4 | **Tempo und Stress** | 5 schnelle Rückzüge, 20× hin und her | nie hängen geblieben, 20/20 | 1 min |
| Q5 | **Drehung** | während des Besuchs drehen, kurz vor dem Rüberfahren drehen | Zeiger nach der Drehung an der richtigen Kante/Höhe, Rückkehr richtig | 1 min |
| Q6 | **Monitore** | externer Monitor fällt weg / kommt zurück während des Besuchs; Anordnung ändern; nur externer Monitor (Skalierungswechsel) | Maus bleibt auf dem Tablet, Rückkehr auf den verbleibenden Monitor; Seite bleibt; Windows-Zeiger unsichtbar | 3 min |
| Q7 | **Netz** | Tablet-WLAN 10 s aus mit Maus auf dem Tablet; PC-WLAN 10 s aus (übersprungen, wenn der PC nicht per WLAN verbunden ist) | Maus kommt sofort frei, Wiederverbindung ≤ 30 s, Wechsel danach | 1,5 min |
| Q8 | **Robustheit und Tasten** | adb-Server weg, scrcpy-Neustart, **erster Wechsel nach dem Neustart bei eingeschaltetem Display** (neu), Alt-Notbremse, Win-Taste, Lautstärke | Maus frei / wieder verbunden; Tablet-Zeiger bleibt beim Neustart unsichtbar; erster Wechsel danach sofort richtig; Alt gibt frei; Win bleibt aufs Tablet; Lautstärke kommt an | 1,5 min |
| Q9 | **Zustand** | Prozesse, Herzschlag, Debugging-Benachrichtigung, Fehler im Log | 1 Bridge, 1 scrcpy, 1 Herzschlag, Benachrichtigung zurückgestellt, keine Fehlerzeilen | 0,5 min |

**Nur bei Bedarf von Hand:** Deckel zu/auf und Standby, Kabel ab/an, Netzteil ab, Windows sperren/entsperren, Tray-Menü,
Tastatur bei entsperrtem Tablet, **Tablet bei ausgeschaltetem Display drehen** (der Sperrbildschirm kommt dann kurz in der
alten Ausrichtung – nicht automatisierbar, weil das Tablet physisch gedreht werden muss).

## Warum Q3/Q3b so streng sind

Bis zum 27.11.2026 bewertete Q3 nach dem Aufwecken nur die Position **nach dem Einpendeln** und hielt die Maus dafür ruhig.
Dadurch blieb ein Fehler unentdeckt, der schon in der 25/25-Fassung steckte: Direkt nach dem Einschalten verarbeitet Android
Mausbewegungen kurz mit der alten Display-Ausrichtung – kam die Positionierung weniger als ~105 ms nach der „an“-Meldung,
landete der Zeiger um 90° gedreht (Mitte oder falsche Seite). Mit ruhiger Maus korrigierte die Bridge das nach ~0,4 s,
beim echten Benutzen (sofort weiterbewegen) blieb es falsch bis zur nächsten Pause. Behoben am 28.11.2026: Die Bridge
wechselt erst, wenn das Display seit 250 ms an ist.

**Gegenprobe des Tests (28.11.2026):** Gegen die Bridge ohne diese Korrektur fielen Q3 und Q3b in 6 von 6 Läufen durch
(Zeiger unten rechts statt am linken Rand, Rückkehr auf falscher Höhe); gegen die korrigierte Fassung bestanden 6 von 6.

## Läufe

| Datum | Fassung | Ergebnis | Dauer | Bemerkung |
|---|---|---|---|---|
| 27.11.2026 14:18 | alte Tablet-Bridge | 25/25 | 5 min | damals ohne Q3b und mit Bewertung nach dem Einpendeln – siehe oben |
| 28.11.2026 00:17 | Mouse Bridge for Android 1.0 (Wartezeit 250 ms) | 26/28 | 6 min | Tablet nicht am Netzteil → Display nach ~10 s aus: Q-2 (Sperre bei Display aus absichtlich aufgehoben) und Q-4 (eine Runde wurde zur Aufweck-Geste) – Test danach angepasst (weckt selbst vor Q-2, 1,5 s pro Runde in Q-4) |
| 28.11.2026 00:24 | dieselbe | 25/28 | 6 min | Q-4 wie oben; Q-8 Messfehler des Tests (Stopp-Befehl brauchte selbst 7 s, Bridge gab nach ~1 s frei) – behoben; **Q-7 echt: Wiederverbindung nach Tablet-WLAN-Ausfall 71 s** |
| 28.11.2026 00:31 | dieselbe | **27/28** | 6 min | alle Aufweck-Fälle bestanden, 0× nachgeschoben in 77 Wechseln, Latenz Eintritt Median 18 ms, Rückkehr 7 ms; **Q-7 echt: Wiederverbindung 67 s** (Portsuche nur 1× pro Minute; offen) |
| 28.11.2026 01:06 | 1.0.2 (Portsuche korrigiert) | 29/30 | 7 min | neu Q-7b/Q-7c bestanden; **Q-9: 72 Fehlerzeilen** – Ping ohne PC-Netz warf eine Ausnahme, Suche lief ohne Pause (durch 1.0.2 eingebaut) |
| 28.11.2026 01:16 | 1.0.3 | 30/31 | 6 min | Netz und Protokoll sauber; Q-2 Display ohne Netzteil ausgegangen (Testumgebung) |
| 28.11.2026 01:23 | 1.0.3 | 30/31 | 7 min | Q-2 Wartefehler im Test (30 s Leerlauf) – behoben |
| 28.11.2026 01:31 | **1.0.3** | **31/31** | 6 min | alles bestanden; Tablet-WLAN 6 s aus → 16 s, neuer Port 2× → 3,7 / 3,6 s, PC-WLAN → 15 s, 0 Fehlerzeilen; Latenz Eintritt Median 18 ms, Rückkehr 6 ms. Tablet ohne Netzteil |
