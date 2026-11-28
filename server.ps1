# Lokale label-app voor de Argox OS-214.
# Draait alleen op 127.0.0.1 (niet bereikbaar vanaf het netwerk). Geen installatie nodig.
# Start met start.bat, of:  powershell -NoProfile -ExecutionPolicy Bypass -File server.ps1 -Open
# Bewust alleen ASCII in dit bestand: Windows PowerShell 5.1 leest BOM-loze bestanden als ANSI.

param(
  [int]$Port = 8765,
  [string]$DefaultPrinter = 'Argox OS-214',
  [switch]$Open
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$DotsPerInch  = 203.2        # OS-214: 8 punten per mm
$MaxBodyBytes = 10MB
$MaxWidthMm   = 104
$MaxHeightPx  = 8000         # = 1000 mm
$IndexFile    = Join-Path $PSScriptRoot 'web\index.html'
$OwnOrigin    = "http://127.0.0.1:$Port"

function Write-Response($ctx, [int]$status, [string]$contentType, [byte[]]$bytes, [hashtable]$extraHeaders) {
  $r = $ctx.Response
  $r.StatusCode = $status
  $r.ContentType = $contentType
  $r.Headers['Cache-Control'] = 'no-store'
  $r.Headers['X-Content-Type-Options'] = 'nosniff'
  if ($extraHeaders) { foreach ($k in $extraHeaders.Keys) { $r.Headers[$k] = $extraHeaders[$k] } }
  $r.ContentLength64 = $bytes.Length
  $r.OutputStream.Write($bytes, 0, $bytes.Length)
  $r.OutputStream.Close()
}

function Write-Json($ctx, [int]$status, $obj) {
  $json = $obj | ConvertTo-Json -Depth 6 -Compress
  Write-Response $ctx $status 'application/json; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes($json)) $null
}

function Get-FontNames {
  $fc = New-Object System.Drawing.Text.InstalledFontCollection
  @($fc.Families | ForEach-Object { $_.Name })
}

function Get-PrinterNames {
  @([System.Drawing.Printing.PrinterSettings]::InstalledPrinters)
}

$ErrorStates = @('Error', 'PaperJam', 'PaperOut', 'PaperProblem', 'Offline', 'NotAvailable', 'UserIntervention', 'DoorOpen', 'OutOfMemory', 'NoToner', 'Paused', 'PendingDeletion', 'ServerUnknown', 'OutputBinFull')

# Controle voor endpoints die iets lezen of wijzigen: alleen de eigen pagina mag ze aanroepen.
function Test-AppRequest($ctx) {
  $req = $ctx.Request
  if ($req.Headers['X-Label-App'] -ne '1') { Write-Json $ctx 403 @{ ok = $false; message = 'Verzoek geweigerd.' }; return $false }
  $origin = $req.Headers['Origin']
  if ($origin -and $origin -ne $OwnOrigin) { Write-Json $ctx 403 @{ ok = $false; message = 'Verzoek geweigerd (origin).' }; return $false }
  return $true
}

function Get-RequestedPrinter($ctx) {
  $printer = [string]$ctx.Request.QueryString['printer']
  if ((Get-PrinterNames) -notcontains $printer) { Write-Json $ctx 400 @{ ok = $false; message = "Onbekende printer: $printer" }; return $null }
  return $printer
}

# Geeft de status van de Windows-printerwachtrij terug. Let op: Windows ziet alleen wat de driver
# en poort doorgeven; een knipperend lampje op de printer zelf komt hier niet altijd in terecht.
function Invoke-StatusRequest($ctx) {
  if (-not (Test-AppRequest $ctx)) { return }
  $printer = Get-RequestedPrinter $ctx
  if (-not $printer) { return }
  $p = Get-Printer -Name $printer -ErrorAction Stop
  $pStatus = [string]$p.PrinterStatus
  $jobs = @(Get-PrintJob -PrinterName $printer -ErrorAction SilentlyContinue | ForEach-Object { @{ id = $_.Id; status = [string]$_.JobStatus } })
  $err = $false
  foreach ($s in ($pStatus -split ',\s*')) { if ($ErrorStates -contains $s) { $err = $true } }
  foreach ($j in $jobs) { if ($j.status -match 'Error|Offline|PaperOut|Blocked|UserIntervention') { $err = $true } }
  $state = if ($err) { 'error' } elseif ($jobs.Count -gt 0) { 'printing' } else { 'idle' }
  Write-Json $ctx 200 @{ ok = $true; state = $state; printerStatus = $pStatus; jobs = $jobs }
}

# Verwijdert alleen de opdrachten van de gekozen printer, op expliciete klik van de gebruiker.
function Invoke-ClearQueueRequest($ctx) {
  if (-not (Test-AppRequest $ctx)) { return }
  $printer = Get-RequestedPrinter $ctx
  if (-not $printer) { return }
  $removed = 0
  foreach ($j in @(Get-PrintJob -PrinterName $printer -ErrorAction SilentlyContinue)) {
    try { Remove-PrintJob -PrinterName $printer -ID $j.Id -ErrorAction Stop; $removed++ } catch { }
  }
  Write-Json $ctx 200 @{ ok = $true; removed = $removed }
}

function Invoke-LabelPrint {
  param([System.Drawing.Image]$Image, [string]$Printer, [int]$Copies, [bool]$Dry)

  $wH = [int][math]::Round($Image.Width  / $DotsPerInch * 100)   # honderdsten inch
  $hH = [int][math]::Round($Image.Height / $DotsPerInch * 100)

  $doc = New-Object System.Drawing.Printing.PrintDocument
  try {
    $doc.PrinterSettings.PrinterName = $Printer
    if (-not $doc.PrinterSettings.IsValid) { throw "Printer '$Printer' is niet geldig of niet beschikbaar." }
    $doc.DocumentName = 'Label'
    $doc.DefaultPageSettings.PaperSize = New-Object System.Drawing.Printing.PaperSize('Label', $wH, $hH)
    $doc.DefaultPageSettings.Margins = New-Object System.Drawing.Printing.Margins(0, 0, 0, 0)
    $doc.OriginAtMargins = $false
    $doc.PrintController = New-Object System.Drawing.Printing.StandardPrintController

    $script:printImage = $Image
    $script:pageW = [single]$wH
    $script:pageH = [single]$hH
    $doc.add_PrintPage({
      param($sender, $e)
      $g = $e.Graphics
      $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
      $g.PixelOffsetMode   = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
      $g.DrawImage($script:printImage, [single]0, [single]0, $script:pageW, $script:pageH)
      $e.HasMorePages = $false
    })

    if (-not $Dry) {
      for ($i = 0; $i -lt $Copies; $i++) { $doc.Print() }
    }
  }
  finally { $doc.Dispose() }

  $wMm = [math]::Round($Image.Width  / 8.0, 1)
  $hMm = [math]::Round($Image.Height / 8.0, 1)
  return @{ widthMm = $wMm; heightMm = $hMm; paperHundredthsInch = "$wH x $hH" }
}

function Invoke-PrintRequest($ctx) {
  $req = $ctx.Request

  # Alleen eigen pagina: aangepaste header dwingt CORS-preflight af, die we nooit goedkeuren.
  if ($req.Headers['X-Label-App'] -ne '1') { Write-Json $ctx 403 @{ ok = $false; message = 'Verzoek geweigerd.' }; return }
  $origin = $req.Headers['Origin']
  if ($origin -and $origin -ne $OwnOrigin) { Write-Json $ctx 403 @{ ok = $false; message = 'Verzoek geweigerd (origin).' }; return }
  if ($req.ContentType -ne 'image/png') { Write-Json $ctx 400 @{ ok = $false; message = 'Verwacht een PNG-afbeelding.' }; return }
  if ($req.ContentLength64 -le 0 -or $req.ContentLength64 -gt $MaxBodyBytes) { Write-Json $ctx 413 @{ ok = $false; message = 'Afbeelding ontbreekt of is te groot.' }; return }

  $q = $req.QueryString
  $widthMm = 0.0
  $copies = 0
  $okW = [double]::TryParse([string]$q['widthMm'], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$widthMm)
  $okC = [int]::TryParse([string]$q['copies'], [ref]$copies)
  $dry = ([string]$q['dry'] -eq '1')
  $printer = [string]$q['printer']
  if (-not $okW -or $widthMm -lt 10 -or $widthMm -gt $MaxWidthMm) { Write-Json $ctx 400 @{ ok = $false; message = "Rolbreedte moet tussen 10 en $MaxWidthMm mm liggen." }; return }
  if (-not $okC -or $copies -lt 1 -or $copies -gt 20) { Write-Json $ctx 400 @{ ok = $false; message = 'Aantal kopieen moet tussen 1 en 20 liggen.' }; return }
  if ((Get-PrinterNames) -notcontains $printer) { Write-Json $ctx 400 @{ ok = $false; message = "Onbekende printer: $printer" }; return }

  $ms = New-Object System.IO.MemoryStream
  $req.InputStream.CopyTo($ms)
  if ($ms.Length -gt $MaxBodyBytes) { Write-Json $ctx 413 @{ ok = $false; message = 'Afbeelding is te groot.' }; return }
  $bytes = $ms.ToArray()
  $isPng = ($bytes.Length -ge 8 -and $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50 -and $bytes[2] -eq 0x4E -and $bytes[3] -eq 0x47)
  if (-not $isPng) { Write-Json $ctx 400 @{ ok = $false; message = 'Geen geldige PNG.' }; return }

  $imgStream = New-Object System.IO.MemoryStream(, $bytes)
  $img = [System.Drawing.Image]::FromStream($imgStream)
  try {
    if ($img.Width -lt 80 -or $img.Width -gt ($MaxWidthMm * 8 + 2) -or $img.Height -lt 16 -or $img.Height -gt $MaxHeightPx) {
      Write-Json $ctx 400 @{ ok = $false; message = "Afmetingen niet toegestaan ($($img.Width) x $($img.Height) punten)." }; return
    }
    if ([math]::Abs($img.Width - $widthMm * 8) -gt 2) {
      Write-Json $ctx 400 @{ ok = $false; message = 'Breedte van de afbeelding komt niet overeen met de rolbreedte.' }; return
    }
    $info = Invoke-LabelPrint -Image $img -Printer $printer -Copies $copies -Dry $dry
    $msg = if ($dry) { 'Controle gelukt, er is niets afgedrukt.' } else { "Verstuurd naar $printer ($copies x)." }
    Write-Json $ctx 200 @{ ok = $true; dry = $dry; message = $msg; info = $info }
  }
  finally { $img.Dispose(); $imgStream.Dispose(); $ms.Dispose() }
}

function Invoke-Request($ctx) {
  $req = $ctx.Request
  $path = $req.Url.AbsolutePath
  $method = $req.HttpMethod

  if ($method -eq 'GET' -and ($path -eq '/' -or $path -eq '/index.html')) {
    $html = [IO.File]::ReadAllBytes($IndexFile)
    $csp = @{ 'Content-Security-Policy' = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'" }
    Write-Response $ctx 200 'text/html; charset=utf-8' $html $csp
    return
  }
  if ($method -eq 'GET' -and $path -eq '/favicon.ico') { Write-Response $ctx 204 'image/x-icon' ([byte[]]@()) $null; return }
  if ($method -eq 'GET' -and $path -eq '/api/config') {
    $printers = Get-PrinterNames
    $default = if ($printers -contains $DefaultPrinter) { $DefaultPrinter } elseif ($printers.Count -gt 0) { $printers[0] } else { '' }
    Write-Json $ctx 200 @{ printers = @($printers); defaultPrinter = $default; fonts = @(Get-FontNames); maxWidthMm = $MaxWidthMm; maxHeightMm = ($MaxHeightPx / 8) }
    return
  }
  if ($method -eq 'POST' -and $path -eq '/api/print') { Invoke-PrintRequest $ctx; return }
  if ($method -eq 'GET' -and $path -eq '/api/status') { Invoke-StatusRequest $ctx; return }
  if ($method -eq 'POST' -and $path -eq '/api/clear-queue') { Invoke-ClearQueueRequest $ctx; return }

  Write-Json $ctx 404 @{ ok = $false; message = 'Niet gevonden.' }
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("$OwnOrigin/")
try { $listener.Start() }
catch {
  # Waarschijnlijk draait de app al (bijvoorbeeld door de opstartmap): dan alleen de pagina openen.
  if ($Open) {
    Write-Host "Poort $Port is al in gebruik; de app draait waarschijnlijk al. De pagina wordt geopend."
    Start-Process "$OwnOrigin/"
    exit 0
  }
  Write-Host "Kan niet starten op poort $Port (is hij al in gebruik?): $($_.Exception.Message)"
  exit 1
}

Write-Host "Label-app draait op $OwnOrigin/  (stoppen: Ctrl+C of dit venster sluiten)"
if ($Open) { Start-Process "$OwnOrigin/" }

try {
  while ($listener.IsListening) {
    $task = $listener.GetContextAsync()
    while (-not $task.Wait(500)) { }
    $ctx = $task.Result
    try {
      Invoke-Request $ctx
      Write-Host ("{0:HH:mm:ss} {1} {2} -> {3}" -f (Get-Date), $ctx.Request.HttpMethod, $ctx.Request.Url.AbsolutePath, $ctx.Response.StatusCode)
    }
    catch {
      Write-Host ("{0:HH:mm:ss} FOUT: {1}" -f (Get-Date), $_.Exception.Message)
      try { Write-Json $ctx 500 @{ ok = $false; message = $_.Exception.Message } } catch { }
    }
  }
}
finally { $listener.Stop(); $listener.Close() }
