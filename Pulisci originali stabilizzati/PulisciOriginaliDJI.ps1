<#
  Pulisci Originali DJI
  Trova i video originali che hanno accanto la versione "_stabilized" (stessa cartella,
  stesso nome + "_stabilized") e li sposta nel Cestino.
  - Non tocca mai i file "_stabilized".
  - Salta gli originali usati in un progetto DaVinci Resolve.
  - Salta lo stabilizzato se e' vuoto o molto piu' piccolo dell'originale (render interrotto).
  Uso da console solo analisi:  powershell -File PulisciOriginaliDJI.ps1 -SoloAnalisi -Cartella "S:\Video DJI"
#>
param([string]$Cartella = 'S:\Video DJI', [switch]$SoloAnalisi)

$ErrorActionPreference = 'Stop'
$EstensioniVideo = '.mp4', '.mov'
$EstensioniCompagne = '.lrf', '.srt', '.osd'   # file accessori dell'originale (proxy, telemetria)

function Get-FileUsatiInResolve {
    # Nomi dei file citati nei database dei progetti Resolve (in minuscolo)
    $usati = New-Object 'System.Collections.Generic.HashSet[string]'
    $radici = @("$env:APPDATA\Blackmagic Design\DaVinci Resolve\Support\Resolve Project Library",
                "$env:APPDATA\Blackmagic Design\DaVinci Resolve\Support\Resolve Disk Database",
                "$env:USERPROFILE\Documents")
    $rx = '[A-Za-z]:\\[^\x00-\x1f"<>|*?]{3,260}?\.(?i:mp4|mov)'
    foreach ($r in $radici) {
        if (-not (Test-Path $r)) { continue }
        foreach ($db in Get-ChildItem $r -Recurse -Filter 'Project.db' -File -ErrorAction SilentlyContinue) {
            try {
                $fs = [IO.File]::Open($db.FullName, 'Open', 'Read', 'ReadWrite')
                $buf = New-Object byte[] $fs.Length; [void]$fs.Read($buf, 0, $buf.Length); $fs.Close()
                $testo = [Text.Encoding]::UTF8.GetString($buf) + [Text.Encoding]::Unicode.GetString($buf)
                foreach ($m in [regex]::Matches($testo, $rx)) {
                    [void]$usati.Add([IO.Path]::GetFileName($m.Value).ToLower())
                }
            } catch { }
        }
    }
    return ,$usati
}

function Find-Coppie([string]$radice, $usati) {
    $risultati = New-Object System.Collections.Generic.List[object]
    $stab = Get-ChildItem -LiteralPath $radice -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -match '_stabilized$' -and $EstensioniVideo -contains $_.Extension.ToLower() }
    foreach ($s in $stab) {
        $base = $s.BaseName -replace '_stabilized$', ''
        $originali = Get-ChildItem -LiteralPath $s.DirectoryName -File -ErrorAction SilentlyContinue |
                     Where-Object { $_.BaseName -eq $base -and $EstensioniVideo -contains $_.Extension.ToLower() }
        foreach ($o in $originali) {
            $stato = 'Da eliminare'
            if ($usati.Contains($o.Name.ToLower())) { $stato = 'Usato in Resolve - salto' }
            elseif ($s.Length -lt 1MB -or $s.Length -lt ($o.Length * 0.2)) { $stato = 'Stabilizzato sospetto - salto' }
            $compagni = @(Get-ChildItem -LiteralPath $o.DirectoryName -File -ErrorAction SilentlyContinue |
                          Where-Object { $_.BaseName -eq $base -and $EstensioniCompagne -contains $_.Extension.ToLower() })
            $risultati.Add([pscustomobject]@{
                Stato = $stato; Originale = $o.FullName; MB = [math]::Round($o.Length / 1MB)
                Stabilizzato = $s.Name; Compagni = $compagni.FullName
                MBCompagni = [math]::Round((($compagni | Measure-Object Length -Sum).Sum) / 1MB)
            })
        }
    }
    return $risultati
}

