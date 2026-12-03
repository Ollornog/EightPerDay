<p align="center"><img src="../assets/logo.png" width="250" height="250" alt="EightPerDay-Logo, die Zahl Acht in einem gelben Kreis"></p>
<h1 align="center">EightPerDay</h1>

<p align="center"><a href="../README.md">English</a> · <b>Deutsch</b></p>

**Zeiterfassung, die sich nach deiner Arbeit richtet, nicht umgekehrt.**

> **Stand: früh.** Die Kernbibliothek steht ([docs/core-api.md](../docs/core-api.md), Englisch), und das eigenständige
> Programm läuft mit allen Betriebsarten in seiner Weboberfläche; noch kein Release, siehe [`backlog/`](../backlog/).

## Warum

Die meisten Zeiterfassungen wollen jeden Arbeitstag von Beginn bis Ende gebucht haben. Die quelloffenen kennen Soll,
Überstunden oder Urlaub kaum, und keine kommt mit mehreren Arbeit- oder Auftraggebern mit eigenem Zeitmodell und eigener
Vergütung zurecht. Wer als Handwerker nur „Mittwoch krank“ notieren will oder als Freiberufler drei Kunden hat, landet
bei einer Tabelle.

## Was es können wird

- **Mehrere Arbeit- und Auftraggeber je Person**, auch private, jeder mit eigenem Zeitmodell und eigener Vergütung.
- **Organisationen**, die die Zeiterfassung ihrer Mitglieder verwalten, streng getrennt von dem, was eine Person privat
  erfasst; beides geht gleichzeitig, mit einer Gesamtsicht über alles.
- **Betriebsarten je Arbeitgeber, jederzeit wechselbar ohne Datenverlust:**
  - *Wochensumme*: eine Zahl je Woche, die nächste Woche beginnt leer.
  - *Vorlage*: Soll je Wochentag, Saldo und Überstunden.
  - *Plan gilt*: die Vorlage gilt als gearbeitet, gebucht wird nur, was abweicht (krank, Urlaub, länger, früher weg),
    und die Woche wird bestätigt.
  - *Genau*: Beginn, Ende und Pausen, aufgeteilt auf Projekte.
  - *Nur Projekte*: Zeit je Projekt, keine Gesamtarbeitszeit.
- **Zeitmodelle und Vergütungsregeln mit Gültig-ab-Datum**, damit eine Änderung nie die Vergangenheit umschreibt.
- **Vergütung je Stunde, je Projekt, je Einsatz oder je Zeitraum**, Verdienst je Arbeitgeber und Zeitraum.
- **Abwesenheiten** (Urlaub, Krankheit, Feiertage und mehr), Feiertage der deutschen Bundesländer und Österreichs als
  Daten.
- **Ein Blatt für alle Arbeitgeber**, als Tabelle, als Journal (eine Zeile je Tag) oder als Wochenraster, öffnet bei
  heute und läuft endlos in beide Richtungen, mit so viel Detail, wie die Einträge brauchen. Eine Woche mit fünf Tagen
  braucht zehn Tasten; eine Zeile wie `5 f3 studio n1,5` bucht drei Arbeitgeber und ein Projekt auf einmal.
- **Freitext-Eingabe** wie `2h #meeting @Website ACME` oder `8-16:30 30m Pause`.
- **Korrekturhistorie statt Überschreiben**, einstellbare Aufbewahrung und ein Export für die betroffene Person.

## Wie es gebaut ist

- Eine **Go-Bibliothek** (`core`) mit Datenmodell, Berechnungen, Parser und einer Speicher-Schnittstelle, mit einer
  PostgreSQL-Umsetzung (eingebettete Migrationen, Tabellenpräfix, Mandanten-Spalte mit Row-Level-Security) und einer
  im Speicher.
