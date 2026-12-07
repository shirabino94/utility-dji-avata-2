# Stabilizza con Gyroflow i video Avata 2, creando DJI_..._stabilized.mp4 accanto all'originale.
# Usa le tue impostazioni salvate nel preset:  S:\Utility DJI Avata 2\Gyroflow preset.gyroflow
# Non cancella e non sovrascrive niente. Gira a priorità bassa, un solo render alla volta.
#
#   Stabilizza.ps1 -File a.mp4,b.mp4    stabilizza questi file (lo usa ImportaAvata dopo l'import)
#   Stabilizza.ps1                      stabilizza le clip Avata 2 in S:\Video DJI che non hanno ancora la versione _stabilized

param(
  [string[]]$File,
  [string]$Elenco,                 # file di testo con un percorso per riga (alternativa a -File)
  [string]$Destinazione = 'S:\Video DJI',
  [string]$Preset = (Join-Path (Split-Path $PSScriptRoot -Parent) 'Gyroflow preset.gyroflow'),
  [switch]$SenzaFinestre
)

$ErrorActionPreference = 'Stop'
$LogTesto = Join-Path $PSScriptRoot 'stabilizza.log'
$Suffisso = '_stabilized'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Log([string]$msg) {
  $riga = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
  Add-Content -LiteralPath $LogTesto -Value $riga -Encoding UTF8
  Write-Host $riga
}

function Notifica([string]$testo, [string]$tipo = 'Info') {
  if ($SenzaFinestre) { return }
  $n = New-Object System.Windows.Forms.NotifyIcon
  $n.Icon = [System.Drawing.SystemIcons]::Information
  $n.Visible = $true
  $n.BalloonTipTitle = 'Stabilizzazione Gyroflow'
  $n.BalloonTipText = $testo
  $n.BalloonTipIcon = $tipo
  $n.ShowBalloonTip(8000)
  Start-Sleep -Seconds 9
  $n.Dispose()
}

function Trova-Gyroflow {
  $pkg = Get-AppxPackage -Name '*Gyroflow*' -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
  if ($pkg) { $exe = Join-Path $pkg.InstallLocation 'Gyroflow.exe'; if (Test-Path -LiteralPath $exe) { return $exe } }
  foreach ($p in "$env:ProgramFiles\Gyroflow\Gyroflow.exe", "$env:LOCALAPPDATA\Programs\Gyroflow\Gyroflow.exe") {
    if (Test-Path -LiteralPath $p) { return $p }
  }
  $null
}

function Ha-Stabilizzato([IO.FileInfo]$f) {
  @(Get-ChildItem -LiteralPath $f.DirectoryName -File -Filter "$($f.BaseName)$Suffisso.*" -ErrorAction SilentlyContinue).Count -gt 0
}

# Un solo processo di stabilizzazione alla volta: gli altri aspettano il loro turno
$mutex = New-Object System.Threading.Mutex($false, 'Local\StabilizzaVideoDJI')
try { [void]$mutex.WaitOne() } catch [System.Threading.AbandonedMutexException] { }

try {
  # Quali file
  if ($Elenco -and (Test-Path -LiteralPath $Elenco)) {
    $File = @(Get-Content -LiteralPath $Elenco -Encoding UTF8 | Where-Object { $_.Trim() })
    Remove-Item -LiteralPath $Elenco -Force
  }
  if ($File) {
    $candidati = @($File | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Get-Item -LiteralPath $_ })
  } else {
    $candidati = @(Get-ChildItem -LiteralPath $Destinazione -Directory -ErrorAction SilentlyContinue |
      ForEach-Object { Join-Path $_.FullName 'Avata 2' } | Where-Object { Test-Path -LiteralPath $_ } |
      ForEach-Object { Get-ChildItem -LiteralPath $_ -File })
  }
  $daFare = @($candidati | Where-Object {
      @('.mp4', '.mov') -contains $_.Extension.ToLower() -and
      $_.BaseName -notmatch "$Suffisso$" -and
      -not (Ha-Stabilizzato $_) })
  if (-not $daFare.Count) { Log 'Stabilizzazione: niente da fare.'; return }

  if (-not (Test-Path -LiteralPath $Preset)) {
    Log "Stabilizzazione saltata: manca il preset $Preset"
    Notifica "Manca il preset di Gyroflow, quindi $($daFare.Count) clip non sono state stabilizzate. Salvalo come `"$Preset`" e avvia Stabilizza.bat." 'Warning'
    return
  }
  $exe = Trova-Gyroflow
  if (-not $exe) { Log 'Stabilizzazione saltata: Gyroflow non trovato.'; Notifica 'Gyroflow non è installato: stabilizzazione saltata.' 'Warning'; return }

  Log "Stabilizzazione: $($daFare.Count) clip con il preset $(Split-Path $Preset -Leaf)"
  $ok = 0; $ko = 0
  foreach ($f in $daFare) {
    $argomenti = @('--preset', "`"$Preset`"", '-t', $Suffisso, '--', "`"$($f.FullName)`"")
    $inizio = Get-Date
    $p = Start-Process -FilePath $exe -ArgumentList $argomenti -WindowStyle Hidden -PassThru
    try { $p.PriorityClass = 'BelowNormal' } catch { }
    $p.WaitForExit()
    $creati = @(Get-ChildItem -LiteralPath $f.DirectoryName -File -Filter "$($f.BaseName)$Suffisso.*" -ErrorAction SilentlyContinue |
                Where-Object { $_.Extension -ne '.tmp' -and $_.Length -gt 1MB })
    $minuti = [math]::Round(((Get-Date) - $inizio).TotalMinutes, 1)
    if ($p.ExitCode -eq 0 -and $creati.Count) { $ok++; Log "  OK  $($f.Name) -> $($creati[0].Name) ($minuti min)" }
    else { $ko++; Log "  ERRORE  $($f.Name): Gyroflow ha restituito il codice $($p.ExitCode) ($minuti min)" }
  }
  $esito = "Stabilizzate $ok clip"
  if ($ko) { $esito += ", $ko non riuscite (vedi stabilizza.log)" }
  Log $esito
  Notifica $esito $(if ($ko) { 'Warning' } else { 'Info' })
} finally {
  $mutex.ReleaseMutex()
}