function Move-NelCestino([string]$percorso) {
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($percorso,
        [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
        [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
}

# ---------- modalita' console (solo analisi) ----------
if ($SoloAnalisi) {
    $usati = Get-FileUsatiInResolve
    "File citati nei progetti Resolve: $($usati.Count)"
    $r = Find-Coppie $Cartella $usati
    $r | Format-Table Stato, MB, MBCompagni, Originale -AutoSize -Wrap
    $da = $r | Where-Object Stato -eq 'Da eliminare'
    "Da eliminare: $(@($da).Count) file, {0:N1} GB (+ {1:N1} GB di file accessori)" -f (($da | Measure-Object MB -Sum).Sum / 1024), (($da | Measure-Object MBCompagni -Sum).Sum / 1024)
    return
}

# ---------- interfaccia grafica ----------
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object Windows.Forms.Form
$form.Text = 'Pulisci originali DJI (tiene solo gli _stabilized)'
$form.Size = New-Object Drawing.Size(1000, 600); $form.StartPosition = 'CenterScreen'
$form.Font = New-Object Drawing.Font('Segoe UI', 9)

$txt = New-Object Windows.Forms.TextBox
$txt.Location = '10,12'; $txt.Size = '640,24'; $txt.Text = $Cartella; $txt.Anchor = 'Top,Left,Right'
$btnSfoglia = New-Object Windows.Forms.Button
$btnSfoglia.Text = 'Sfoglia...'; $btnSfoglia.Location = '660,10'; $btnSfoglia.Size = '90,27'; $btnSfoglia.Anchor = 'Top,Right'
$btnAnalizza = New-Object Windows.Forms.Button
$btnAnalizza.Text = 'Analizza'; $btnAnalizza.Location = '760,10'; $btnAnalizza.Size = '100,27'; $btnAnalizza.Anchor = 'Top,Right'
$chkCompagni = New-Object Windows.Forms.CheckBox
$chkCompagni.Text = 'Elimina anche .LRF / .SRT / .OSD dell''originale'; $chkCompagni.Location = '10,44'; $chkCompagni.Size = '400,22'; $chkCompagni.Checked = $true

$lv = New-Object Windows.Forms.ListView
$lv.View = 'Details'; $lv.CheckBoxes = $true; $lv.FullRowSelect = $true
$lv.Location = '10,72'; $lv.Size = '965,430'; $lv.Anchor = 'Top,Bottom,Left,Right'
[void]$lv.Columns.Add('Originale', 560); [void]$lv.Columns.Add('MB', 70)
[void]$lv.Columns.Add('Stato', 190); [void]$lv.Columns.Add('Stabilizzato trovato', 300)

$lbl = New-Object Windows.Forms.Label
$lbl.Location = '10,515'; $lbl.Size = '650,40'; $lbl.Anchor = 'Bottom,Left,Right'
$lbl.Text = 'Scegli la cartella e premi Analizza. Nulla viene eliminato finche'' non premi il pulsante rosso.'
$btnElimina = New-Object Windows.Forms.Button
$btnElimina.Text = 'Sposta selezionati nel Cestino'; $btnElimina.Location = '735,512'; $btnElimina.Size = '240,34'
$btnElimina.Anchor = 'Bottom,Right'; $btnElimina.BackColor = [Drawing.Color]::FromArgb(200, 60, 60)
$btnElimina.ForeColor = 'White'; $btnElimina.Enabled = $false

$form.Controls.AddRange(@($txt, $btnSfoglia, $btnAnalizza, $chkCompagni, $lv, $lbl, $btnElimina))

function Update-Totale {
    $mb = 0; foreach ($i in $lv.CheckedItems) { $mb += $i.Tag.MB; if ($chkCompagni.Checked) { $mb += $i.Tag.MBCompagni } }
    $lbl.Text = "Selezionati: $($lv.CheckedItems.Count) file - {0:N1} GB da liberare" -f ($mb / 1024)
    $btnElimina.Enabled = $lv.CheckedItems.Count -gt 0
}

$btnSfoglia.Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog; $d.SelectedPath = $txt.Text
    if ($d.ShowDialog() -eq 'OK') { $txt.Text = $d.SelectedPath }
})

$btnAnalizza.Add_Click({
    if (-not (Test-Path -LiteralPath $txt.Text)) { [Windows.Forms.MessageBox]::Show('Cartella non trovata.'); return }
    $form.Cursor = 'WaitCursor'; $lbl.Text = 'Leggo i progetti Resolve e cerco le coppie...'; $form.Refresh()
    $lv.BeginUpdate(); $lv.Items.Clear()
    $usati = Get-FileUsatiInResolve
    foreach ($r in Find-Coppie $txt.Text $usati) {
        $it = New-Object Windows.Forms.ListViewItem($r.Originale)
        [void]$it.SubItems.Add([string]$r.MB); [void]$it.SubItems.Add($r.Stato); [void]$it.SubItems.Add($r.Stabilizzato)
        $it.Tag = $r
        if ($r.Stato -eq 'Da eliminare') { $it.Checked = $true } else { $it.ForeColor = [Drawing.Color]::Gray }
        [void]$lv.Items.Add($it)
    }
    $lv.EndUpdate(); $form.Cursor = 'Default'
    if ($lv.Items.Count -eq 0) { $lbl.Text = 'Nessun originale con versione stabilizzata trovato.'; $btnElimina.Enabled = $false }
    else { Update-Totale }
})

$lv.Add_ItemChecked({ Update-Totale })
$chkCompagni.Add_CheckedChanged({ Update-Totale })

$btnElimina.Add_Click({
    $n = $lv.CheckedItems.Count
    $ok = [Windows.Forms.MessageBox]::Show("Spostare $n file originali nel Cestino?`n`nGli _stabilized non vengono toccati.",
            'Conferma', 'YesNo', 'Warning')
    if ($ok -ne 'Yes') { return }
    $errori = @(); $fatti = 0
    foreach ($i in @($lv.CheckedItems)) {
        $file = @($i.Tag.Originale); if ($chkCompagni.Checked -and $i.Tag.Compagni) { $file += $i.Tag.Compagni }
        try { foreach ($f in $file) { if (Test-Path -LiteralPath $f) { Move-NelCestino $f } }; $fatti++; $lv.Items.Remove($i) }
        catch { $errori += "$($i.Tag.Originale): $($_.Exception.Message)" }
    }
    Update-Totale
    $msg = "Spostati nel Cestino: $fatti"
    if ($errori) { $msg += "`n`nErrori:`n" + ($errori -join "`n") }
    [Windows.Forms.MessageBox]::Show($msg, 'Fatto') | Out-Null
})

[void]$form.ShowDialog()
