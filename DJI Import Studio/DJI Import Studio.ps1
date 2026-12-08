# DJI Import Studio
# Importa i video DJI (Avata 2 / Osmo Pocket 3) quando lo decidi tu, li cataloga da solo in
#   S:\Video DJI\AAAA-MM-GG Volo HHhMM\<dispositivo>\
# poi propone di stabilizzarli con Gyroflow e di spostare gli originali nel Cestino.
# Non cancella mai niente dal drone.

param(
  [string]$Destinazione = 'S:\Video DJI',
  [string]$Registro,
  [string]$Preset,
  [string]$Snapshot,          # solo per prove: cartella dove salvare le immagini della finestra
  [switch]$AutoTest           # solo per prove: importa e stabilizza da sola, poi si chiude
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, Microsoft.VisualBasic

$Utility = Split-Path $PSScriptRoot -Parent
if (-not $Registro) { $Registro = Join-Path $Utility 'Importa e organizza\registro_import.csv' }
if (-not $Preset)   { $Preset   = Join-Path $Utility 'Gyroflow preset.gyroflow' }
$LogFile    = Join-Path $PSScriptRoot 'dji_import_studio.log'
$Estensioni = @('.mp4', '.mov', '.jpg', '.dng')
$PausaVolo  = 45   # minuti senza riprese che separano un volo dal successivo

# Una sola finestra aperta alla volta
$mutex = New-Object System.Threading.Mutex($false, 'Local\DJIImportStudio')
if (-not $mutex.WaitOne(0)) {
  [System.Windows.MessageBox]::Show('DJI Import Studio è già aperto.', 'DJI Import Studio') | Out-Null
  return
}

function Log([string]$msg) {
  try { Add-Content -LiteralPath $LogFile -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg) -Encoding UTF8 } catch { }
}
function Durata([TimeSpan]$t) {
  if ($t.TotalSeconds -lt 1) { return 'meno di un secondo' }
  if ($t.TotalMinutes -lt 1) { return '{0} s' -f [math]::Floor($t.TotalSeconds) }
  '{0} min {1} s' -f [math]::Floor($t.TotalMinutes), $t.Seconds
}
function N([int]$n, [string]$uno, [string]$tanti) { if ($n -eq 1) { "1 $uno" } else { "$n $tanti" } }
function GB([double]$b) { if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } else { '{0:N0} MB' -f ($b / 1MB) } }

