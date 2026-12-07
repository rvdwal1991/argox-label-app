# Argox Label

<p align="center"><img src="logo.svg" width="120" alt="Logo van Argox Label"></p>

Een kleine webapp om tekstlabels te maken en af te drukken op een **Argox OS-214** (en verwante Argox-labelprinters) met **doorlopend materiaal**, zoals een rol van 70 mm breed waarvan de lengte afhangt van de tekst.

Je typt de tekst, kiest lettertype, grootte en rolbreedte, ziet direct een voorbeeld op ware grootte en klikt op *Afdrukken*. De app draait **lokaal op je eigen pc**: er gaat niets naar internet.

> Niet gelieerd aan Argox. Gebruik op eigen risico.

## Functies

- Tekst met meerdere regels, elk lettertype dat op de pc staat, grootte, vet, cursief, onderstrepen, uitlijning, regelafstand en marge
- **Emoji** invoegen via een kiezer, of zelf typen of plakken (worden zwart-wit met puntjes afgedrukt)
- Rolbreedte instelbaar (tot 104 mm), lengte volgt de tekst
- Draaiing van 0°, 90°, 180° en 270°, bijvoorbeeld voor tekst langs de rol
- Verschuiving in mm om de afdruk in het midden van het papier te krijgen
- Voorbeeld op ware grootte, zwart-wit zoals de printer het krijgt (8 punten per mm, ongeveer 203 dpi)
- Knop **Controle** die alles nakijkt zonder af te drukken
- Popup na het afdrukken ("Het lint is klaar, je kunt het nu afknippen") en bij een fout, met uitleg wat je kunt doen
- Ingebouwde **Help**-knop met uitleg voor gebruikers

## Overzicht van de bestanden

| Bestand | Waarvoor |
| --- | --- |
| `server.ps1`, `start.bat` | Windows-versie (PowerShell, niets te installeren) |
| `install-driver.ps1`, `install-driver.bat` | Windows: installeert een gedownloade driver en maakt de printer aan |
| `server.py`, `start.sh` | Linux-versie (Python 3 en CUPS) — **experimenteel, niet getest** |
| `web/index.html` | De webpagina, gelijk voor beide systemen |
| `argox-label.desktop.example` | Voorbeeld van een snelkoppeling voor Linux |
| `logo.svg`, `logo.png`, `argox-label.ico` | Logo en icoon van de app (het icoon is voor je snelkoppeling) |

## Windows

Getest met: Windows 11, Windows PowerShell 5.1 (zit in Windows) en een Argox OS-214 die via een USB-naar-parallel-adapter was aangesloten.

### 1. Printerdriver installeren

De app drukt af via een gewone Windows-printer, dus je hebt eerst een werkende driver nodig. Kies een driver van een van deze bronnen:

