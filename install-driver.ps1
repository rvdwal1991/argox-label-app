# Installeert een Argox-printerdriver en maakt de printer aan voor de Argox Label-app.
# Draai als beheerder (start-driver.bat doet dat voor je).
#
# De driver zelf zit NIET in deze repo (licentie). Download hem eerst, bijvoorbeeld:
#   - Loftware:  https://drivers.loftware.com/brand/argox  (kies "Argox OS-214 plus PPLA")
#   - BarTender: https://bartendersoftware.com/es/resources/printer-drivers/argox/argox-os-214-zip
#   - Argox:     https://www.argox.com/download/
# Pak een .zip uit, of gebruik de map waarin het .inf-bestand staat. Een .exe-installer
# (Loftware/BarTender) kun je ook gewoon uitvoeren: dan hoef je dit script alleen voor de printer.
#
# Voorbeelden:
#   .\install-driver.ps1 -DriverPath C:\Downloads\argox-driver
#   .\install-driver.ps1 -DriverPath C:\Downloads\argox.zip -Port USB001
#   .\install-driver.ps1 -ListPorts
#   .\install-driver.ps1 -SkipDriverInstall -DriverName "Argox OS-214 plus PPLA" -Port USB001
param(
  [string]$DriverPath,                              # map met .inf of een .zip
  [string]$DriverName,                              # exacte drivernaam; leeg = kiezen uit de gevonden lijst
  [string]$PrinterName = 'Argox OS-214',            # moet overeenkomen met -DefaultPrinter van de app
  [string]$Port,                                    # bijvoorbeeld USB001; leeg = kiezen
  [switch]$ListPorts,
  [switch]$SkipDriverInstall                        # driver staat al in Windows (bijv. via .exe-installer)
)

$ErrorActionPreference = 'Stop'

function Test-Admin {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-UsablePorts {
  Get-PrinterPort | Where-Object { $_.Name -match '^(USB|LPT|COM)\d+' } | Sort-Object Name
}

if ($ListPorts) {
  Write-Host 'Beschikbare poorten (USB-naar-parallel-adapters verschijnen als USB001, USB002, ...):'
  Get-UsablePorts | ForEach-Object { Write-Host "  $($_.Name)  $($_.Description)" }
  return
}

if (-not (Test-Admin)) {
  Write-Host 'Dit script heeft beheerdersrechten nodig. Rechtsklik op install-driver.bat > Als administrator uitvoeren.' -ForegroundColor Red
  exit 1
}

# 1. Driver installeren
if (-not $SkipDriverInstall) {
  if (-not $DriverPath) { Write-Host 'Geef -DriverPath op (map of .zip), of gebruik -SkipDriverInstall.' -ForegroundColor Red; exit 1 }
  if (-not (Test-Path $DriverPath)) { Write-Host "Pad niet gevonden: $DriverPath" -ForegroundColor Red; exit 1 }

  $work = $DriverPath
  if ((Get-Item $DriverPath).PSIsContainer -eq $false) {
    if ($DriverPath -notmatch '\.zip$') { Write-Host 'Alleen een map of .zip wordt ondersteund. Een .exe voer je zelf uit en daarna gebruik je -SkipDriverInstall.' -ForegroundColor Red; exit 1 }
    $work = Join-Path $env:TEMP ('argox-driver-' + [guid]::NewGuid().ToString('N'))
    Expand-Archive -Path $DriverPath -DestinationPath $work -Force
  }

  $infs = @(Get-ChildItem -Path $work -Filter *.inf -Recurse)
  if ($infs.Count -eq 0) { Write-Host 'Geen .inf-bestand gevonden in de driver.' -ForegroundColor Red; exit 1 }

  foreach ($inf in $infs) {
    Write-Host "Driver toevoegen aan Windows: $($inf.FullName)"
    & pnputil.exe /add-driver $inf.FullName /install | Out-Host
  }
}

# 2. Drivernaam bepalen
$drivers = @(Get-PrinterDriver | Where-Object { $_.Name -match 'argox|os-?2' } | Sort-Object Name)
if ($DriverName) {
  if (-not (Get-PrinterDriver -Name $DriverName -ErrorAction SilentlyContinue)) {
    # pnputil zet de driver in de driverstore; Add-PrinterDriver activeert hem als printerdriver.
    try { Add-PrinterDriver -Name $DriverName } catch { Write-Host "Driver '$DriverName' niet gevonden of niet te activeren: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
  }
} else {
  if ($drivers.Count -eq 0) {
    Write-Host 'Nog geen Argox-printerdriver actief. Geef de exacte naam op met -DriverName (staat in het .inf-bestand, onder [Strings]/modelnamen).' -ForegroundColor Yellow
    exit 1
  }
  Write-Host 'Gevonden printerdrivers:'
  for ($i = 0; $i -lt $drivers.Count; $i++) { Write-Host "  [$i] $($drivers[$i].Name)" }
  $pick = Read-Host 'Nummer van de driver (Enter = 0)'
  if (-not $pick) { $pick = 0 }
  $DriverName = $drivers[[int]$pick].Name
}
Write-Host "Driver: $DriverName"

# 3. Poort bepalen
if (-not $Port) {
  $ports = @(Get-UsablePorts)
  if ($ports.Count -eq 0) { Write-Host 'Geen USB/LPT-poort gevonden. Sluit de printer aan en zet hem aan, en probeer opnieuw.' -ForegroundColor Red; exit 1 }
  Write-Host 'Poorten:'
  for ($i = 0; $i -lt $ports.Count; $i++) { Write-Host "  [$i] $($ports[$i].Name)  $($ports[$i].Description)" }
  $pick = Read-Host 'Nummer van de poort van de printer'
  if ($pick -eq '') { Write-Host 'Geen poort gekozen.' -ForegroundColor Red; exit 1 }
  $Port = $ports[[int]$pick].Name
}
Write-Host "Poort: $Port"

# 4. Printer aanmaken (of bijwerken)
if (Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue) {
  Write-Host "Printer '$PrinterName' bestaat al; driver en poort worden bijgewerkt."
  Set-Printer -Name $PrinterName -DriverName $DriverName -PortName $Port
} else {
  Add-Printer -Name $PrinterName -DriverName $DriverName -PortName $Port
}

Write-Host ''
Write-Host "Klaar: printer '$PrinterName' staat klaar." -ForegroundColor Green
Write-Host 'Nog handmatig (kan niet voor elke driver via een script):'
Write-Host '  Voorkeuren voor afdrukken > Pagina-instelling > Type: Continu (variabele lengte)'
Write-Host '  Voorkeuren voor afdrukken > Afhandeling > Etiketsensor: Uit'
Write-Host '  Printer uit/aan en kalibreren (zie README, stap 2).'