# ---------------------------------------------------------------- interfaccia
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="DJI Import Studio" Width="860" Height="620" WindowStartupLocation="CenterScreen"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="CanMinimize"
        FontFamily="Segoe UI Variable Display, Segoe UI" Foreground="#E8EAF0">
  <Window.TaskbarItemInfo><TaskbarItemInfo x:Name="Tb"/></Window.TaskbarItemInfo>
  <Window.Resources>
    <FontFamily x:Key="Ico">Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Background" Value="#2A2F3A"/>
      <Setter Property="Padding" Value="20,11"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,10,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.7"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.35"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnBlu" TargetType="Button" BasedOn="{StaticResource Btn}"><Setter Property="Background" Value="#3B82F6"/></Style>
    <Style x:Key="BtnViola" TargetType="Button" BasedOn="{StaticResource Btn}"><Setter Property="Background" Value="#8B5CF6"/></Style>
    <Style x:Key="BtnRosso" TargetType="Button" BasedOn="{StaticResource Btn}"><Setter Property="Background" Value="#DC4A4A"/></Style>
    <Style x:Key="BtnTitolo" TargetType="Button">
      <Setter Property="Foreground" Value="#9AA3B2"/>
      <Setter Property="Width" Value="40"/><Setter Property="Height" Value="32"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="Transparent" CornerRadius="8">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#2A2F3A"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="12"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" CornerRadius="6" Background="#262B36"/>
              <Border x:Name="PART_Indicator" CornerRadius="6" HorizontalAlignment="Left">
                <Border.Background>
                  <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                    <GradientStop Color="#3B82F6" Offset="0"/>
                    <GradientStop Color="#22D3EE" Offset="1"/>
                  </LinearGradientBrush>
                </Border.Background>
              </Border>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Storyboard x:Key="Pulsa" RepeatBehavior="Forever">
      <DoubleAnimation Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" From="0.55" To="1.15" Duration="0:0:1.8"/>
      <DoubleAnimation Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" From="0.55" To="1.15" Duration="0:0:1.8"/>
      <DoubleAnimation Storyboard.TargetProperty="Opacity" From="0.9" To="0" Duration="0:0:1.8"/>
    </Storyboard>
    <Storyboard x:Key="Lampeggia" RepeatBehavior="Forever" AutoReverse="True">
      <DoubleAnimation Storyboard.TargetProperty="Opacity" From="1" To="0.25" Duration="0:0:0.8"/>
    </Storyboard>
  </Window.Resources>

  <Border CornerRadius="16" Background="#14161B" BorderBrush="#262B36" BorderThickness="1">
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- Barra del titolo -->
      <Grid x:Name="BarraTitolo" Grid.Row="0" Background="Transparent" Margin="22,16,14,6">
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <Border Width="38" Height="38" CornerRadius="10">
            <Border.Background>
              <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                <GradientStop Color="#3B82F6" Offset="0"/><GradientStop Color="#8B5CF6" Offset="1"/>
              </LinearGradientBrush>
            </Border.Background>
            <TextBlock Text="&#xE714;" FontFamily="{StaticResource Ico}" FontSize="18" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="DJI Import Studio" FontSize="18" FontWeight="SemiBold"/>
            <TextBlock x:Name="Sottotitolo" Text="Avata 2 · Osmo Pocket 3" FontSize="12" Foreground="#7C8596"/>
          </StackPanel>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <Border x:Name="Pillola" CornerRadius="14" Background="#1E2330" Padding="12,6" Margin="0,0,12,0">
            <StackPanel Orientation="Horizontal">
              <Ellipse x:Name="Pallino" Width="9" Height="9" Fill="#F59E0B" VerticalAlignment="Center"/>
              <TextBlock x:Name="StatoTesto" Text="In attesa del drone" Margin="8,0,0,0" FontSize="12.5" VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <Button x:Name="BtnMin" Style="{StaticResource BtnTitolo}"><TextBlock Text="&#xE921;" FontFamily="{StaticResource Ico}" FontSize="11"/></Button>
          <Button x:Name="BtnChiudi" Style="{StaticResource BtnTitolo}"><TextBlock Text="&#xE8BB;" FontFamily="{StaticResource Ico}" FontSize="11"/></Button>
        </StackPanel>
      </Grid>

      <Grid Grid.Row="1" Margin="22,8,22,8">

        <!-- 1. In attesa -->
        <Grid x:Name="PanelAttesa">
          <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
            <Grid Width="190" Height="190">
              <Ellipse x:Name="Onda1" Stroke="#3B82F6" StrokeThickness="2" RenderTransformOrigin="0.5,0.5"><Ellipse.RenderTransform><ScaleTransform/></Ellipse.RenderTransform></Ellipse>
              <Ellipse x:Name="Onda2" Stroke="#8B5CF6" StrokeThickness="2" RenderTransformOrigin="0.5,0.5"><Ellipse.RenderTransform><ScaleTransform/></Ellipse.RenderTransform></Ellipse>
              <Ellipse Width="104" Height="104" Fill="#1B2233"/>
              <TextBlock Text="&#xE88E;" FontFamily="{StaticResource Ico}" FontSize="42" Foreground="#60A5FA" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <TextBlock Text="Collega il drone o inserisci la scheda SD" FontSize="22" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,22,0,6"/>
            <TextBlock Text="Lo riconosco da solo. Nessuna importazione parte senza il tuo ok." FontSize="13.5" Foreground="#7C8596" HorizontalAlignment="Center"/>
          </StackPanel>
        </Grid>

        <!-- 2. Drone collegato: elenco voli -->
        <Grid x:Name="PanelSessioni" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <Border Grid.Row="0" CornerRadius="14" Padding="18,14" Margin="0,0,0,14">
            <Border.Background>
              <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                <GradientStop Color="#16304F" Offset="0"/><GradientStop Color="#231B45" Offset="1"/>
              </LinearGradientBrush>
            </Border.Background>
            <Grid>
              <StackPanel Orientation="Horizontal">
                <Grid Width="46" Height="46">
                  <Ellipse Fill="#22C55E" Opacity="0.18"/>
                  <TextBlock Text="&#xE73E;" FontFamily="{StaticResource Ico}" FontSize="20" Foreground="#4ADE80" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Grid>
                <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
                  <TextBlock x:Name="DroneNome" Text="DJI Avata 2 collegato" FontSize="18" FontWeight="SemiBold"/>
                  <TextBlock x:Name="DroneInfo" Text="" FontSize="13" Foreground="#A8B1C2" Margin="0,2,0,0"/>
                </StackPanel>
              </StackPanel>
              <StackPanel HorizontalAlignment="Right" VerticalAlignment="Center">
                <TextBlock x:Name="TotaleGB" Text="" FontSize="26" FontWeight="Bold" HorizontalAlignment="Right"/>
                <TextBlock x:Name="TotaleInfo" Text="" FontSize="12" Foreground="#A8B1C2" HorizontalAlignment="Right"/>
              </StackPanel>
            </Grid>
          </Border>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <StackPanel x:Name="ListaVoli"/>
          </ScrollViewer>
          <Grid Grid.Row="2" Margin="0,14,0,0">
            <TextBlock x:Name="Destinazione" Text="" FontSize="12" Foreground="#7C8596" VerticalAlignment="Center"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
              <Button x:Name="BtnImporta" Style="{StaticResource BtnBlu}" Margin="0">
                <StackPanel Orientation="Horizontal">
                  <TextBlock Text="&#xE896;" FontFamily="{StaticResource Ico}" FontSize="15" VerticalAlignment="Center"/>
                  <TextBlock x:Name="BtnImportaTesto" Text="Importa" Margin="9,0,0,0"/>
                </StackPanel>
              </Button>
            </StackPanel>
          </Grid>
        </Grid>

        <!-- 3. Lavoro in corso -->
        <Grid x:Name="PanelLavoro" Visibility="Collapsed">
          <StackPanel VerticalAlignment="Center" Margin="40,0">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
              <TextBlock x:Name="LavoroIcona" Text="&#xE896;" FontFamily="{StaticResource Ico}" FontSize="26" Foreground="#60A5FA" VerticalAlignment="Center"/>
              <TextBlock x:Name="LavoroTitolo" Text="Importazione in corso" FontSize="22" FontWeight="SemiBold" Margin="12,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <TextBlock x:Name="Percentuale" Text="0%" FontSize="64" FontWeight="Bold" HorizontalAlignment="Center" Margin="0,18,0,6">
              <TextBlock.Foreground>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                  <GradientStop Color="#60A5FA" Offset="0"/><GradientStop Color="#A78BFA" Offset="1"/>
                </LinearGradientBrush>
              </TextBlock.Foreground>
            </TextBlock>
            <ProgressBar x:Name="Barra" Maximum="1000" Value="0" Margin="0,6,0,14"/>
            <Grid>
              <TextBlock x:Name="LavoroFile" Text="" FontSize="13.5" Foreground="#C9CFDB"/>
              <TextBlock x:Name="LavoroEta" Text="" FontSize="13.5" Foreground="#7C8596" HorizontalAlignment="Right"/>
            </Grid>
            <ProgressBar x:Name="BarraClip" Maximum="1000" Value="0" Height="5" Margin="0,10,0,0" Visibility="Collapsed"/>
            <TextBlock x:Name="LavoroNota" Text="Puoi ridurre a icona la finestra: l'avanzamento si vede anche sulla barra delle applicazioni." FontSize="12" Foreground="#5F6878" HorizontalAlignment="Center" Margin="0,26,0,0"/>
            <Button x:Name="BtnAnnulla" Style="{StaticResource Btn}" HorizontalAlignment="Center" Margin="0,18,0,0" Content="Interrompi"/>
          </StackPanel>
        </Grid>

        <!-- 4. Fatto -->
        <Grid x:Name="PanelFine" Visibility="Collapsed">
          <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center" MaxWidth="640">
            <Grid Width="96" Height="96" HorizontalAlignment="Center">
              <Ellipse x:Name="FineCerchio" Fill="#22C55E" Opacity="0.16"/>
              <TextBlock x:Name="FineIcona" Text="&#xE73E;" FontFamily="{StaticResource Ico}" FontSize="40" Foreground="#4ADE80" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <TextBlock x:Name="FineTitolo" Text="Importazione completata" FontSize="24" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,18,0,6"/>
            <TextBlock x:Name="FineTesto" Text="" FontSize="14" Foreground="#A8B1C2" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap"/>
            <Border x:Name="Proposta" CornerRadius="14" Background="#1B2030" Padding="18,14" Margin="0,24,0,0">
              <StackPanel>
                <TextBlock x:Name="PropostaTitolo" Text="" FontSize="15" FontWeight="SemiBold"/>
                <TextBlock x:Name="PropostaTesto" Text="" FontSize="13" Foreground="#A8B1C2" TextWrapping="Wrap" Margin="0,4,0,12"/>
                <StackPanel Orientation="Horizontal">
                  <Button x:Name="BtnStabilizza" Style="{StaticResource BtnViola}">
                    <StackPanel Orientation="Horizontal">
                      <TextBlock Text="&#xE7B5;" FontFamily="{StaticResource Ico}" FontSize="15" VerticalAlignment="Center"/>
                      <TextBlock Text="Stabilizza con Gyroflow" Margin="9,0,0,0"/>
                    </StackPanel>
                  </Button>
                  <Button x:Name="BtnElimina" Style="{StaticResource BtnRosso}">
                    <StackPanel Orientation="Horizontal">
                      <TextBlock Text="&#xE74D;" FontFamily="{StaticResource Ico}" FontSize="15" VerticalAlignment="Center"/>
                      <TextBlock x:Name="BtnEliminaTesto" Text="Sposta originali nel Cestino" Margin="9,0,0,0"/>
                    </StackPanel>
                  </Button>
                </StackPanel>
              </StackPanel>
            </Border>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,20,0,0">
              <Button x:Name="BtnApri" Style="{StaticResource Btn}">
                <StackPanel Orientation="Horizontal">
                  <TextBlock Text="&#xE8B7;" FontFamily="{StaticResource Ico}" FontSize="15" VerticalAlignment="Center"/>
                  <TextBlock Text="Apri cartella" Margin="9,0,0,0"/>
                </StackPanel>
              </Button>
              <Button x:Name="BtnFine" Style="{StaticResource Btn}" Content="Fatto" Margin="0"/>
            </StackPanel>
          </StackPanel>
        </Grid>
      </Grid>

      <!-- Piè di pagina -->
      <Border Grid.Row="2" Background="#101216" CornerRadius="0,0,16,16" Padding="22,9">
        <Grid>
          <TextBlock x:Name="Piede" Text="" FontSize="12" Foreground="#5F6878"/>
          <TextBlock x:Name="PiedeDx" Text="" FontSize="12" Foreground="#5F6878" HorizontalAlignment="Right"/>
        </Grid>
      </Border>
    </Grid>
  </Border>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