- **Seagull Scientific / BarTender** heeft gratis Windows-drivers voor veel Argox-modellen, onder andere een *Argox OS-214 Zip*: [bartendersoftware.com — Argox OS-214 Zip](https://bartendersoftware.com/es/resources/printer-drivers/argox/argox-os-214-zip)
- **Loftware** heeft een gratis Argox-driver voor Windows: [drivers.loftware.com/brand/argox](https://drivers.loftware.com/brand/argox)
- De downloadpagina van **Argox zelf**: [argox.com/download](https://www.argox.com/download/)

Let op:

- Kies het model dat bij je printer past. Voor de OS-214 bestaan varianten (bijvoorbeeld *plus*, *Pro*, *Zip*). Ik heb niet kunnen controleren welke driver voor het kale OS-214-model het officiële advies is.
- Kies de **taal** (PPLA of PPLB) die bij je printer past. Op een OS-214 (zonder *plus*) werkte hier de driver *Argox OS-214 plus PPLA*.
- Een parallelle printer (LPT) wordt niet automatisch herkend. Heb je een USB-naar-parallel-adapter, dan maakt Windows een poort zoals `USB001`, `USB002` of `USB003` aan. Welke poort bij je adapter hoort, zie je bij het apparaat in Apparaatbeheer. Kies bij het toevoegen van de printer die poort, anders komt er niets uit.
- Zet de printer in Windows op de naam **Argox OS-214**, of start de app met `-DefaultPrinter` (zie hieronder). Je kunt de printer ook in de app zelf kiezen.

**Automatisch installeren (optioneel):** de drivers zelf zitten niet in deze repo (licentie van de fabrikanten, en Loftware vraagt om een formulier voor de download). Download de driver zelf van een van de links hierboven en laat daarna `install-driver.bat` de rest doen: driver toevoegen, poort kiezen en de printer aanmaken met de naam **Argox OS-214**.

```bat
install-driver.bat -DriverPath C:\Downloads\argox-driver.zip
install-driver.bat -ListPorts
install-driver.bat -SkipDriverInstall -DriverName "Argox OS-214 plus PPLA" -Port USB001
```

Het script vraagt zelf om beheerdersrechten. Het instellen van doorlopend materiaal (stap 2) blijft handwerk. Dit script is niet op Windows getest.

### 2. Doorlopend materiaal instellen (belangrijk)

Heeft je rol **geen spleten tussen labels**, zet dan in de driver:

1. Open *Printers en scanners* › je Argox-printer › *Voorkeuren voor afdrukken*.
2. Tabblad **Pagina-instelling** › naast de naam van het papier op **Bewerken…** › zet **Type** op *Continu (variabele lengte)*.
3. Tabblad **Afhandeling** › **Etiketsensor** op *Uit*.
4. OK, zet de printer uit en weer aan en **kalibreer** (zie hieronder).

Waarom: staat de driver op labels met spleten, dan zoekt de printer na het afdrukken een spleet die er niet is. Dan blijven de lampjes **Power** en **Ready/Feed** tegelijk knipperen. In de Argox-handleiding staat voor een doorlopende rol onder Windows: *select continuous media* ([OS-series User Manual](https://www.argox.com/docfile/usermanual/OS-seies-User-Manual_EN_V1.0-11-12-2017.pdf), LED Diagnosis).

**Kalibreren** doe je bij nieuw of ander materiaal: rol erin, deksel dicht, printer uit, houd **Feed** ingedrukt terwijl je de printer aanzet tot de motor draait en laat los zodra hij begint te printen (handleiding, *Performing Calibration and Configuration*). De menunamen hierboven zijn van een Nederlandstalige Windows en kunnen per driverversie iets verschillen.

### 3. De app starten

1. Download of clone deze repository naar een map, bijvoorbeeld `C:\Argox-label`.
2. Dubbelklik op **`start.bat`**. De browser opent op <http://127.0.0.1:8765/>. Laat het zwarte venster openstaan zolang je de app gebruikt.
3. Typ je tekst, kies de rolbreedte en klik op **Afdrukken**.

Opties (alleen nodig als de standaard niet past):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File server.ps1 -Port 9000 -DefaultPrinter "Mijn Argox" -Open
```

`start.bat` start het script met `-ExecutionPolicy Bypass` alleen voor dat ene proces; de instelling van je pc blijft ongewijzigd.

## Linux (experimenteel, niet getest)

De Windows-versie gebruikt Windows-printfuncties en draait dus niet op Linux. Daarom is er `server.py`, dat dezelfde webpagina bedient en afdrukt via **CUPS**. Deze versie is geschreven zonder dat ik hem op een echte Linux-machine met printer kon uitproberen. Werkt iets niet, open dan een issue met de melding uit de terminal.

### 1. Vereisten

- Python 3.8 of nieuwer (`python3 --version`)
- CUPS (`lp`, `lpstat` en `cancel`) en `fc-list` voor de lettertypen (pakket `fontconfig`)

Op Debian/Ubuntu:

```sh
sudo apt install cups fontconfig python3
```

### 2. Printerdriver

Argox biedt voor de OS-214-serie een **Linux-driver voor CUPS** aan (CUPS 2.1 of nieuwer), te vinden op de productpagina's, bijvoorbeeld [OS-214 Pro](https://argox.com/products-detail/os-214_pro/) en [OS-214EX / OS-200](https://www.argox.com/product/os-214ex-os-200/). Voor het kale OS-214-model heb ik geen aparte Linux-driver gevonden en ik weet niet of die ook jouw printer ondersteunt. Controleer dat vooraf bij Argox.

Voeg de printer daarna toe via de CUPS-webpagina op <http://localhost:631> (*Administration › Add Printer*) of met `lpadmin`, en controleer:

```sh
lpstat -p        # de printer moet er staan en niet 'disabled' zijn
```

Of een eigen formaat zoals 70 × 26,8 mm werkt, hangt van de driver (PPD) af. De app vraagt dat aan met `-o media=Custom.BREEDTExHOOGTEmm`.

### 3. Starten

```sh
git clone <url-van-deze-repository> argox-label-app
cd argox-label-app
sh start.sh
```

`start.sh` start `server.py` en opent <http://127.0.0.1:8765/>. Opties:

```sh
python3 server.py --port 9000 --printer Mijn_Argox --open
```

Zonder `--printer` zoekt de app zelf een printer met "argox" of "os-214" in de naam en valt anders terug op de standaardprinter.

## Een snelkoppeling maken

### Windows

**Snelkoppeling die de app start:**

1. Rechtsklik op het bureaublad › *Nieuw* › *Snelkoppeling*.
2. Kies bij *Locatie* het bestand `start.bat` in de map van de app (via *Bladeren…*) › *Volgende*.
3. Geef hem een naam, bijvoorbeeld `Argox Label` › *Voltooien*.
4. Wil je het zwarte venster niet in beeld: rechtsklik op de snelkoppeling › *Eigenschappen* › bij *Uitvoeren* kies je *Geminimaliseerd*.
5. Een eigen icoon: rechtsklik op de snelkoppeling › *Eigenschappen* › *Ander pictogram…* › *Bladeren…* en kies `argox-label.ico` uit de map van de app.

**Zonder zichtbaar venster:** zet bij *Doel* van de snelkoppeling (let op de aanhalingstekens en pas het pad aan):

```text
powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Argox-label\server.ps1" -Open
```

Je stopt de app dan via Taakbeheer door het PowerShell-proces te beëindigen.

**Automatisch starten met Windows:** druk op Win+R, typ `shell:startup` en zet daar een snelkoppeling in. Handig is de variant zonder venster (zie hierboven, zonder `-Open`): de app draait dan op de achtergrond en je opent hem met de snelkoppeling naar `start.bat` op het bureaublad. Draait de app al, dan opent `start.bat` alleen de pagina en start hij niet nog een keer.

**Snelkoppeling naar de pagina zelf** (als de app al draait): maak op dezelfde manier een snelkoppeling met als locatie `http://127.0.0.1:8765/`.

**Als eigen app-venster:** open <http://127.0.0.1:8765/> in Edge of Chrome en kies in het menu *Apps › Deze site installeren als app* (Edge) of *Opslaan en delen › Snelkoppeling maken…* met *Openen als venster* (Chrome). De exacte menunamen verschillen per versie. De app moet daarvoor wel draaien.

### Linux

1. Kopieer `argox-label.desktop.example` naar `~/.local/share/applications/argox-label.desktop`.
2. Pas in dat bestand het pad bij `Exec=` aan naar jouw map.
3. Maak hem uitvoerbaar: `chmod +x ~/.local/share/applications/argox-label.desktop`.
4. De app staat nu in je programmamenu. Kopieer het bestand ook naar `~/Desktop` voor een snelkoppeling op het bureaublad; bij sommige bureaubladen moet je daar via rechtsklik nog *Starten toestaan* kiezen.
5. Automatisch starten bij het inloggen: kopieer het bestand naar `~/.config/autostart/`.

Draait de app al, dan kan een snelkoppeling met `Exec=xdg-open http://127.0.0.1:8765/` volstaan.

## Gebruik

Dit staat ook onder de **Help**-knop in de app.

1. Typ je tekst.
2. Kies lettertype en grootte. Het voorbeeld toont wat er wordt afgedrukt.
3. Zet de rolbreedte op de breedte van het papier in de printer.
4. Klik op **Afdrukken** (of eerst op **Controle**).
5. Staat de tekst niet in het midden? Gebruik **Verschuiving** (plus is naar rechts, min naar links).

## Emoji

Met de knop **😀 Emoji** boven het tekstveld voeg je een emoji toe op de plek van de cursor. De kiezer heeft tabbladen (Smileys, Gebaren, Natuur, Eten, Voorwerpen, Symbolen en Plaatsen) en onthoudt je laatst gebruikte emoji. Je kunt ook zelf een emoji typen of plakken (Windows: Win + punt; macOS: Ctrl + Cmd + spatie).

**Hoe een emoji wordt afgedrukt:** de app tekent hem met het emojilettertype van je systeem. De printer kan alleen zwart en wit, dus de kleur gaat verloren: donkere delen (ogen, contouren) worden zwart en lichtere vlakken krijgen een puntenstructuur. De schuifregelaar *Zwartheid* verschuift de grens daartussen. Hoe groter het lettertype, hoe duidelijker de emoji; op kleine formaten kan hij een vlek worden. Bekijk altijd eerst het voorbeeld.

Op **Linux** heb je een emojilettertype nodig, bijvoorbeeld `fonts-noto-color-emoji` (Debian/Ubuntu: `sudo apt install fonts-noto-color-emoji`). Dit is niet getest op Linux.

## Lettertypen

De app gebruikt de **lettertypen die op je pc staan** (systeemlettertypen). De lijst wordt bij het openen van de pagina uit het systeem opgehaald. Het voorbeeld en de afdruk worden met precies die lettertypen getekend, en de afdruk is een afbeelding: je bent dus niet beperkt tot de lettertypen die in de printer zitten.

In de keuzelijst staat elk lettertype in zijn eigen stijl, zodat je direct ziet hoe het eruitziet. Typ een naam om te zoeken. Bij symboollettertypen, waarvan de naam niet leesbaar is, staat de gewone naam er klein naast.

**Een lettertype toevoegen** doe je op systeemniveau. De app pakt het daarna vanzelf op.

- **Windows:** download het lettertype (`.ttf` of `.otf`; pak een zip eerst uit), rechtsklik erop › *Installeren voor alle gebruikers* (aanbevolen) of dubbelklik › *Installeren*. Je kunt het ook slepen in *Instellingen › Personalisatie › Lettertypen*. Laad daarna de pagina opnieuw (F5). Verschijnt het lettertype niet, start dan de app opnieuw.
- **Linux:** kopieer het bestand naar `~/.local/share/fonts/`, voer `fc-cache -f` uit en controleer met `fc-list | grep -i naam`. Laad daarna de pagina opnieuw.

Let op de licentie van een lettertype als je het deelt of commercieel gebruikt. Een lettertype dat alleen in een website zit (webfont) en niet op de pc is geïnstalleerd, kan de app niet gebruiken.

## Beperkingen

- De app kan niet altijd zien dat de printer een fout heeft. Windows meldt de printer vaak als *Normal*, ook als de lampjes knipperen. Daarom vraagt de popup na het afdrukken of het label goed uitkwam.
- Er wordt uitgegaan van 8 punten per mm (203 dpi) en een maximale breedte van 104 mm; dit komt overeen met de OS-214. Andere printers zijn niet getest.
- Er is geen inlog. De server luistert alleen op `127.0.0.1` en weigert verzoeken van andere websites, maar zet hem nooit open op het netwerk.
- De Linux-versie is niet getest (zie hierboven).

## Probleemoplossing

| Probleem | Wat te doen |
| --- | --- |
| Lampjes **Power** en **Ready/Feed** knipperen tegelijk | Zie *Doorlopend materiaal instellen*; controleer ook rol en sensor, zet de printer uit en aan en kalibreer. |
| Lampjes knipperen om en om | Volgens de Argox-handleiding wijst dat op het lint: op, vastgelopen of lintsensorfout. |
| Er komt niets uit en de printer staat op *Error* | Controleer de poort van de printer in Windows en of de kabel en adapter goed zitten. |
| Opdrachten blijven in de wachtrij | In de popup kies je *Wachtrij leegmaken* en daarna *Opnieuw afdrukken*. |
| "Server niet bereikbaar" | Start de app opnieuw (`start.bat` of `start.sh`) en laad de pagina opnieuw. |
| Poort 8765 is al in gebruik | Start met een andere poort, bijvoorbeeld `-Port 9000` (Windows) of `--port 9000` (Linux). |

## Licentie

[MIT](LICENSE)
