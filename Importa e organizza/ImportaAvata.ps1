# Importa i video DJI (Avata 2, ma anche Osmo Pocket 3) in  S:\Video DJI\AAAA-MM-GG Luogo\<dispositivo>
# Copia soltanto: sul drone non viene cancellato niente.
# Ogni file copiato viene annotato in registro_import.csv, così non viene più ricopiato
# anche se in seguito lo stabilizzi, lo rinomini o lo cancelli dal disco.
#
#   ImportaAvata.ps1 -Sorveglia      resta in attesa e importa da solo quando colleghi il drone (avvio automatico)
#   ImportaAvata.ps1                 controlla subito tutte le unità collegate
#   ImportaAvata.ps1 -Sorgente E:\   importa subito da E:\

param(
  [string]$Sorgente,
  [string]$Destinazione = 'S:\Video DJI',
  [switch]$Sorveglia,
  [switch]$SenzaFinestre,          # solo per prove: nessuna finestra, usa i nomi proposti
  [string]$NomePredefinito = 'Volo'
)

$ErrorActionPreference = 'Stop'
$ScriptDir  = $PSScriptRoot
$Registro   = Join-Path $ScriptDir 'registro_import.csv'
$LogTesto   = Join-Path $ScriptDir 'importa_dji.log'
$Estensioni = @('.mp4', '.mov', '.jpg', '.dng')   # le anteprime .LRF e i sottotitoli .SRT non vengono copiati
$Dispositivi = @('Avata 2', 'Osmo Pocket 3')

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

function Log([string]$msg) {
  $riga = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
  Add-Content -LiteralPath $LogTesto -Value $riga -Encoding UTF8
  Write-Host $riga
}

function Notifica([string]$titolo, [string]$testo) {
  if ($SenzaFinestre) { return }
  $n = New-Object System.Windows.Forms.NotifyIcon
  $n.Icon = [System.Drawing.SystemIcons]::Information
  $n.Visible = $true
  $n.BalloonTipTitle = $titolo
  $n.BalloonTipText = $testo
  $n.ShowBalloonTip(5000)
  Start-Sleep -Seconds 6
  $n.Dispose()
}

function Trova-FileDJI([string]$root) {
  $dcim = Join-Path $root 'DCIM'
  if (-not (Test-Path -LiteralPath $dcim -PathType Container)) { return @() }
  @(Get-ChildItem -LiteralPath $dcim -File -Recurse -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'DJI_*' -and ($Estensioni -contains $_.Extension.ToLower()) })
}

# Giorno di registrazione: dal nome (DJI_20261114165510_0059_D.MP4), altrimenti dalla data del file
function Giorno-Registrazione($f) {
  if ($f.Name -match '^DJI_(\d{4})(\d{2})(\d{2})\d{6}') { return '{0}-{1}-{2}' -f $Matches[1], $Matches[2], $Matches[3] }
  '{0:yyyy-MM-dd}' -f $f.LastWriteTime
}

function Modello-Unita([string]$root) {
  $l = $root.Substring(0, 1)
  $parti = @()
  try { $parti += (Get-Partition -DriveLetter $l -ErrorAction Stop | Get-Disk -ErrorAction Stop).FriendlyName } catch {}
  try { $parti += (Get-Volume -DriveLetter $l -ErrorAction Stop).FileSystemLabel } catch {}
  $s = (($parti | Where-Object { $_ }) -join ' / ')
  if ($s) { $s } else { 'modello sconosciuto' }
}

function Cartella-Dispositivo([string]$modello) {
  if ($modello -match 'Osmo|Pocket') { return 'Osmo Pocket 3' }
  'Avata 2'
}

# Nomi di tutti i file già presenti in Video DJI o già importati in passato
function Nomi-Esistenti {
  $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
  Get-ChildItem -LiteralPath $Destinazione -File -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object { [void]$set.Add($_.Name) }
  if (Test-Path -LiteralPath $Registro) { Import-Csv -LiteralPath $Registro | ForEach-Object { [void]$set.Add($_.File) } }
  , $set
}