$xaml.SelectNodes('//*[@*[local-name()="Name"]]') | ForEach-Object {
  $n = $_.Attributes | Where-Object { $_.LocalName -eq 'Name' } | Select-Object -First 1 -ExpandProperty Value
  $ui[$n] = $win.FindName($n)
}
$ui.Tb = $win.TaskbarItemInfo
function Brush([string]$hex) { [Windows.Media.BrushConverter]::new().ConvertFromString($hex) }

# animazioni
$pulsa = $win.Resources['Pulsa']
$pulsa.Clone() | ForEach-Object { [Windows.Media.Animation.Storyboard]::SetTarget($_, $ui.Onda1); $_.Begin() }
$sb2 = $pulsa.Clone(); $sb2.BeginTime = [TimeSpan]::FromSeconds(0.9); [Windows.Media.Animation.Storyboard]::SetTarget($sb2, $ui.Onda2); $sb2.Begin()
$lampeggia = $win.Resources['Lampeggia'].Clone(); [Windows.Media.Animation.Storyboard]::SetTarget($lampeggia, $ui.Pallino)

function Set-Pillola([string]$testo, [string]$colore, [bool]$lampeggiante) {
  $ui.StatoTesto.Text = $testo
  $ui.Pallino.Fill = Brush $colore
  if ($lampeggiante) { $lampeggia.Begin() } else { $lampeggia.Stop(); $ui.Pallino.Opacity = 1 }
}
function Set-Vista([string]$nome) {
  foreach ($p in 'PanelAttesa', 'PanelSessioni', 'PanelLavoro', 'PanelFine') {
    $ui[$p].Visibility = if ($p -eq $nome) { 'Visible' } else { 'Collapsed' }
  }
  if ($nome -eq 'PanelFine' -or $nome -eq 'PanelLavoro') {
    # piccola entrata animata
    $a = New-Object Windows.Media.Animation.DoubleAnimation(0, 1, [TimeSpan]::FromMilliseconds(350))
    $ui[$nome].BeginAnimation([Windows.UIElement]::OpacityProperty, $a)
  }
}
function Aggiorna-Schermo { $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Render) }
function Save-Snap([string]$nome) {
  if (-not $Snapshot) { return }
  $win.UpdateLayout(); $r = $win.Content
  $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$r.ActualWidth, [int]$r.ActualHeight, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
  $bmp.Render($r)
  $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
  $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
  $fs = [IO.File]::Create((Join-Path $Snapshot "$nome.png")); $enc.Save($fs); $fs.Close()
}

# ---------------------------------------------------------------- logica
function Trova-Gyroflow {
  $pkg = Get-AppxPackage -Name '*Gyroflow*' -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1
  if ($pkg) { $exe = Join-Path $pkg.InstallLocation 'Gyroflow.exe'; if (Test-Path -LiteralPath $exe) { return $exe } }
  foreach ($p in "$env:ProgramFiles\Gyroflow\Gyroflow.exe", "$env:LOCALAPPDATA\Programs\Gyroflow\Gyroflow.exe") { if (Test-Path -LiteralPath $p) { return $p } }
  $null
}

# Il drone espone due dischi (memoria interna e scheda SD): conta solo quello con file DJI veri
function Ha-FileDJI([string]$root) {
  $dcim = Join-Path $root 'DCIM'
  if (-not (Test-Path -LiteralPath $dcim -PathType Container)) { return $false }
  foreach ($f in [IO.Directory]::EnumerateFiles($dcim, 'DJI_*', 'AllDirectories')) {
    if ($Estensioni -contains [IO.Path]::GetExtension($f).ToLower()) { return $true }
  }
  $false
}

function Unita-Candidate {
  $destRoot = [IO.Path]::GetPathRoot($Destinazione).ToUpper()
  $sysRoot  = ($env:SystemDrive + '\').ToUpper()
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    try {
      if (-not $d.IsReady) { continue }
      $root = $d.RootDirectory.FullName.ToUpper()
      if ($root -eq $destRoot -or $root -eq $sysRoot) { continue }
      if ($d.DriveType -ne 'Removable' -and $d.DriveType -ne 'Fixed') { continue }
      if (Ha-FileDJI $root) { $root }
    } catch { }
  }
}

