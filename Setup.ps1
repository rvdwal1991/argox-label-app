# Eenmalige installatie van Argox Label: driver + printer + snelkoppeling.
# Start met Setup.bat (dubbelklik). Draait als beheerder.
# Bewust alleen ASCII in dit bestand: Windows PowerShell 5.1 leest BOM-loze bestanden als ANSI.
#
# Wat het doet:
#   1. Zoekt het Seagull-driverpakket (Argox_*.exe): eerst in drivers\ (zit in deze repo), dan Downloads/Bureaublad.
#   2. Pakt het uit (de .exe is een CAB met een uitpakprogramma ervoor) naar een tijdelijke map.
#   3. Installeert driver + printer met de DriverWizard van Seagull in stille opdrachtregelmodus.
#   4. Maakt een snelkoppeling "Argox Label" op het Bureaublad en in het Startmenu.
#
# Opties:
#   -DriverExe <pad>   het driverpakket (.exe) of een al uitgepakte map met DriverWizard.exe
#   -Port <naam>       bijvoorbeeld USB001 of LPT1 (anders wordt gezocht of gevraagd)
#   -PrinterName       naam in Windows (standaard 'Argox OS-214', de naam die de app verwacht)
#   -Model             drivermodel (standaard 'Argox OS-214 plus PPLA')
#   -TrustPublisher    zet het Seagull-certificaat bij Vertrouwde uitgevers (voorkomt een Windows-vraag)
#   -NoShortcut        geen snelkoppelingen maken
#   -NoStart           app niet starten na afloop
param(
  [string]$DriverExe,
  [string]$Port,
  [string]$PrinterName = 'Argox OS-214',
  [string]$Model = 'Argox OS-214 plus PPLA',
  [switch]$TrustPublisher,
  [switch]$NoShortcut,
  [switch]$NoStart
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$DriverUrl = 'https://drivers.loftware.com/brand/argox/argox-os-214-plus-ppla'

function Step($t)  { Write-Host ''; Write-Host "== $t" -ForegroundColor Cyan }
function Ok($t)    { Write-Host "   OK: $t" -ForegroundColor Green }
function Warn($t)  { Write-Host "   LET OP: $t" -ForegroundColor Yellow }
function Fail($t)  { Write-Host ''; Write-Host "MISLUKT: $t" -ForegroundColor Red; exit 1 }

function Test-Admin {
  $id = [Security.Principal.WindowsIdentity]::GetCurrent()
  (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Zoekt in de eerste 4 MB van de .exe de echte CAB (MSCF-kop met geldige versie en lengte).
# Geeft @(offset, lengte) of $null. Staat los van Windows-functies zodat het overal te testen is.
function Find-CabInExe([string]$Path) {
  $len = (Get-Item $Path).Length
  $scan = [int][Math]::Min($len, 4MB)
  $fs = [IO.File]::OpenRead($Path)
  try {
    $buf = New-Object byte[] $scan
    $null = $fs.Read($buf, 0, $scan)
  } finally { $fs.Close() }
  $i = 0
  while ($true) {
    $i = [Array]::IndexOf($buf, [byte]0x4D, $i)
    if ($i -lt 0 -or $i + 36 -gt $scan) { return $null }
    if ($buf[$i+1] -eq 0x53 -and $buf[$i+2] -eq 0x43 -and $buf[$i+3] -eq 0x46) {
      $reserved = [BitConverter]::ToUInt32($buf, $i + 4)
      $cb       = [BitConverter]::ToUInt32($buf, $i + 8)
      $minor = $buf[$i + 24]; $major = $buf[$i + 25]
      if ($reserved -eq 0 -and $major -eq 1 -and $minor -eq 3 -and $cb -gt 1MB -and ($i + $cb) -le $len) {
        return @($i, [long]$cb)
      }
    }
    $i++
  }
}

function Export-Cab([string]$Exe, [long]$Offset, [long]$Length, [string]$CabPath) {
  $in = [IO.File]::OpenRead($Exe)
  $out = [IO.File]::Create($CabPath)
  try {
    $null = $in.Seek($Offset, 'Begin')
    $buf = New-Object byte[] (4MB)
    $left = $Length
    while ($left -gt 0) {
      $n = $in.Read($buf, 0, [int][Math]::Min($buf.Length, $left))
      if ($n -le 0) { throw 'Onverwacht einde van het bestand.' }
      $out.Write($buf, 0, $n)
      $left -= $n
    }
  } finally { $in.Close(); $out.Close() }
}

function Find-Wizard([string]$Dir) {
  if (-not (Test-Path $Dir)) { return $null }
  Get-ChildItem -Path $Dir -Filter DriverWizard.exe -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
}

if (-not (Test-Admin)) { Fail 'Start dit via Setup.bat (die vraagt om beheerdersrechten).' }

Write-Host 'Argox Label - installatie' -ForegroundColor White

# --- 0. Al klaar? -------------------------------------------------------------
$existing = Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue
$needDriver = -not $existing
if ($existing) { Step 'Printer'; Ok "'$PrinterName' bestaat al, driverinstallatie wordt overgeslagen." }

if ($needDriver) {
  # --- 1. Pakket zoeken -------------------------------------------------------
  Step 'Driverpakket zoeken'
  $wizard = $null
  $exe = $null

  if ($DriverExe) {
    if (-not (Test-Path $DriverExe)) { Fail "Pad niet gevonden: $DriverExe" }
    if ((Get-Item $DriverExe).PSIsContainer) { $wizard = Find-Wizard $DriverExe; if (-not $wizard) { Fail 'Geen DriverWizard.exe in die map.' } }
    else { $exe = Get-Item $DriverExe }
  } else {
    # al eerder uitgepakt door het uitpakprogramma van Seagull?
    $desk = [Environment]::GetFolderPath('Desktop')
    $wizard = Find-Wizard (Join-Path $desk 'Argox')
    if (-not $wizard) {
      $dirs = @((Join-Path $Root 'drivers'), $Root, (Join-Path $env:USERPROFILE 'Downloads'), $desk) | Select-Object -Unique
      foreach ($d in $dirs) {
        $found = Get-ChildItem -Path $d -Filter 'Argox_*.exe' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($found) { $exe = $found; break }
      }
    }
    while (-not $wizard -and -not $exe) {
      Warn 'Geen driverpakket (Argox_*.exe) gevonden in drivers\, Downloads of Bureaublad.'
      Write-Host "   Download 'Argox OS-214 plus PPLA' (Windows) van: $DriverUrl"
      Write-Host '   (Loftware vraagt om een formulier; dat kan niet automatisch.)'
      try { Start-Process $DriverUrl } catch { }
      $in = Read-Host '   Zet het bestand in Downloads en druk Enter, of plak hier het volledige pad (Q = stoppen)'
      if ($in -match '^[qQ]$') { Fail 'Gestopt door gebruiker.' }
      if ($in) { $in = $in.Trim('"'); if (Test-Path $in) { $exe = Get-Item $in; break } else { Warn "Niet gevonden: $in" } }
      $dirs = @((Join-Path $Root 'drivers'), $Root, (Join-Path $env:USERPROFILE 'Downloads'), $desk) | Select-Object -Unique
      foreach ($d in $dirs) {
        $found = Get-ChildItem -Path $d -Filter 'Argox_*.exe' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($found) { $exe = $found; break }
      }
    }
  }

  # --- 2. Uitpakken -----------------------------------------------------------
  if (-not $wizard) {
    Ok "Pakket: $($exe.FullName)"
    Step 'Uitpakken (kan een minuut duren)'
    $work = Join-Path $env:TEMP 'ArgoxDriver'
    if (Test-Path $work) { Remove-Item $work -Recurse -Force }
    New-Item -ItemType Directory -Path $work | Out-Null
    $cab = Find-CabInExe $exe.FullName
    if ($cab) {
      $cabFile = Join-Path $work 'pakket.cab'
      Export-Cab $exe.FullName $cab[0] $cab[1] $cabFile
      $dest = Join-Path $work 'inhoud'
      New-Item -ItemType Directory -Path $dest | Out-Null
      & expand.exe -F:* $cabFile $dest | Out-Null
      Remove-Item $cabFile -Force -ErrorAction SilentlyContinue
      $wizard = Find-Wizard $dest
      if ($wizard -and -not (Test-Path (Join-Path $wizard.DirectoryName 'x64'))) { $wizard = $null }
    }
    if ($wizard) { Ok "Uitgepakt naar $($wizard.DirectoryName)" }
    else {
      Warn 'Zelf uitpakken lukte niet; ik start het uitpakprogramma van Seagull.'
      Write-Host '   Accepteer de licentie en kies Uitpakken (standaardmap: Bureaublad\Argox\12.5.0). Sluit het daarna af.'
      Start-Process -FilePath $exe.FullName -Wait
      $wizard = Find-Wizard (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Argox')
      if (-not $wizard) { Fail 'DriverWizard.exe niet gevonden na uitpakken.' }
    }
  } else { Ok "Uitgepakt pakket: $($wizard.DirectoryName)" }

  if ($TrustPublisher) {
    $cer = Join-Path $wizard.DirectoryName 'SeagullPublisher.cer'
    if (Test-Path $cer) { & certutil.exe -addstore -f TrustedPublisher $cer | Out-Null; Ok 'Seagull-certificaat bij Vertrouwde uitgevers gezet.' }
  }

  # --- 3. Poort ---------------------------------------------------------------
  Step 'Poort bepalen'
  if (-not $Port) {
    $ports = @(Get-PrinterPort | Where-Object { $_.Name -match '^(USB|LPT)\d+$' } | Sort-Object Name)
    $usb = @($ports | Where-Object { $_.Name -like 'USB*' })
    if ($usb.Count -eq 1) { $Port = $usb[0].Name; Ok "Een USB-printerpoort gevonden: $Port" }
    elseif ($ports.Count -gt 0) {
      Write-Host '   Gevonden poorten:'
      for ($k = 0; $k -lt $ports.Count; $k++) { Write-Host "     [$k] $($ports[$k].Name)  $($ports[$k].Description)" }
      Write-Host '   Tip: zet de Argox aan en sluit hem aan voordat je kiest; een adapter verschijnt als USB001, USB002, ...'
      $pick = Read-Host '   Nummer van de poort van de Argox (of typ een poortnaam)'
      if ($pick -match '^\d+$' -and [int]$pick -lt $ports.Count) { $Port = $ports[[int]$pick].Name } elseif ($pick) { $Port = $pick }
    }
    if (-not $Port) {
      $Port = Read-Host '   Geen poort gevonden. Zet de printer aan en typ de poortnaam (bijv. USB001 of LPT1)'
    }
    if (-not $Port) { Fail 'Geen poort opgegeven.' }
  }
  Ok "Poort: $Port"

  # --- 4. Driver en printer installeren --------------------------------------
  Step "Driver en printer '$PrinterName' installeren"
  $argList = "install /name:`"$PrinterName`" /model:`"$Model`" /port:`"$Port`""
  Write-Host "   DriverWizard.exe $argList"
  $p = Start-Process -FilePath $wizard.FullName -ArgumentList $argList -WorkingDirectory $wizard.DirectoryName -PassThru
  $deadline = (Get-Date).AddSeconds(180)
  while ((Get-Date) -lt $deadline) {
    if (Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue) { break }
    if ($p.HasExited -and $p.ExitCode -ne 0 -and -not (Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Seconds 2
  }
  if (-not (Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue)) {
    Fail "Printer '$PrinterName' is niet aangemaakt. Staat de naam van het model goed ('$Model')? Probeer anders DriverWizard.exe zelf (zie README)."
  }
  Ok "Printer '$PrinterName' staat in Windows."
}

# --- 5. Snelkoppelingen ---------------------------------------------------------
if (-not $NoShortcut) {
  Step 'Snelkoppeling maken'
  $sh = New-Object -ComObject WScript.Shell
  $targets = @(
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Argox Label.lnk'),
    (Join-Path ([Environment]::GetFolderPath('Programs')) 'Argox Label.lnk')
  )
  foreach ($t in $targets) {
    $lnk = $sh.CreateShortcut($t)
    $lnk.TargetPath = Join-Path $Root 'start.bat'
    $lnk.WorkingDirectory = $Root
    $lnk.WindowStyle = 7
    $lnk.Description = 'Argox Label starten'
    $ico = Join-Path $Root 'argox-label.ico'
    if (Test-Path $ico) { $lnk.IconLocation = $ico }
    $lnk.Save()
    Ok $t
  }
}

Write-Host ''
Write-Host 'Klaar.' -ForegroundColor Green
Write-Host 'Nog eenmalig, als je rol geen spleten tussen de labels heeft (zie README, stap 2):'
Write-Host '  Printers en scanners > Argox OS-214 > Voorkeuren voor afdrukken'
Write-Host '  Pagina-instelling: Type = Continu (variabele lengte); Afhandeling: Etiketsensor = Uit'
Write-Host '  Daarna de printer uit/aan en kalibreren.'

if (-not $NoStart) {
  Write-Host ''
  Write-Host 'De app wordt gestart...'
  Start-Process -FilePath (Join-Path $Root 'start.bat') -WorkingDirectory $Root
}