- Ein **eigenständiges Programm** mit schlanker Weboberfläche darauf.
- Die Bibliothek ist zum Einbinden gedacht: Eine andere Anwendung kann die Migrationen in ihrer eigenen Datenbank
  fahren und eine eigene Oberfläche bauen oder die Weboberfläche des Programms in ihre eigene einbetten, mit ihrer
  Anmeldung und ihren Mandanten ([docs/core-api.md](../docs/core-api.md#embedding-the-interface)).
  [UnderDoc](https://github.com/Ollornog/UnderDoc) tut das.

Entscheidungen stehen in [`backlog/`](../backlog/).

## Betrieb

Ein Programm, PostgreSQL, sonst nichts; die Weboberfläche ist fürs Handy zuerst gebaut und lässt sich auf den
Startbildschirm legen. [`compose.yaml`](../compose.yaml) ist ein Beispiel mit Datenbank. Die Einstellungen kommen aus der
Umgebung:

| Variable | Bedeutung |
|---|---|
| `EIGHTPERDAY_DATABASE_URL` (oder `…_FILE`) | Verbindung zu PostgreSQL, Pflicht |
| `EIGHTPERDAY_ORIGIN` | die Adresse, die man öffnet, etwa `https://example.org`; Passkeys hängen an ihrem Hostnamen |
| `EIGHTPERDAY_ADDR`, `EIGHTPERDAY_HEALTH_ADDR` | wo Oberfläche und Gesundheitsprüfung lauschen (`127.0.0.1:8080`, `127.0.0.1:8081`) |
| `EIGHTPERDAY_TRUSTED_PROXIES` | Netze, deren `X-Forwarded-For` und Gateway-Kopfzeilen geglaubt werden |
| `EIGHTPERDAY_GATE_USER_HEADER` und `…_NAME_HEADER`, `…_GROUPS_HEADER`, `…_ADMIN_GROUP` | wahlweise: einem Anmelde-Gateway davor vertrauen |

**Bedienung.** Jede Person legt Arbeitgeber, Auftraggeber oder Privates an und wählt je Arbeitgeber, wie genau sie
erfasst; die Wochenansicht folgt der Betriebsart: ein Feld für die Wochensumme, Stunden je Tag gegen die Vorlage, der
Plan mit Schnellknöpfen für Urlaub, Krankheit und Abweichungen und „Woche stimmt“, Stoppuhr und Zeitspannen für die
genaue Erfassung oder Stunden je Projekt. Eine Freitext-Zeile (`8-16:30 30m Pause`, `Fr -2h früher weg`, `Mo-Mi
Urlaub`) geht in jeder Ansicht und sagt beim Tippen, was sie verstanden hat. Berichte zeigen Saldo, Zeitkonto, Urlaub
und Verdienst je Arbeitgeber und Monat sowie die eigenen Hinweise zum Arbeitszeitgesetz; alles über eine Person lässt
sich als JSON oder CSV exportieren. Organisationen verwalten Mitglieder, Zeitmodell-Vorlagen und Vergütung; sie sehen
nur, was ihnen gehört, nie die privaten Arbeitgeber eines Mitglieds, und ihre Firmenfunktionen sind aus, bis sie mit
Betriebsvereinbarung eingeschaltet werden. Gegen Jahresende erinnert die Wochenansicht an offenen Urlaub; die Seite
`/legal` zeigt die Vorlagen für Arbeitgeber aus [`docs/legal`](../docs/legal/) und die gespeicherten Datenarten, als
Entwürfe ohne Rechtsberatung.

**Anmeldung.** Es gibt keine Selbstregistrierung. Das erste Konto, das das Programm verwaltet, kommt über einen
Einmal-Link, der an der Konsole des Servers mit `eightperday link --admin` entsteht (im Container `docker compose exec
eightperday /eightperday link --admin`): Er gilt eine Stunde, ein neuer ersetzt ihn, und er landet nie im Protokoll,
das nur sagt, wie man ihn erzeugt. Danach erzeugt `eightperday link [--admin] [<name>]` an der Konsole eine Einladung,
und Verwaltende laden in der Oberfläche ein. Jede Person wählt einen Passkey (die Vorgabe), ein Passwort mit
Authenticator-App oder nur ein Passwort. Passwörter werden mit Argon2id gehasht, Fehlversuche je Name und je Adresse
gebremst, Sitzungen liegen in HTTP-only-Cookies. Hinter einem Anmelde-Gateway können dessen Kopfzeilen anmelden, aber
nur von den vertrauten Proxys.

**PostgreSQL aktualisieren.** Eine neue Hauptversion des Datenbank-Abbilds (etwa 18 auf 19 in `compose.yaml`) startet
nicht auf dem Volume der alten: Seit PostgreSQL 18 legt das Abbild jede Hauptversion in einen eigenen Ordner und
verweigert den Start, solange die alte Daten hält. Die Daten einmal per Dump und Restore umziehen, dann wie gewohnt
starten:

```sh
docker compose stop
scripts/upgrade-database.sh <projekt>_db     # das Volume des Dienstes db, siehe docker volume ls
docker compose up -d
```

Das Skript sichert den alten Cluster mit einem Abbild seiner eigenen Version, spielt ihn in die neue Hauptversion im
selben Volume ein und vergleicht die Zeilen jeder Tabelle. Alter Cluster und Dump bleiben liegen; zurück geht es, indem
das alte Abbild wieder in `compose.yaml` steht. Wie beides danach wegkommt, gibt das Skript aus.

## Entwicklung

`scripts/check.sh` fährt alles: Repository-Hygiene, gofmt, go vet, staticcheck, govulncheck, die Tests mit dem
Race-Detektor und einen Browsertest in einem echten Chrome mit Handy-Bildschirm. Es braucht Go, Python 3, die
PostgreSQL-Server-Programme und Chrome. `scripts/check-image.sh` prüft das Container-Abbild. Siehe
[CONTRIBUTING](CONTRIBUTING.de.md).

## Lizenz

Der Code steht unter der [MIT-Lizenz](../LICENSE).

Das Logo steht **nicht** unter der MIT-Lizenz: Icon von [Alfredo Creates](https://www.flaticon.com/de/autoren/alfredo-creates) bei
[Flaticon](https://www.flaticon.com/de/), genutzt unter der Flaticon-Lizenz mit Namensnennung, siehe
[assets/LICENSE-icon.md](../assets/LICENSE-icon.md).