function Modello-Unita([string]$root) {
  $l = $root.Substring(0, 1); $parti = @()
  try { $parti += (Get-Partition -DriveLetter $l -ErrorAction Stop | Get-Disk -ErrorAction Stop).FriendlyName } catch { }
  try { $parti += (Get-Volume -DriveLetter $l -ErrorAction Stop).FileSystemLabel } catch { }
  (($parti | Where-Object { $_ }) -join ' / ')
}

function Nomi-Esistenti {
  $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
  if (Test-Path -LiteralPath $Destinazione) {
    foreach ($f in [IO.Directory]::EnumerateFiles($Destinazione, '*', 'AllDirectories')) { [void]$set.Add([IO.Path]::GetFileName($f)) }
  }
  if (Test-Path -LiteralPath $Registro) { Import-Csv -LiteralPath $Registro | ForEach-Object { [void]$set.Add($_.File) } }
  , $set
}

function Ora-Ripresa([IO.FileInfo]$f) {
  if ($f.Name -match '^DJI_(\d{14})') { try { return [datetime]::ParseExact($Matches[1], 'yyyyMMddHHmmss', $null) } catch { } }
  $f.LastWriteTime
}

# Raggruppa TUTTI i file della scheda in voli (così il nome della cartella resta lo stesso anche
# se una parte era già stata importata) e tiene solo quelli nuovi.
function Analizza([string[]]$radici) {
  $dcim = @($radici | ForEach-Object { Join-Path $_ 'DCIM' })
  $tutti = @(Get-ChildItem -LiteralPath $dcim -File -Recurse -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'DJI_*' -and ($Estensioni -contains $_.Extension.ToLower()) } |
    ForEach-Object { [pscustomobject]@{ F = $_; T = (Ora-Ripresa $_) } } | Sort-Object T)
  $modello = Modello-Unita $radici[0]
  $disp = if ($modello -match 'Osmo|Pocket') { 'Osmo Pocket 3' } else { 'Avata 2' }
  $esistenti = Nomi-Esistenti
  $voli = New-Object System.Collections.Generic.List[object]
  $cur = $null; $prev = $null
  foreach ($i in $tutti) {
    if (-not $cur -or $i.T.Date -ne $prev.Date -or ($i.T - $prev).TotalMinutes -gt $PausaVolo) {
      $nomeCartella = '{0:yyyy-MM-dd} Volo {0:HH}h{0:mm}' -f $i.T
      $cur = [pscustomobject]@{ Inizio = $i.T; Fine = $i.T; Cartella = (Join-Path (Join-Path $Destinazione $nomeCartella) $disp)
                                Nome = $nomeCartella; Nuovi = (New-Object System.Collections.Generic.List[object]); Totali = 0 }
      $voli.Add($cur)
    }
    $cur.Fine = $i.T; $cur.Totali++
    $base = $i.F.BaseName
    if (-not ($esistenti.Contains($i.F.Name) -or $esistenti.Contains("${base}_stabilized.mp4"))) { $cur.Nuovi.Add($i.F) }
    $prev = $i.T
  }
  [pscustomobject]@{ Root = ($radici -join ', '); Modello = $modello; Disp = $disp; Voli = $voli; NTotali = $tutti.Count }
}

function Carta-Volo($v) {
  $byte = ($v.Nuovi | Measure-Object Length -Sum).Sum
  $nVideo = @($v.Nuovi | Where-Object { '.mp4', '.mov' -contains $_.Extension.ToLower() }).Count
  $nFoto = $v.Nuovi.Count - $nVideo
  $b = New-Object Windows.Controls.Border
  $b.CornerRadius = 12; $b.Background = Brush '#1B1F29'; $b.Padding = '16,12'; $b.Margin = '0,0,0,8'
  $g = New-Object Windows.Controls.Grid
  $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = 'Auto'
  $c2 = New-Object Windows.Controls.ColumnDefinition
  $c3 = New-Object Windows.Controls.ColumnDefinition; $c3.Width = 'Auto'
  $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2); $g.ColumnDefinitions.Add($c3)
  # data a "calendario"
  $cal = New-Object Windows.Controls.Border; $cal.Width = 52; $cal.Height = 52; $cal.CornerRadius = 10; $cal.Background = Brush '#232A3B'
  $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
  $t1 = New-Object Windows.Controls.TextBlock; $t1.Text = $v.Inizio.ToString('dd'); $t1.FontSize = 20; $t1.FontWeight = 'Bold'; $t1.HorizontalAlignment = 'Center'
  $t2 = New-Object Windows.Controls.TextBlock; $t2.Text = $v.Inizio.ToString('MMM').ToUpper(); $t2.FontSize = 10.5; $t2.Foreground = Brush '#60A5FA'; $t2.HorizontalAlignment = 'Center'
  $sp.Children.Add($t1) | Out-Null; $sp.Children.Add($t2) | Out-Null; $cal.Child = $sp
  [Windows.Controls.Grid]::SetColumn($cal, 0); $g.Children.Add($cal) | Out-Null
  $info = New-Object Windows.Controls.StackPanel; $info.Margin = '14,0,0,0'; $info.VerticalAlignment = 'Center'
  $ti = New-Object Windows.Controls.TextBlock
  $ti.Text = ('{0} · volo delle {1:HH:mm}' -f (Get-Culture).TextInfo.ToTitleCase($v.Inizio.ToString('dddd d MMMM')), $v.Inizio)
  $ti.FontSize = 15; $ti.FontWeight = 'SemiBold'
  $parti = @(); if ($nVideo) { $parti += "$nVideo video" }; if ($nFoto) { $parti += "$nFoto foto" }
  $durata = [math]::Max(1, [math]::Round(($v.Fine - $v.Inizio).TotalMinutes))
  $sub = New-Object Windows.Controls.TextBlock; $sub.FontSize = 12.5; $sub.Foreground = Brush '#8A93A5'; $sub.Margin = '0,3,0,0'
  $sub.Text = ('{0} · riprese in {1} min · cartella "{2}"' -f ($parti -join ' + '), $durata, $v.Nome)
  $info.Children.Add($ti) | Out-Null; $info.Children.Add($sub) | Out-Null
  [Windows.Controls.Grid]::SetColumn($info, 1); $g.Children.Add($info) | Out-Null
  $dim = New-Object Windows.Controls.TextBlock; $dim.Text = (GB $byte); $dim.FontSize = 15; $dim.FontWeight = 'SemiBold'; $dim.VerticalAlignment = 'Center'
  [Windows.Controls.Grid]::SetColumn($dim, 2); $g.Children.Add($dim) | Out-Null
  $b.Child = $g
  $b
}