function Gia-Importato($f, $set) {
  $base = [IO.Path]::GetFileNameWithoutExtension($f.Name)
  $set.Contains($f.Name) -or $set.Contains("${base}_stabilized.mp4")
}

# Luoghi già usati per quel giorno, es. '2026-11-14' -> 'Corsalone'
function Luoghi-DelGiorno([string]$giorno) {
  @(Get-ChildItem -LiteralPath $Destinazione -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like "$giorno *" } |
    ForEach-Object { $_.Name.Substring($giorno.Length).Trim() })
}

function Pulisci([string]$nome) { ($nome -replace '[\\/:*?"<>|]', '').Trim() }

function GB($byte) { '{0:N1} GB' -f ($byte / 1GB) }

function Mostra-Dialogo($root, $modello, $disp, $gruppi, $luoghi) {
  $font = New-Object System.Drawing.Font('Segoe UI', 10)
  $f = New-Object System.Windows.Forms.Form
  $f.Text = 'Nuovi video DJI'
  $f.Font = $font
  $f.FormBorderStyle = 'FixedDialog'
  $f.MaximizeBox = $false
  $f.MinimizeBox = $false
  $f.StartPosition = 'CenterScreen'
  $f.TopMost = $true

  $nFile = ($gruppi | ForEach-Object { $_.Count } | Measure-Object -Sum).Sum
  $byte  = ($gruppi | ForEach-Object { $_.Group } | ForEach-Object { $_.Length } | Measure-Object -Sum).Sum
  $y = 15
  $intro = New-Object System.Windows.Forms.Label
  $intro.SetBounds(15, $y, 560, 62)
  $intro.Text = "Su $root ($modello) ci sono $nFile file nuovi ($(GB $byte)).`r`nScrivi il luogo di ogni giornata: verranno copiati in`r`n$Destinazione\AAAA-MM-GG Luogo\Dispositivo"
  $f.Controls.Add($intro)
  $y += 72

  $lD = New-Object System.Windows.Forms.Label
  $lD.SetBounds(15, $y + 3, 220, 24); $lD.Text = 'Dispositivo'
  $cD = New-Object System.Windows.Forms.ComboBox
  $cD.SetBounds(240, $y, 335, 26); $cD.Items.AddRange($Dispositivi); $cD.Text = $disp
  $f.Controls.AddRange(@($lD, $cD))
  $y += 42

  $caselle = [ordered]@{}
  foreach ($g in $gruppi) {
    $d = [datetime]::ParseExact($g.Name, 'yyyy-MM-dd', $null)
    $gb = ($g.Group | ForEach-Object { $_.Length } | Measure-Object -Sum).Sum
    $l = New-Object System.Windows.Forms.Label
    $l.SetBounds(15, $y + 3, 220, 24)
    $l.Text = ('{0:ddd dd/MM/yyyy} - {1} file, {2}' -f $d, $g.Count, (GB $gb))
    $c = New-Object System.Windows.Forms.ComboBox
    $c.SetBounds(240, $y, 335, 26)
    if ($luoghi[$g.Name].Count) { $c.Items.AddRange([object[]]$luoghi[$g.Name]); $c.Text = $luoghi[$g.Name][0] }
    $f.Controls.AddRange(@($l, $c))
    $caselle[$g.Name] = $c
    $y += 34
  }

  $nota = New-Object System.Windows.Forms.Label
  $nota.SetBounds(15, $y + 4, 560, 22)
  $nota.ForeColor = [System.Drawing.Color]::DimGray
  $nota.Text = "Se lasci vuoto un luogo verrà usato `"$NomePredefinito`". Sul drone non viene cancellato niente."
  $f.Controls.Add($nota)
  $y += 40

  $ok = New-Object System.Windows.Forms.Button
  $ok.SetBounds(355, $y, 105, 32); $ok.Text = 'Importa'; $ok.DialogResult = 'OK'
  $no = New-Object System.Windows.Forms.Button
  $no.SetBounds(470, $y, 105, 32); $no.Text = 'Non ora'; $no.DialogResult = 'Cancel'
  $f.Controls.AddRange(@($ok, $no))
  $f.AcceptButton = $ok
  $f.CancelButton = $no
  $f.ClientSize = New-Object System.Drawing.Size(590, ($y + 48))
  $f.Add_Shown({ $f.Activate(); if ($caselle.Count) { @($caselle.Values)[0].Focus() } })

  if ($f.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
  $nomi = @{}
  foreach ($k in $caselle.Keys) {
    $n = Pulisci $caselle[$k].Text
    $nomi[$k] = if ($n) { $n } else { $NomePredefinito }
  }
  $dn = Pulisci $cD.Text
  @{ Dispositivo = $(if ($dn) { $dn } else { $disp }); Nomi = $nomi }
}

function Importa([string]$root) {
  $root = $root.TrimEnd('\') + '\'
  $tutti = @(Trova-FileDJI $root)
  if (-not $tutti.Count) { return }                 # non è un dispositivo DJI: si ignora
  $script:trovato = $true

  $modello = Modello-Unita $root
  Log "Collegato $root ($modello): $($tutti.Count) file DJI"
  if (-not (Test-Path -LiteralPath $Destinazione -PathType Container)) {
    Log "ERRORE: la cartella $Destinazione non è raggiungibile"
    Notifica 'Importazione DJI' "Non trovo ${Destinazione}: il disco è collegato?"
    return
  }

  $esistenti = Nomi-Esistenti
  $nuovi = @($tutti | Where-Object { -not (Gia-Importato $_ $esistenti) })
  if (-not $nuovi.Count) {
    Log 'Nessun file nuovo.'
    Notifica 'Importazione DJI' "Tutti i video su $root sono già stati importati."
    return
  }

  $gruppi = @($nuovi | Group-Object { Giorno-Registrazione $_ } | Sort-Object Name)
  $luoghi = @{}
  foreach ($g in $gruppi) { $luoghi[$g.Name] = @(Luoghi-DelGiorno $g.Name) }
  $disp = Cartella-Dispositivo $modello

  if ($SenzaFinestre) {
    $nomi = @{}
    foreach ($g in $gruppi) { $nomi[$g.Name] = if ($luoghi[$g.Name].Count) { $luoghi[$g.Name][0] } else { $NomePredefinito } }
  } else {
    $r = Mostra-Dialogo $root $modello $disp $gruppi $luoghi
    if (-not $r) { Log 'Importazione rimandata.'; return }
    $disp = $r.Dispositivo
    $nomi = $r.Nomi
  }

  $piano = @(foreach ($g in $gruppi) {
    $cartella = Join-Path (Join-Path $Destinazione ('{0} {1}' -f $g.Name, $nomi[$g.Name])) $disp
    foreach ($f in $g.Group) { [pscustomobject]@{ Da = $f; A = (Join-Path $cartella $f.Name); Cartella = $cartella } }
  })
  $totale = ($piano | ForEach-Object { $_.Da.Length } | Measure-Object -Sum).Sum

  $libero = (Get-PSDrive -Name $Destinazione.Substring(0, 1)).Free
  if ($libero -lt $totale) {
    Log "ERRORE: spazio insufficiente ($(GB $libero) liberi, servono $(GB $totale))"
    if (-not $SenzaFinestre) {
      [void][System.Windows.Forms.MessageBox]::Show("Spazio insufficiente su $($Destinazione.Substring(0,2)): $(GB $libero) liberi, ne servono $(GB $totale).", 'Importazione DJI', 'OK', 'Warning')
    }
    return
  }

  # Finestra di avanzamento
  $script:interrompi = $false
  if (-not $SenzaFinestre) {
    $pf = New-Object System.Windows.Forms.Form
    $pf.Text = 'Importazione DJI'; $pf.Font = New-Object System.Drawing.Font('Segoe UI', 10)
    $pf.FormBorderStyle = 'FixedDialog'; $pf.ControlBox = $false; $pf.StartPosition = 'CenterScreen'; $pf.TopMost = $true
    $pf.ClientSize = New-Object System.Drawing.Size(540, 150)
    $lbl = New-Object System.Windows.Forms.Label;        $lbl.SetBounds(15, 12, 510, 44)
    $bar = New-Object System.Windows.Forms.ProgressBar;  $bar.SetBounds(15, 60, 510, 24); $bar.Maximum = 1000
    $lb2 = New-Object System.Windows.Forms.Label;        $lb2.SetBounds(15, 92, 380, 24)
    $stop = New-Object System.Windows.Forms.Button;      $stop.SetBounds(420, 108, 105, 32); $stop.Text = 'Interrompi'
    $stop.Add_Click({ $script:interrompi = $true })
    $pf.Controls.AddRange(@($lbl, $bar, $lb2, $stop))
    $pf.Show(); [System.Windows.Forms.Application]::DoEvents()
  }

  $copiati = 0; $saltati = 0; $errori = 0; [long]$fatti = 0; $i = 0
  $fileCopiati = New-Object System.Collections.Generic.List[string]
  $buf = New-Object byte[] (4MB)
  $orologio = [Diagnostics.Stopwatch]::StartNew()
  foreach ($m in $piano) {
    $i++
    if ($script:interrompi) { break }
    if (-not (Test-Path -LiteralPath $m.Cartella)) { New-Item -ItemType Directory -Path $m.Cartella -Force | Out-Null }
    if (Test-Path -LiteralPath $m.A) { $saltati++; $fatti += $m.Da.Length; continue }
    if (-not $SenzaFinestre) {
      $lbl.Text = "File $i di $($piano.Count): $($m.Da.Name)`r`n-> $($m.Cartella.Substring($Destinazione.Length + 1))"
    }
    $tmp = "$($m.A).part"
    try {
      $in = [IO.File]::OpenRead($m.Da.FullName)
      try {
        $out = [IO.File]::Create($tmp)
        try {
          while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $out.Write($buf, 0, $n)
            $fatti += $n
            if (-not $SenzaFinestre -and $orologio.ElapsedMilliseconds -gt 150) {
              $bar.Value = [int](1000 * $fatti / [math]::Max($totale, 1))
              $lb2.Text = '{0} di {1}' -f (GB $fatti), (GB $totale)
              [System.Windows.Forms.Application]::DoEvents()
              $orologio.Restart()
            }
            if ($script:interrompi) { throw 'interrotto' }
          }
        } finally { $out.Dispose() }
      } finally { $in.Dispose() }
      if ((Get-Item -LiteralPath $tmp).Length -ne $m.Da.Length) { throw 'la copia ha una dimensione diversa dall''originale' }
      $c = Get-Item -LiteralPath $tmp
      $c.CreationTime = $m.Da.CreationTime
      $c.LastWriteTime = $m.Da.LastWriteTime
      Move-Item -LiteralPath $tmp -Destination $m.A
      $fileCopiati.Add($m.A)
      [pscustomobject]@{ Data = '{0:yyyy-MM-dd HH:mm:ss}' -f (Get-Date); File = $m.Da.Name; Byte = $m.Da.Length; Da = $m.Da.FullName; A = $m.A } |
        Export-Csv -LiteralPath $Registro -Append -NoTypeInformation -Encoding UTF8
      $copiati++
    } catch {
      if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
      if ($script:interrompi) { break }
      $errori++
      Log "ERRORE su $($m.Da.FullName): $($_.Exception.Message)"
    }
  }
  if (-not $SenzaFinestre) { $pf.Close(); $pf.Dispose() }

  $esito = "$copiati file copiati ($(GB $fatti))"
  if ($saltati) { $esito += ", $saltati già presenti" }
  if ($errori)  { $esito += ", $errori errori (vedi importa_dji.log)" }
  if ($script:interrompi) { $esito = "Interrotto: $esito. Ricollega il drone per finire." }
  Log $esito

  # Stabilizzazione automatica con Gyroflow (solo Avata 2), in un processo separato a priorità bassa
  if ($disp -eq 'Avata 2' -and $fileCopiati.Count -and -not $SenzaFinestre) {
    $elenco = Join-Path $env:TEMP ('stabilizza_{0:yyyyMMdd_HHmmss}.txt' -f (Get-Date))
    $fileCopiati | Set-Content -LiteralPath $elenco -Encoding UTF8
    $stab = Join-Path $ScriptDir 'Stabilizza.ps1'
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden',
      '-File', "`"$stab`"", '-Elenco', "`"$elenco`"")
    Log "Avviata la stabilizzazione di $($fileCopiati.Count) file."
    $esito += ". La stabilizzazione con Gyroflow parte ora in background: riceverai un avviso alla fine"
  }

  if (-not $SenzaFinestre) {
    $cartelle = @($piano | ForEach-Object { Split-Path $_.Cartella -Parent } | Select-Object -Unique)
    $apri = if ($cartelle.Count -eq 1) { $cartelle[0] } else { $Destinazione }
    $icona = if ($errori -or $script:interrompi) { 'Warning' } else { 'Information' }
    $r = [System.Windows.Forms.MessageBox]::Show("$esito.`r`n`r`nAprire la cartella?", 'Importazione DJI', 'YesNo', $icona)
    if ($r -eq 'Yes') { Start-Process explorer.exe -ArgumentList "`"$apri`"" }
  }
}

function Unita-DaControllare {
  Get-CimInstance Win32_LogicalDisk |
    Where-Object { ($_.DriveType -eq 2 -or $_.DriveType -eq 3) -and $_.DeviceID -ne $env:SystemDrive -and -not $Destinazione.StartsWith($_.DeviceID) } |
    ForEach-Object { $_.DeviceID + '\' }
}

# ---------------- Avvio ----------------
$script:trovato = $false

if ($Sorgente) {
  Importa $Sorgente
  if (-not $script:trovato) { Write-Host "Nessun file DJI in $Sorgente\DCIM" }
  return
}

if (-not $Sorveglia) {
  foreach ($u in Unita-DaControllare) { try { Importa $u } catch { Log "ERRORE su ${u}: $_" } }
  if (-not $script:trovato -and -not $SenzaFinestre) {
    [void][System.Windows.Forms.MessageBox]::Show("Nessun dispositivo DJI trovato.`r`nAccendi il drone, collegalo via USB e riprova.", 'Importazione DJI', 'OK', 'Information')
  }
  return
}

# Modalità sorveglianza: una sola istanza alla volta
$mutex = New-Object System.Threading.Mutex($false, 'Local\ImportaVideoDJI')
if (-not $mutex.WaitOne(0)) { return }

Log 'Sorveglianza avviata: in attesa di dispositivi DJI.'
Register-CimIndicationEvent -Query 'SELECT * FROM Win32_VolumeChangeEvent WHERE EventType = 2' -SourceIdentifier 'ArrivoUnita'

# Se il drone era già collegato all'avvio
foreach ($u in Unita-DaControllare) { try { Importa $u } catch { Log "ERRORE su ${u}: $_" } }

try {
 while ($true) {
  $e = Wait-Event -SourceIdentifier 'ArrivoUnita'
  Start-Sleep -Seconds 4                        # lascia a Windows il tempo di montare il disco
  $unita = @($e) + @(Get-Event -SourceIdentifier 'ArrivoUnita' -ErrorAction SilentlyContinue) |
    ForEach-Object { $_.SourceEventArgs.NewEvent.DriveName; Remove-Event -EventIdentifier $_.EventIdentifier } |
    Where-Object { $_ } | Select-Object -Unique
  foreach ($u in $unita) {
    try { Importa "$u\" } catch { Log "ERRORE su ${u}: $_" }
  }
}
} catch {
  Log "Sorveglianza chiusa per un errore: $($_.Exception.Message)"
} finally {
  Log 'Sorveglianza terminata.'
}