# ---------------------------------------------------------------- lavori in background
$S = [hashtable]::Synchronized(@{})
$script:Lavoro = $null

function Avvia-Lavoro([scriptblock]$codice, [hashtable]$variabili) {
  $S.Clear(); $S.Finito = $false; $S.Annulla = $false; $S.Log = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList))
  $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
  $rs.SessionStateProxy.SetVariable('S', $S)
  foreach ($k in $variabili.Keys) { $rs.SessionStateProxy.SetVariable($k, $variabili[$k]) }
  $ps = [powershell]::Create(); $ps.Runspace = $rs
  [void]$ps.AddScript($codice)
  $script:Lavoro = @{ PS = $ps; H = $ps.BeginInvoke(); RS = $rs; Inizio = Get-Date }
}
function Chiudi-Lavoro {
  if ($script:Lavoro) {
    try { $script:Lavoro.PS.EndInvoke($script:Lavoro.H) } catch { $S.Log.Add("Errore interno: $($_.Exception.Message)") | Out-Null }
    $script:Lavoro.PS.Dispose(); $script:Lavoro.RS.Close(); $script:Lavoro = $null
  }
}

$CodiceCopia = {
  $S.Fatti = 0; $S.ByteFatti = [long]0; $S.Errori = 0; $S.Copiati = New-Object Collections.ArrayList
  $buf = New-Object byte[] (8MB)
  foreach ($m in $Piano) {
    if ($S.Annulla) { break }
    $S.Corrente = $m.Nome
    if (-not (Test-Path -LiteralPath $m.Cartella)) { New-Item -ItemType Directory -Path $m.Cartella -Force | Out-Null }
    if (Test-Path -LiteralPath $m.A) { $S.ByteFatti += $m.Byte; $S.Fatti++; continue }
    $tmp = "$($m.A).part"
    try {
      $in = [IO.File]::OpenRead($m.Da)
      try {
        $out = [IO.File]::Create($tmp)
        try {
          while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $out.Write($buf, 0, $n); $S.ByteFatti += $n
            if ($S.Annulla) { throw 'interrotto' }
          }
        } finally { $out.Dispose() }
      } finally { $in.Dispose() }
      if ((Get-Item -LiteralPath $tmp).Length -ne $m.Byte) { throw 'la copia ha una dimensione diversa dall''originale' }
      $c = Get-Item -LiteralPath $tmp; $o = Get-Item -LiteralPath $m.Da
      $c.CreationTime = $o.CreationTime; $c.LastWriteTime = $o.LastWriteTime
      Move-Item -LiteralPath $tmp -Destination $m.A
      [pscustomobject]@{ Data = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); File = $m.Nome; Byte = $m.Byte; Da = $m.Da; A = $m.A } |
        Export-Csv -LiteralPath $Registro -Append -NoTypeInformation -Encoding UTF8
      [void]$S.Copiati.Add($m.A)
    } catch {
      if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
      if (-not $S.Annulla) { $S.Errori++; [void]$S.Log.Add("Errore su $($m.Nome): $($_.Exception.Message)") }
    }
    $S.Fatti++
  }
  $S.Finito = $true
}

$CodiceStabilizza = {
  $S.Fatti = 0; $S.Ok = 0; $S.Errori = 0; $S.Frazione = 0.0; $S.Fatti_ = New-Object Collections.ArrayList
  foreach ($f in $File) {
    if ($S.Annulla) { break }
    $S.Corrente = [IO.Path]::GetFileName($f); $S.Frazione = 0.0; $S.EtaClip = $null
    $psi = New-Object Diagnostics.ProcessStartInfo $Exe
    $psi.Arguments = "--preset `"$Preset`" -t _stabilized --stdout-progress -- `"$f`""
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($psi)
    try { $p.PriorityClass = 'BelowNormal' } catch { }
    $null = $p.StandardError.ReadToEndAsync()
    while (-not $p.StandardOutput.EndOfStream) {
      $riga = $p.StandardOutput.ReadLine()
      if ($riga -match 'Rendering progress: (\d+)/(\d+) frames.*?ETA ([\d.]+)s') {
        if ([double]$Matches[2] -gt 0) { $S.Frazione = [double]$Matches[1] / [double]$Matches[2] }
        $S.EtaClip = [double]$Matches[3]
      }
      if ($S.Annulla) { try { $p.Kill() } catch { } }
    }
    $p.WaitForExit()
    $base = [IO.Path]::GetFileNameWithoutExtension($f); $dir = [IO.Path]::GetDirectoryName($f)
    $fatto = Get-ChildItem -LiteralPath $dir -File -Filter "${base}_stabilized.*" -ErrorAction SilentlyContinue |
             Where-Object { $_.Extension -ne '.tmp' -and $_.Length -gt 1MB } | Select-Object -First 1
    if ($p.ExitCode -eq 0 -and $fatto) { $S.Ok++; [void]$S.Fatti_.Add($f) }
    elseif (-not $S.Annulla) { $S.Errori++; [void]$S.Log.Add("Gyroflow non è riuscito su $base (codice $($p.ExitCode))") }
    $S.Fatti++
  }
  $S.Finito = $true
}

# ---------------------------------------------------------------- stato dell'app
$script:Stato = 'Attesa'       # Attesa | Collegato | Copia | Copiato | Stabilizza | Stabilizzato
$script:Analisi = $null
$script:UnitaMostrata = $null
$script:Piano = @()
$script:Copiati = @()
$script:Stabilizzati = @()
$script:GyroExe = Trova-Gyroflow

function Mostra-Attesa {
  $script:Stato = 'Attesa'; $script:UnitaMostrata = $null
  Set-Vista 'PanelAttesa'; Set-Pillola 'In attesa del drone' '#F59E0B' $true
  $ui.Tb.ProgressState = 'None'
  $ui.Piede.Text = "Destinazione: $Destinazione"
}

function Mostra-Collegato([string[]]$radici) {
  $root = ($radici | ForEach-Object { $_.TrimEnd('\') }) -join ' + '
  Set-Pillola "Analizzo $root…" '#3B82F6' $true; Aggiorna-Schermo
  $a = Analizza $radici
  $script:Analisi = $a; $script:UnitaMostrata = $radici; $script:Stato = 'Collegato'
  $nuovi = @($a.Voli | ForEach-Object { $_.Nuovi } | ForEach-Object { $_ })
  $byte = ($nuovi | Measure-Object Length -Sum).Sum
  $ui.DroneNome.Text = "DJI $($a.Disp) collegato"
  $ui.DroneInfo.Text = (@($a.Modello, "$($a.NTotali) file sulla scheda", "unità $root") | Where-Object { $_ }) -join '  ·  '
  $ui.ListaVoli.Children.Clear()
  $voliNuovi = @($a.Voli | Where-Object { $_.Nuovi.Count })
  if ($voliNuovi.Count) {
    foreach ($v in $voliNuovi) { [void]$ui.ListaVoli.Children.Add((Carta-Volo $v)) }
    $ui.TotaleGB.Text = GB $byte
    $ui.TotaleInfo.Text = "$($nuovi.Count) file nuovi in $($voliNuovi.Count) " + $(if ($voliNuovi.Count -eq 1) { 'volo' } else { 'voli' })
    $ui.BtnImporta.IsEnabled = $true
    $ui.BtnImportaTesto.Text = "Importa $($nuovi.Count) file"
    $libero = (New-Object IO.DriveInfo([IO.Path]::GetPathRoot($Destinazione))).AvailableFreeSpace
    $ui.Destinazione.Text = "In $Destinazione  ·  liberi $(GB $libero)"
    if ($libero -lt $byte) { $ui.Destinazione.Text += '  ·  SPAZIO INSUFFICIENTE'; $ui.Destinazione.Foreground = Brush '#F87171'; $ui.BtnImporta.IsEnabled = $false }
    else { $ui.Destinazione.Foreground = Brush '#7C8596' }
    Set-Pillola "$($a.Disp) collegato · $($nuovi.Count) file nuovi" '#22C55E' $false
  } else {
    $vuoto = New-Object Windows.Controls.TextBlock
    $vuoto.Text = "Tutti i video su questa scheda sono già stati importati."
    $vuoto.FontSize = 15; $vuoto.Foreground = Brush '#8A93A5'; $vuoto.HorizontalAlignment = 'Center'; $vuoto.Margin = '0,60,0,0'
    [void]$ui.ListaVoli.Children.Add($vuoto)
    $ui.TotaleGB.Text = '0'; $ui.TotaleInfo.Text = 'niente di nuovo'
    $ui.BtnImporta.IsEnabled = $false; $ui.BtnImportaTesto.Text = 'Niente da importare'
    $ui.Destinazione.Text = ''
    Set-Pillola "$($a.Disp) collegato · già tutto importato" '#22C55E' $false
  }
  Set-Vista 'PanelSessioni'
  if (-not $AutoTest) { [System.Media.SystemSounds]::Asterisk.Play() }
  if ($win.WindowState -eq 'Minimized') { $win.WindowState = 'Normal' }
  $win.Activate() | Out-Null
  Log "Collegato $root ($($a.Modello)): $($a.NTotali) file, $($nuovi.Count) nuovi"
}

function Avvia-Copia {
  $piano = foreach ($v in $script:Analisi.Voli) {
    foreach ($f in $v.Nuovi) { @{ Da = $f.FullName; A = (Join-Path $v.Cartella $f.Name); Cartella = $v.Cartella; Nome = $f.Name; Byte = $f.Length } }
  }
  $script:Piano = @($piano)
  $script:TotaleByte = ($script:Piano | ForEach-Object { $_.Byte } | Measure-Object -Sum).Sum
  $script:Stato = 'Copia'
  $ui.LavoroIcona.Text = [char]0xE896; $ui.LavoroIcona.Foreground = Brush '#60A5FA'
  $ui.LavoroTitolo.Text = 'Importazione in corso'
  $ui.BarraClip.Visibility = 'Collapsed'; $ui.Barra.Value = 0; $ui.Percentuale.Text = '0%'
  $ui.BtnAnnulla.IsEnabled = $true
  Set-Vista 'PanelLavoro'; Set-Pillola 'Importazione in corso · non scollegare il drone' '#3B82F6' $true
  $ui.Tb.ProgressState = 'Normal'
  Log "Importazione: $($script:Piano.Count) file, $(GB $script:TotaleByte)"
  Avvia-Lavoro $CodiceCopia @{ Piano = $script:Piano; Registro = $Registro }
}

function Avvia-Stabilizzazione {
  $script:DaStabilizzare = @($script:Copiati | Where-Object { '.mp4', '.mov' -contains [IO.Path]::GetExtension($_).ToLower() })
  $script:Stato = 'Stabilizza'
  $ui.LavoroIcona.Text = [char]0xE7B5; $ui.LavoroIcona.Foreground = Brush '#A78BFA'
  $ui.LavoroTitolo.Text = 'Stabilizzazione con Gyroflow'
  $ui.BarraClip.Visibility = 'Visible'; $ui.Barra.Value = 0; $ui.BarraClip.Value = 0; $ui.Percentuale.Text = '0%'
  $ui.BtnAnnulla.IsEnabled = $true
  Set-Vista 'PanelLavoro'; Set-Pillola 'Stabilizzazione in corso' '#8B5CF6' $true
  $ui.Tb.ProgressState = 'Normal'
  Log "Stabilizzazione: $($script:DaStabilizzare.Count) clip"
  Avvia-Lavoro $CodiceStabilizza @{ File = $script:DaStabilizzare; Exe = $script:GyroExe; Preset = $Preset }
}

function Imposta-Fine([string]$titolo, [string]$testo, [string]$tipo) {
  $ui.FineTitolo.Text = $titolo; $ui.FineTesto.Text = $testo
  switch ($tipo) {
    'ok'     { $ui.FineCerchio.Fill = Brush '#22C55E'; $ui.FineIcona.Foreground = Brush '#4ADE80'; $ui.FineIcona.Text = [char]0xE73E }
    'avviso' { $ui.FineCerchio.Fill = Brush '#F59E0B'; $ui.FineIcona.Foreground = Brush '#FBBF24'; $ui.FineIcona.Text = [char]0xE7BA }
  }
  Set-Vista 'PanelFine'
}

function Fine-Copia {
  Chiudi-Lavoro
  $script:Copiati = @($S.Copiati)
  $dur = (Get-Date) - $script:InizioLavoro
  $cartelle = @($script:Piano | ForEach-Object { Split-Path $_.Cartella -Parent } | Select-Object -Unique)
  $script:CartellaDaAprire = if ($cartelle.Count -eq 1) { $cartelle[0] } else { $Destinazione }
  $nomi = ($cartelle | ForEach-Object { Split-Path $_ -Leaf }) -join ', '
  $testo = "$(N $script:Copiati.Count 'file copiato' 'file copiati') ($(GB $S.ByteFatti)) in $(Durata $dur)`n→ $nomi"
  if ($S.Errori) { $testo += "`n$($S.Errori) file non copiati: dettagli in dji_import_studio.log" }
  foreach ($r in $S.Log) { Log $r }
  $ui.Tb.ProgressState = 'None'
  if ($S.Annulla) { Imposta-Fine 'Importazione interrotta' ($testo + "`nRicollega il drone per finire.") 'avviso' }
  elseif ($S.Errori) { Imposta-Fine 'Importazione completata con errori' $testo 'avviso' }
  else { Imposta-Fine 'Importazione completata' $testo 'ok' }
  Log "Importazione finita: $($script:Copiati.Count) copiati, $($S.Errori) errori, annullata=$($S.Annulla)"
  $script:Stato = 'Copiato'
  $video = @($script:Copiati | Where-Object { '.mp4', '.mov' -contains [IO.Path]::GetExtension($_).ToLower() })
  $ui.BtnElimina.Visibility = 'Collapsed'
  if ($script:Analisi.Disp -eq 'Avata 2' -and $video.Count) {
    $ui.Proposta.Visibility = 'Visible'
    $ui.PropostaTitolo.Text = if ($video.Count -eq 1) { 'Vuoi stabilizzare il video?' } else { "Vuoi stabilizzare i $($video.Count) video?" }
    if (-not $script:GyroExe) {
      $ui.PropostaTesto.Text = 'Gyroflow non risulta installato.'; $ui.BtnStabilizza.IsEnabled = $false
    } elseif (-not (Test-Path -LiteralPath $Preset)) {
      $ui.PropostaTesto.Text = "Manca il preset: $Preset"; $ui.BtnStabilizza.IsEnabled = $false
    } else {
      $ui.PropostaTesto.Text = 'Gyroflow con il tuo preset Avata 2 (4K 16:9, H.265 150 Mbps). Gira a priorità bassa: puoi usare il PC nel frattempo. Gli originali restano finché non decidi tu.'
      $ui.BtnStabilizza.IsEnabled = $true; $ui.BtnStabilizza.Visibility = 'Visible'
    }
  } else { $ui.Proposta.Visibility = 'Collapsed' }
  Set-Pillola 'Importazione completata' '#22C55E' $false
  if (-not $AutoTest) { [System.Media.SystemSounds]::Exclamation.Play(); $win.Activate() | Out-Null }
}

function Fine-Stabilizzazione {
  Chiudi-Lavoro
  $script:Stabilizzati = @($S.Fatti_)
  $dur = (Get-Date) - $script:InizioLavoro
  foreach ($r in $S.Log) { Log $r }
  $ui.Tb.ProgressState = 'None'
  $testo = "$(N $S.Ok 'video stabilizzato' 'video stabilizzati') in $(Durata $dur). I file nuovi finiscono con _stabilized."
  if ($S.Errori) { $testo += "`n$($S.Errori) non riusciti: dettagli in dji_import_studio.log" }
  if ($S.Annulla) { Imposta-Fine 'Stabilizzazione interrotta' $testo 'avviso' }
  elseif ($S.Errori) { Imposta-Fine 'Stabilizzazione completata con errori' $testo 'avviso' }
  else { Imposta-Fine 'Stabilizzazione completata' $testo 'ok' }
  Log "Stabilizzazione finita: $($S.Ok) ok, $($S.Errori) errori"
  $script:Stato = 'Stabilizzato'
  $ui.BtnStabilizza.Visibility = 'Collapsed'
  if ($script:Stabilizzati.Count) {
    $byte = ($script:Stabilizzati | ForEach-Object { (Get-Item -LiteralPath $_).Length } | Measure-Object -Sum).Sum
    $ui.Proposta.Visibility = 'Visible'
    $ui.PropostaTitolo.Text = 'Vuoi togliere gli originali?'
    $quanti = if ($script:Stabilizzati.Count -eq 1) { "L'originale non stabilizzato occupa" } else { "I $($script:Stabilizzati.Count) originali non stabilizzati occupano" }
    $ui.PropostaTesto.Text = "$quanti $(GB $byte). Finiscono nel Cestino: puoi ancora recuperarli finché non lo svuoti. Sulla scheda del drone restano comunque."
    $ui.BtnEliminaTesto.Text = "Sposta nel Cestino · libera $(GB $byte)"
    $ui.BtnElimina.Visibility = 'Visible'; $ui.BtnElimina.IsEnabled = $true
  } else { $ui.Proposta.Visibility = 'Collapsed' }
  Set-Pillola 'Stabilizzazione completata' '#22C55E' $false
  if (-not $AutoTest) { [System.Media.SystemSounds]::Exclamation.Play(); $win.Activate() | Out-Null }
}

# ---------------------------------------------------------------- eventi
$ui.BarraTitolo.Add_MouseLeftButtonDown({ $win.DragMove() })
$ui.BtnMin.Add_Click({ $win.WindowState = 'Minimized' })
$ui.BtnChiudi.Add_Click({ $win.Close() })
$win.Add_Closing({
  param($mittente, $evento)
  if ($script:Lavoro -and -not $AutoTest) {
    $r = [System.Windows.MessageBox]::Show('Un lavoro è ancora in corso. Interromperlo e chiudere?', 'DJI Import Studio', 'YesNo', 'Warning')
    if ($r -ne 'Yes') { $evento.Cancel = $true; return }
    $S.Annulla = $true
  }
})
$ui.BtnImporta.Add_Click({ $script:InizioLavoro = Get-Date; Avvia-Copia })
$ui.BtnAnnulla.Add_Click({ $S.Annulla = $true; $ui.BtnAnnulla.IsEnabled = $false; $ui.LavoroFile.Text = 'Interrompo…' })
$ui.BtnStabilizza.Add_Click({ $script:InizioLavoro = Get-Date; Avvia-Stabilizzazione })
$ui.BtnApri.Add_Click({ Start-Process explorer.exe -ArgumentList "`"$($script:CartellaDaAprire)`"" })
$ui.BtnFine.Add_Click({ Mostra-Attesa })   # il controllo periodico ritrova il drone se è ancora collegato
$ui.BtnElimina.Add_Click({
  $n = $script:Stabilizzati.Count
  if (-not $AutoTest) {
    $r = [System.Windows.MessageBox]::Show("Spostare nel Cestino i $n video originali?`n`nLe versioni _stabilized restano dove sono.", 'Conferma', 'YesNo', 'Question')
    if ($r -ne 'Yes') { return }
  }
  $ok = 0; $err = 0
  foreach ($f in $script:Stabilizzati) {
    try {
      if ($AutoTest) { Remove-Item -LiteralPath $f -Force }   # nelle prove i file sono copie usa e getta
      else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f, 'OnlyErrorDialogs', 'SendToRecycleBin') }
      $ok++
    } catch { $err++; Log "Cestino non riuscito su ${f}: $($_.Exception.Message)" }
  }
  Log "Originali nel Cestino: $ok (errori $err)"
  $ui.BtnElimina.IsEnabled = $false; $ui.BtnEliminaTesto.Text = "Fatto: $(N $ok 'originale' 'originali') nel Cestino"
  $ui.PropostaTesto.Text = 'Per liberare davvero lo spazio svuota il Cestino quando hai controllato i video stabilizzati.'
  if ($err) { $ui.PropostaTesto.Text += " $err file non spostati: vedi il log." }
})

# ---------------------------------------------------------------- ciclo periodico
$script:TestPasso = 0
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$script:UltimoControllo = [datetime]::MinValue
$timer.Add_Tick({
  try {
    if ($script:Lavoro) {
      $trascorso = ((Get-Date) - $script:InizioLavoro).TotalSeconds
      if ($script:Stato -eq 'Copia') {
        $fraz = if ($script:TotaleByte) { [double]$S.ByteFatti / $script:TotaleByte } else { 0 }
        $ui.Barra.Value = 1000 * $fraz; $ui.Percentuale.Text = ('{0:N0}%' -f (100 * $fraz)); $ui.Tb.ProgressValue = $fraz
        $vel = if ($trascorso -gt 1) { $S.ByteFatti / $trascorso } else { 0 }
        $ui.LavoroFile.Text = "File $([math]::Min($S.Fatti + 1, $script:Piano.Count)) di $($script:Piano.Count) · $($S.Corrente)"
        if ($vel -gt 0) {
          $resto = [TimeSpan]::FromSeconds(($script:TotaleByte - $S.ByteFatti) / $vel)
          $ui.LavoroEta.Text = ('{0}/s · mancano {1}' -f (GB $vel), $(if ($resto.TotalMinutes -ge 1) { '{0} min' -f [math]::Ceiling($resto.TotalMinutes) } else { '{0} s' -f [math]::Ceiling($resto.TotalSeconds) }))
        }
        $ui.PiedeDx.Text = "$(GB $S.ByteFatti) di $(GB $script:TotaleByte)"
        if ($S.Finito) { $ui.PiedeDx.Text = ''; Fine-Copia }
      } elseif ($script:Stato -eq 'Stabilizza') {
        $n = [math]::Max(1, $script:DaStabilizzare.Count)
        $fraz = ([double]$S.Fatti + [double]$S.Frazione) / $n
        if ($fraz -gt 1) { $fraz = 1 }
        $ui.Barra.Value = 1000 * $fraz; $ui.BarraClip.Value = 1000 * [double]$S.Frazione
        $ui.Percentuale.Text = ('{0:N0}%' -f (100 * $fraz)); $ui.Tb.ProgressValue = $fraz
        $ui.LavoroFile.Text = "Video $([math]::Min($S.Fatti + 1, $n)) di $n · $($S.Corrente)"
        if ($fraz -gt 0.02) {
          $resto = [TimeSpan]::FromSeconds($trascorso * (1 - $fraz) / $fraz)
          $ui.LavoroEta.Text = 'mancano circa ' + $(if ($resto.TotalMinutes -ge 1) { '{0} min' -f [math]::Ceiling($resto.TotalMinutes) } else { '{0} s' -f [math]::Ceiling($resto.TotalSeconds) })
        } else { $ui.LavoroEta.Text = 'preparo Gyroflow…' }
        if ($S.Finito) { Fine-Stabilizzazione }
      }
    } elseif ((Get-Date) - $script:UltimoControllo -gt [TimeSpan]::FromSeconds(1.5)) {
      $script:UltimoControllo = Get-Date
      $unita = @(Unita-Candidate)
      if ($script:Stato -eq 'Attesa' -and $unita.Count) { Mostra-Collegato $unita }
      elseif ($script:Stato -eq 'Collegato' -and @($script:UnitaMostrata | Where-Object { $unita -notcontains $_ }).Count) {
        Log "Scollegato $($script:UnitaMostrata -join ', ')"; Mostra-Attesa
      }
    }

    # sequenza automatica solo per le prove
    if ($AutoTest) {
      switch ($script:TestPasso) {
        0 { if ($script:Stato -eq 'Attesa') { Save-Snap '1-attesa' }; $script:TestPasso = 1 }
        1 { if ($script:Stato -eq 'Collegato') { Save-Snap '2-collegato'; $script:TestPasso = 2; $script:InizioLavoro = Get-Date; Avvia-Copia } }
        2 { if ($script:Stato -eq 'Copia' -and $S.ByteFatti -gt 0) { Save-Snap '3-copia'; $script:TestPasso = 3 } }
        3 { if ($script:Stato -eq 'Copiato') { Save-Snap '4-copiato'; $script:TestPasso = 4; $script:InizioLavoro = Get-Date; Avvia-Stabilizzazione } }
        4 { if ($script:Stato -eq 'Stabilizza' -and [double]$S.Frazione -gt 0.3) { Save-Snap '5-stabilizza'; $script:TestPasso = 5 } }
        5 { if ($script:Stato -eq 'Stabilizzato') { Save-Snap '6-stabilizzato'; $script:TestPasso = 6 } }
        6 { $ui.BtnElimina.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Button]::ClickEvent))); Save-Snap '7-cestino'; $script:TestPasso = 7; $win.Close() }
      }
    }
  } catch {
    Log "Errore: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"
  }
})

Mostra-Attesa
$ui.Proposta.Visibility = 'Collapsed'
$timer.Start()
Log 'App aperta'
[void]$win.ShowDialog()
$timer.Stop()
if ($script:Lavoro) { $S.Annulla = $true; Start-Sleep -Milliseconds 500 }
Log 'App chiusa'
$mutex.ReleaseMutex()
