# ============================================================
#  SRTN TV - Windows Xtream Codes Oynatici
#  PowerShell + WinForms + VLC  (modern koyu tema, kanal logolari)
# ============================================================

# --- Kendi konsol penceresini gizle (.bat ile acilirsa) ---
try {
    Add-Type -Name W -Namespace Con -MemberDefinition '
[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr hWnd, int n);'
    $h = [Con.W]::GetConsoleWindow(); if ($h -ne [System.IntPtr]::Zero) { [Con.W]::ShowWindow($h, 0) | Out-Null }
} catch {}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls11 -bor [Net.SecurityProtocolType]::Tls

$ErrorActionPreference = 'Stop'

# ---- Yollar / ayar ----
$ScriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ScriptDir) { $ScriptDir = (Get-Location).Path }
$ConfigPath = Join-Path $ScriptDir 'config.json'
$ErrLog     = Join-Path $ScriptDir 'error.log'

trap {
    $msg = "[$(Get-Date -Format 'HH:mm:ss')] HATA: $($_.Exception.Message)`r`n$($_.ScriptStackTrace)`r`n"
    try { Add-Content -Path $ErrLog -Value $msg -Encoding UTF8 } catch {}
    try { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'SRTN TV - Baslangic Hatasi', 'OK', 'Error') | Out-Null } catch {}
    break
}

# ============================================================
#  TEMA (renk paleti)
# ============================================================
function C($r,$g,$b){ [System.Drawing.Color]::FromArgb($r,$g,$b) }
$T = @{
    Bg0    = C 18 20 27      # pencere
    Bg1    = C 26 29 38      # header / paneller
    Bg2    = C 22 24 32      # listeler
    RowA   = C 28 31 41      # satir (cift)
    RowB   = C 24 26 34      # satir (tek)
    Accent = C 59 130 246    # mavi vurgu
    AccentDim = C 37 61 110
    Ok     = C 74 201 126
    Text   = C 236 238 244
    Sub    = C 150 157 173
    Line   = C 44 48 60
    InputBg= C 34 38 50
}

$Script:VlcPath = $null
foreach ($c in @('C:\Program Files\VideoLAN\VLC\vlc.exe','C:\Program Files (x86)\VideoLAN\VLC\vlc.exe')) { if (Test-Path $c) { $Script:VlcPath = $c; break } }

function Load-Config {
    if (Test-Path $ConfigPath) { try { return (Get-Content $ConfigPath -Raw | ConvertFrom-Json) } catch { } }
    return [pscustomobject]@{ server=''; username=''; password=''; format='ts'; remember=$true }
}
function Save-Config($cfg) { try { $cfg | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8 } catch { } }
$Cfg = Load-Config
if (-not ($Cfg.PSObject.Properties['installed_version'])) { $Cfg | Add-Member -NotePropertyName installed_version -NotePropertyValue 0 -Force }

# ============================================================
#  OTOMATIK GUNCELLEME
#  Tek adres: update_url.txt icindeki (GitHub'daki update.json) raw adresi.
#  update.json ornegi:
#  { "version":2, "script_url":"https://.../SRTNTV.ps1", "server":"http://nexa4k.space:8080", "message":"" }
# ============================================================
$Script:RemoteServer = $null
$UpdateUrl = ''
$uf = Join-Path $ScriptDir 'update_url.txt'
if (Test-Path $uf) { try { $tmp=(Get-Content $uf -Raw).Trim(); if ($tmp) { $UpdateUrl=$tmp } } catch {} }

function Http-GetString($url,$timeoutMs){
    $req=[System.Net.HttpWebRequest]::Create($url)
    $req.Timeout=$timeoutMs; $req.ReadWriteTimeout=$timeoutMs; $req.UserAgent='SRTNTV'
    $req.CachePolicy=New-Object System.Net.Cache.RequestCachePolicy ([System.Net.Cache.RequestCacheLevel]::NoCacheNoStore)
    $resp=$req.GetResponse()
    try { $sr=New-Object System.IO.StreamReader($resp.GetResponseStream(),[System.Text.Encoding]::UTF8); return $sr.ReadToEnd() }
    finally { if ($sr){$sr.Close()}; $resp.Close() }
}

function Check-Update {
    if (-not $UpdateUrl -or $UpdateUrl -notmatch '^https?://') { return }
    try {
        $meta = Http-GetString $UpdateUrl 6000 | ConvertFrom-Json
        if ($meta.server) { $Script:RemoteServer = [string]$meta.server }
        $remoteVer = 0; [void][int]::TryParse([string]$meta.version,[ref]$remoteVer)
        $localVer  = 0; [void][int]::TryParse([string]$Cfg.installed_version,[ref]$localVer)
        if ($remoteVer -gt $localVer -and $meta.script_url) {
            $new = Http-GetString ([string]$meta.script_url) 20000
            if ($new -and $new.Length -gt 3000 -and $new.Contains('SRTN TV')) {
                $self = Join-Path $ScriptDir 'SRTNTV.ps1'
                Set-Content -Path $self -Value $new -Encoding UTF8
                $Cfg.installed_version = $remoteVer
                if ($Script:RemoteServer) { $Cfg.server = $Script:RemoteServer }
                Save-Config $Cfg
                $vbs = Join-Path $ScriptDir 'SRTN TV.vbs'
                if (Test-Path $vbs) { Start-Process 'wscript.exe' -ArgumentList "`"$vbs`"" }
                else { Start-Process 'powershell.exe' -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-WindowStyle','Hidden','-File',"`"$self`"" }
                [Environment]::Exit(0)
            }
        }
    } catch {}
}
Check-Update

# ---- Durum (global) ----
$Script:Base=''; $Script:User=''; $Script:Pass=''
$Script:LiveCats=@{}; $Script:VodCats=@{}; $Script:SerCats=@{}
$Script:LiveAll=@(); $Script:VodAll=@(); $Script:SerAll=@()
$Script:CurrentMode='live'
$Script:Filtered = New-Object System.Collections.ArrayList
$Script:LogoCache = @{}     # url -> Image / $false / $null(loading)

# ============================================================
#  HTTP
# ============================================================
try { [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true } } catch { }
[System.Net.ServicePointManager]::DefaultConnectionLimit = 24

function Parse-Json($s) {
    if ([string]::IsNullOrWhiteSpace($s)) { return $null }
    try { return ($s | ConvertFrom-Json) }
    catch {
        Add-Type -AssemblyName System.Web.Extensions -ErrorAction SilentlyContinue
        $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer
        $js.MaxJsonLength = [int]::MaxValue; $js.RecursionLimit = 1000
        return $js.DeserializeObject($s)
    }
}
function Api-Get($action, $extra) {
    $url = "$Script:Base/player_api.php?username=$([Uri]::EscapeDataString($Script:User))&password=$([Uri]::EscapeDataString($Script:Pass))"
    if ($action) { $url += "&action=$action" }
    if ($extra)  { $url += $extra }
    $wc = New-Object System.Net.WebClient
    $wc.Encoding = [System.Text.Encoding]::UTF8
    $wc.Headers.Add('User-Agent','okhttp/4.9.3')
    try { return Parse-Json ($wc.DownloadString($url)) } finally { $wc.Dispose() }
}

# ============================================================
#  LOGO (lazy + cache)
# ============================================================
function Get-ItemIcon($item){
    if (-not $item) { return $null }
    $u = $null
    if ($item.PSObject.Properties['stream_icon']) { $u = [string]$item.stream_icon }
    if ((-not $u) -and $item.PSObject.Properties['cover']) { $u = [string]$item.cover }
    if ($u -and $u -notmatch '^https?://') { $u = $null }
    return $u
}
function Request-Logo($url){
    if (-not $url) { return $null }
    if ($Script:LogoCache.ContainsKey($url)) { return $Script:LogoCache[$url] }
    $Script:LogoCache[$url] = $null   # yukleniyor
    try {
        $wc = New-Object System.Net.WebClient
        $wc.Headers.Add('User-Agent','Mozilla/5.0')
        $wc | Add-Member -NotePropertyName __url -NotePropertyValue $url -Force
        $wc.Add_DownloadDataCompleted({
            param($s,$e)
            $key = $s.__url
            try {
                if (-not $e.Error -and $e.Result -and $e.Result.Length -gt 0) {
                    $ms = New-Object System.IO.MemoryStream (,$e.Result)
                    $src = [System.Drawing.Image]::FromStream($ms)
                    $bmp = New-Object System.Drawing.Bitmap $src
                    $src.Dispose(); $ms.Dispose()
                    $Script:LogoCache[$key] = $bmp
                } else { $Script:LogoCache[$key] = $false }
            } catch { $Script:LogoCache[$key] = $false }
            try { if ($lstChan -and $lstChan.IsHandleCreated) { $lstChan.BeginInvoke([Action]{ $lstChan.Invalidate() }) | Out-Null } } catch {}
            try { $s.Dispose() } catch {}
        })
        $wc.DownloadDataAsync([Uri]$url)
    } catch { $Script:LogoCache[$url] = $false }
    return $null
}

# ============================================================
#  ARAYUZ
# ============================================================
$form = New-Object System.Windows.Forms.Form
$form.Text = 'SRTN TV'
$form.Size = New-Object System.Drawing.Size(1060,700)
$form.StartPosition = 'CenterScreen'
$form.MinimumSize = New-Object System.Drawing.Size(880,560)
$form.BackColor = $T.Bg0
$form.ForeColor = $T.Text
$form.Font = New-Object System.Drawing.Font('Segoe UI',9.5)
try { $icoPath = Join-Path $ScriptDir 'app.ico'; if (Test-Path $icoPath) { $form.Icon = New-Object System.Drawing.Icon $icoPath } } catch {}

# yardimci: flat buton
function New-FlatButton($text,$w,$h){
    $b = New-Object System.Windows.Forms.Button
    $b.Text=$text; $b.Width=$w; $b.Height=$h
    $b.FlatStyle='Flat'; $b.FlatAppearance.BorderSize=0
    $b.BackColor=$T.InputBg; $b.ForeColor=$T.Text
    $b.Font=New-Object System.Drawing.Font('Segoe UI',9.5)
    $b.Cursor='Hand'
    return $b
}
function Style-Input($ctl){
    $ctl.BackColor=$T.InputBg; $ctl.ForeColor=$T.Text; $ctl.BorderStyle='FixedSingle'
}

# ---------- HEADER ----------
$header = New-Object System.Windows.Forms.Panel
$header.Dock='Top'; $header.Height=118; $header.BackColor=$T.Bg1
$form.Controls.Add($header)

# ince vurgu seridi (header altinda)
$accentBar = New-Object System.Windows.Forms.Panel
$accentBar.Dock='Top'; $accentBar.Height=2; $accentBar.BackColor=$T.Accent
$form.Controls.Add($accentBar)

# Logo/baslik
$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text='SRTN  TV'; $lblTitle.Left=18; $lblTitle.Top=10; $lblTitle.AutoSize=$true
$lblTitle.ForeColor=$T.Text; $lblTitle.Font=New-Object System.Drawing.Font('Segoe UI',15,[System.Drawing.FontStyle]::Bold)
$header.Controls.Add($lblTitle)
# kucuk mavi nokta (gercek panel, kodlamadan bagimsiz)
$lblDot = New-Object System.Windows.Forms.Panel
$lblDot.Left=136; $lblDot.Top=20; $lblDot.Width=8; $lblDot.Height=8; $lblDot.BackColor=$T.Accent
$header.Controls.Add($lblDot)

function Mk-Label($text,$x,$y){
    $l=New-Object System.Windows.Forms.Label; $l.Text=$text; $l.Left=$x; $l.Top=$y; $l.AutoSize=$true
    $l.ForeColor=$T.Sub; $l.Font=New-Object System.Drawing.Font('Segoe UI',8.5)
    return $l
}

$header.Controls.Add((Mk-Label 'SUNUCU' 18 46))
$txtServer = New-Object System.Windows.Forms.TextBox; $txtServer.Left=18; $txtServer.Top=64; $txtServer.Width=300; Style-Input $txtServer
$header.Controls.Add($txtServer)

$header.Controls.Add((Mk-Label 'KULLANICI' 332 46))
$txtUser = New-Object System.Windows.Forms.TextBox; $txtUser.Left=332; $txtUser.Top=64; $txtUser.Width=170; Style-Input $txtUser
$header.Controls.Add($txtUser)

$header.Controls.Add((Mk-Label 'SIFRE' 516 46))
$txtPass = New-Object System.Windows.Forms.TextBox; $txtPass.Left=516; $txtPass.Top=64; $txtPass.Width=170; $txtPass.UseSystemPasswordChar=$true; Style-Input $txtPass
$header.Controls.Add($txtPass)

$chkShow = New-Object System.Windows.Forms.CheckBox
$chkShow.Text='Goster'; $chkShow.Left=516; $chkShow.Top=90; $chkShow.AutoSize=$true; $chkShow.ForeColor=$T.Sub
$chkShow.Add_CheckedChanged({ $txtPass.UseSystemPasswordChar = -not $chkShow.Checked })
$header.Controls.Add($chkShow)
$chkRemember = New-Object System.Windows.Forms.CheckBox
$chkRemember.Text='Hatirla'; $chkRemember.Left=600; $chkRemember.Top=90; $chkRemember.AutoSize=$true; $chkRemember.ForeColor=$T.Sub
$header.Controls.Add($chkRemember)

$btnConnect = New-FlatButton 'BAGLAN' 120 38
$btnConnect.Left=700; $btnConnect.Top=62; $btnConnect.BackColor=$T.Accent
$btnConnect.Font=New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Bold)
$btnConnect.FlatAppearance.MouseOverBackColor = (C 79 150 255)
$header.Controls.Add($btnConnect)

# hesap kutusu (sag ust)
$lblAcct = New-Object System.Windows.Forms.Label
$lblAcct.Left=838; $lblAcct.Top=44; $lblAcct.Width=200; $lblAcct.Height=60
$lblAcct.ForeColor=$T.Ok; $lblAcct.Font=New-Object System.Drawing.Font('Segoe UI',8.5)
$lblAcct.TextAlign='MiddleLeft'
$header.Controls.Add($lblAcct)

# ---------- MOD SERIDI (segment) ----------
$modePanel = New-Object System.Windows.Forms.Panel
$modePanel.Dock='Top'; $modePanel.Height=48; $modePanel.BackColor=$T.Bg0
$form.Controls.Add($modePanel)

$btnLive   = New-FlatButton 'Canli TV' 118 32
$btnVod    = New-FlatButton 'Filmler'  118 32
$btnSeries = New-FlatButton 'Diziler'  118 32
$btnLive.Left=18;  $btnLive.Top=8
$btnVod.Left=140;  $btnVod.Top=8
$btnSeries.Left=262; $btnSeries.Top=8
$modePanel.Controls.AddRange(@($btnLive,$btnVod,$btnSeries))

$lblFormat = Mk-Label 'FORMAT' 760 2; $lblFormat.Top=4; $lblFormat.Left=760
$modePanel.Controls.Add($lblFormat)
$cmbFormat = New-Object System.Windows.Forms.ComboBox
$cmbFormat.Left=760; $cmbFormat.Top=18; $cmbFormat.Width=80; $cmbFormat.DropDownStyle='DropDownList'
$cmbFormat.FlatStyle='Flat'; $cmbFormat.BackColor=$T.InputBg; $cmbFormat.ForeColor=$T.Text
[void]$cmbFormat.Items.AddRange(@('ts','m3u8'))
$modePanel.Controls.Add($cmbFormat)

# ---------- GOVDE ----------
$split = New-Object System.Windows.Forms.SplitContainer
$split.Dock='Fill'; $split.BackColor=$T.Line; $split.SplitterWidth=2
$form.Controls.Add($split); $split.BringToFront()

# Sol baslik
$lblCat = New-Object System.Windows.Forms.Label
$lblCat.Text='  KATEGORILER'; $lblCat.Dock='Top'; $lblCat.Height=30; $lblCat.TextAlign='MiddleLeft'
$lblCat.BackColor=$T.Bg1; $lblCat.ForeColor=$T.Sub; $lblCat.Font=New-Object System.Drawing.Font('Segoe UI',8.5,[System.Drawing.FontStyle]::Bold)
$lstCat = New-Object System.Windows.Forms.ListBox
$lstCat.Dock='Fill'; $lstCat.BackColor=$T.Bg2; $lstCat.ForeColor=$T.Text
$lstCat.BorderStyle='None'; $lstCat.IntegralHeight=$false
$lstCat.DrawMode='OwnerDrawFixed'; $lstCat.ItemHeight=32
$split.Panel1.Controls.Add($lstCat); $split.Panel1.Controls.Add($lblCat)
$split.Panel1.BackColor=$T.Bg2

# Sag: arama + liste
$searchWrap = New-Object System.Windows.Forms.Panel
$searchWrap.Dock='Top'; $searchWrap.Height=42; $searchWrap.BackColor=$T.Bg1; $searchWrap.Padding='8,6,8,6'
$txtSearch = New-Object System.Windows.Forms.TextBox
$txtSearch.Dock='Fill'; Style-Input $txtSearch; $txtSearch.Font=New-Object System.Drawing.Font('Segoe UI',10)
$searchWrap.Controls.Add($txtSearch)
$lblSearchIcon = New-Object System.Windows.Forms.Label
$lblSearchIcon.Text='  Ara:'; $lblSearchIcon.Dock='Left'; $lblSearchIcon.Width=46; $lblSearchIcon.TextAlign='MiddleLeft'
$lblSearchIcon.BackColor=$T.InputBg; $lblSearchIcon.ForeColor=$T.Sub
$searchWrap.Controls.Add($lblSearchIcon)

$lstChan = New-Object System.Windows.Forms.ListBox
$lstChan.Dock='Fill'; $lstChan.BackColor=$T.Bg2; $lstChan.ForeColor=$T.Text
$lstChan.BorderStyle='None'; $lstChan.IntegralHeight=$false
$lstChan.DrawMode='OwnerDrawFixed'; $lstChan.ItemHeight=46
$split.Panel2.Controls.Add($lstChan); $split.Panel2.Controls.Add($searchWrap)
$split.Panel2.BackColor=$T.Bg2

# ---------- DURUM ----------
$status = New-Object System.Windows.Forms.Panel
$status.Dock='Bottom'; $status.Height=26; $status.BackColor=$T.Bg1
$statusLbl = New-Object System.Windows.Forms.Label
$statusLbl.Dock='Fill'; $statusLbl.TextAlign='MiddleLeft'; $statusLbl.ForeColor=$T.Sub
$statusLbl.Padding='10,0,0,0'
$statusLbl.Text = if ($Script:VlcPath) { "Hazir   -   VLC bulundu" } else { "DIKKAT: VLC bulunamadi - oynatma calismaz (videolan.org)" }
$status.Controls.Add($statusLbl)
$form.Controls.Add($status)
function Set-Status($t){ $statusLbl.Text = "  $t"; $status.Refresh() }

# ============================================================
#  OWNER-DRAW
# ============================================================
$sfLeft = New-Object System.Drawing.StringFormat
$sfLeft.LineAlignment='Center'; $sfLeft.Trimming='EllipsisCharacter'; $sfLeft.FormatFlags=[System.Drawing.StringFormatFlags]::NoWrap
$sfCenter = New-Object System.Drawing.StringFormat
$sfCenter.Alignment='Center'; $sfCenter.LineAlignment='Center'
$fontItem = New-Object System.Drawing.Font('Segoe UI',10)
$fontCat  = New-Object System.Drawing.Font('Segoe UI',9.5)
$fontLogo = New-Object System.Drawing.Font('Segoe UI',11,[System.Drawing.FontStyle]::Bold)

$placeholderColors = @((C 99 102 241),(C 236 72 153),(C 34 197 94),(C 234 179 8),(C 14 165 233),(C 249 115 22),(C 168 85 247),(C 20 184 166))

# Kategori ciZimi
$lstCat.Add_DrawItem({
    param($s,$e)
    if ($e.Index -lt 0) { return }
    $g=$e.Graphics; $r=$e.Bounds
    $sel = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
    $bg = if ($sel) { $T.AccentDim } elseif ($e.Index % 2) { $T.RowB } else { $T.RowA }
    $g.FillRectangle((New-Object System.Drawing.SolidBrush $bg), $r)
    if ($sel) { $g.FillRectangle((New-Object System.Drawing.SolidBrush $T.Accent), (New-Object System.Drawing.Rectangle $r.X,$r.Y,3,$r.Height)) }
    $txt=[string]$s.Items[$e.Index]
    $tr = New-Object System.Drawing.RectangleF ($r.X+14),$r.Y,($r.Width-18),$r.Height
    $g.DrawString($txt,$fontCat,(New-Object System.Drawing.SolidBrush $T.Text),$tr,$sfLeft)
})

# Kanal cizimi (logo + ad)
$lstChan.Add_DrawItem({
    param($s,$e)
    if ($e.Index -lt 0) { return }
    $g=$e.Graphics; $r=$e.Bounds
    $g.SmoothingMode='AntiAlias'; $g.InterpolationMode='HighQualityBicubic'
    $sel = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
    $bg = if ($sel) { $T.AccentDim } elseif ($e.Index % 2) { $T.RowB } else { $T.RowA }
    $g.FillRectangle((New-Object System.Drawing.SolidBrush $bg), $r)
    if ($sel) { $g.FillRectangle((New-Object System.Drawing.SolidBrush $T.Accent), (New-Object System.Drawing.Rectangle $r.X,$r.Y,3,$r.Height)) }

    $item = if ($e.Index -lt $Script:Filtered.Count) { $Script:Filtered[$e.Index] } else { $null }
    $name = if ($item) { [string]$item.name } else { [string]$s.Items[$e.Index] }

    $sz=32; $lx=$r.X+12; $ly=$r.Y + [int](($r.Height-$sz)/2)
    $url = Get-ItemIcon $item
    $img = Request-Logo $url
    if ($img -is [System.Drawing.Image]) {
        try { $g.DrawImage($img, (New-Object System.Drawing.Rectangle $lx,$ly,$sz,$sz)) } catch {}
    } else {
        $ci = [Math]::Abs($name.GetHashCode()) % $placeholderColors.Count
        $g.FillRectangle((New-Object System.Drawing.SolidBrush $placeholderColors[$ci]), (New-Object System.Drawing.Rectangle $lx,$ly,$sz,$sz))
        $ch = if ($name.Length -gt 0) { $name.Substring(0,1).ToUpper() } else { '?' }
        $g.DrawString($ch,$fontLogo,[System.Drawing.Brushes]::White,(New-Object System.Drawing.RectangleF $lx,$ly,$sz,$sz),$sfCenter)
    }

    $tr = New-Object System.Drawing.RectangleF ($lx+$sz+12),$r.Y,($r.Width-$lx-$sz-20),$r.Height
    $tb = if ($sel) { [System.Drawing.Brushes]::White } else { (New-Object System.Drawing.SolidBrush $T.Text) }
    $g.DrawString($name,$fontItem,$tb,$tr,$sfLeft)
})

# ============================================================
#  MANTIK
# ============================================================
function Normalize-Server($s){ $s=$s.Trim(); if ($s -notmatch '^https?://'){ $s='http://'+$s }; return $s.TrimEnd('/') }

function Fill-Categories {
    $lstCat.BeginUpdate(); $lstCat.Items.Clear()
    [void]$lstCat.Items.Add('[ TUMU ]')
    $map = switch ($Script:CurrentMode) { 'live'{$Script:LiveCats} 'vod'{$Script:VodCats} 'series'{$Script:SerCats} }
    foreach ($k in ($map.Keys | Sort-Object { $map[$_] })) { [void]$lstCat.Items.Add($map[$k]) }
    $lstCat.EndUpdate()
    if ($lstCat.Items.Count -gt 0) { $lstCat.SelectedIndex = 0 }
}
function Get-ModeData {
    switch ($Script:CurrentMode) {
        'live'   { return @{ all=$Script:LiveAll; cats=$Script:LiveCats } }
        'vod'    { return @{ all=$Script:VodAll;  cats=$Script:VodCats } }
        'series' { return @{ all=$Script:SerAll;  cats=$Script:SerCats } }
    }
}
function Fill-Channels {
    $data=Get-ModeData; $all=$data.all; $cats=$data.cats
    $selCatName=[string]$lstCat.SelectedItem
    $search=$txtSearch.Text.Trim().ToLower()
    $selCatId=$null
    if ($selCatName -and $selCatName -notlike '*TUMU*') {
        foreach ($k in $cats.Keys) { if ($cats[$k] -eq $selCatName) { $selCatId=[string]$k; break } }
    }
    try {
        $Script:Filtered = New-Object System.Collections.ArrayList
        $names = New-Object System.Collections.ArrayList
        foreach ($item in $all) {
            if ($selCatId -and ([string]$item.category_id) -ne $selCatId) { continue }
            $nm=[string]$item.name
            if ($search -and ($nm.ToLower().IndexOf($search) -lt 0)) { continue }
            [void]$Script:Filtered.Add($item); [void]$names.Add($nm)
        }
        $lstChan.BeginUpdate(); $lstChan.Items.Clear()
        if ($names.Count -gt 0) { [void]$lstChan.Items.AddRange($names.ToArray()) }
        $lstChan.EndUpdate()
        $modeAd = @{ live='Canli TV'; vod='Filmler'; series='Diziler' }[$Script:CurrentMode]
        Set-Status ("$($lstChan.Items.Count) oge   -   $modeAd")
    } catch {
        try { Add-Content -Path $ErrLog -Value "[$(Get-Date -Format 'HH:mm:ss')] Fill-Channels: $($_.Exception.Message)" -Encoding UTF8 } catch {}
    }
}

function Connect-Panel {
    try {
        $Script:Base=Normalize-Server $txtServer.Text; $Script:User=$txtUser.Text.Trim(); $Script:Pass=$txtPass.Text
        if (-not $Script:Base -or -not $Script:User) { [void][System.Windows.Forms.MessageBox]::Show('Sunucu ve kullanici adi gerekli.'); return }
        Set-Status 'Baglaniliyor...'; $form.Cursor='WaitCursor'
        $info = Api-Get $null $null
        if ($null -eq $info -or $null -eq $info.user_info) { throw "Sunucudan gecerli yanit alinamadi. Sunucu adresi/portu dogru mu?" }
        if ([string]$info.user_info.auth -ne '1') { throw "Giris basarisiz (kullanici adi/sifre hatali veya hesap pasif)." }
        $exp=$info.user_info.exp_date
        $expTxt = if ($exp -and $exp -ne 'null') { (Get-Date '1970-01-01Z').AddSeconds([double]$exp).ToString('dd.MM.yyyy') } else { 'Sinirsiz' }
        $lblAcct.Text = "AKTIF`nBitis: $expTxt`nBaglanti: $($info.user_info.active_cons)/$($info.user_info.max_connections)"

        Set-Status 'Canli TV yukleniyor...'
        $Script:LiveCats=@{}; foreach($c in (Api-Get 'get_live_categories' $null)){ $Script:LiveCats[[string]$c.category_id]=[string]$c.category_name }
        $Script:LiveAll=@(Api-Get 'get_live_streams' $null)
        Set-Status 'Filmler yukleniyor...'
        $Script:VodCats=@{}; foreach($c in (Api-Get 'get_vod_categories' $null)){ $Script:VodCats[[string]$c.category_id]=[string]$c.category_name }
        $Script:VodAll=@(Api-Get 'get_vod_streams' $null)
        Set-Status 'Diziler yukleniyor...'
        $Script:SerCats=@{}; foreach($c in (Api-Get 'get_series_categories' $null)){ $Script:SerCats[[string]$c.category_id]=[string]$c.category_name }
        $Script:SerAll=@(Api-Get 'get_series' $null)

        if ($chkRemember.Checked) { $Cfg.server=$txtServer.Text; $Cfg.username=$Script:User; $Cfg.password=$Script:Pass; $Cfg.remember=$true }
        else { $Cfg.server=$txtServer.Text; $Cfg.username=''; $Cfg.password=''; $Cfg.remember=$false }
        $Cfg.format=$cmbFormat.Text; Save-Config $Cfg

        Set-Mode 'live'
        Set-Status ("Baglandi   -   Canli: $($Script:LiveAll.Count)   Film: $($Script:VodAll.Count)   Dizi: $($Script:SerAll.Count)")
    } catch {
        Set-Status 'Baglanti hatasi.'
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Baglanti Hatasi','OK','Error')
    } finally { $form.Cursor='Default' }
}

function Play-Url($url){
    if (-not $Script:VlcPath) { [void][System.Windows.Forms.MessageBox]::Show("VLC bulunamadi. videolan.org adresinden kurun.",'VLC yok','OK','Warning'); return }
    Set-Status "Oynatiliyor..."; Start-Process -FilePath $Script:VlcPath -ArgumentList @($url)
}
function Play-Selected {
    $idx=$lstChan.SelectedIndex
    if ($idx -lt 0 -or $idx -ge $Script:Filtered.Count) { return }
    $item=$Script:Filtered[$idx]
    $fmt= if ($cmbFormat.Text) { $cmbFormat.Text } else { 'ts' }
    $u=[Uri]::EscapeDataString($Script:User); $p=[Uri]::EscapeDataString($Script:Pass)
    switch ($Script:CurrentMode) {
        'live'   { Play-Url "$Script:Base/live/$u/$p/$($item.stream_id).$fmt" }
        'vod'    { $ext= if($item.container_extension){$item.container_extension}else{'mp4'}; Play-Url "$Script:Base/movie/$u/$p/$($item.stream_id).$ext" }
        'series' { Show-Episodes $item }
    }
}
function Show-Episodes($series){
    try {
        $form.Cursor='WaitCursor'; Set-Status "Bolumler yukleniyor: $($series.name)"
        $info=Api-Get 'get_series_info' "&series_id=$($series.series_id)"
        $eps=New-Object System.Collections.ArrayList; $labels=New-Object System.Collections.ArrayList
        if ($info.episodes) { foreach ($sp in $info.episodes.PSObject.Properties) { foreach ($ep in $sp.Value) { [void]$eps.Add($ep); [void]$labels.Add("S$($sp.Name) B$($ep.episode_num)  -  $($ep.title)") } } }
        $form.Cursor='Default'
        if ($eps.Count -eq 0) { [void][System.Windows.Forms.MessageBox]::Show('Bolum bulunamadi.'); return }
        $dlg=New-Object System.Windows.Forms.Form
        $dlg.Text=$series.name; $dlg.Size=New-Object System.Drawing.Size(600,540); $dlg.StartPosition='CenterParent'
        $dlg.BackColor=$T.Bg0; $dlg.ForeColor=$T.Text; $dlg.Font=$form.Font
        $lb=New-Object System.Windows.Forms.ListBox; $lb.Dock='Fill'; $lb.BackColor=$T.Bg2; $lb.ForeColor=$T.Text; $lb.BorderStyle='None'; $lb.IntegralHeight=$false
        foreach($l in $labels){ [void]$lb.Items.Add($l) }
        $pnl=New-Object System.Windows.Forms.Panel; $pnl.Dock='Bottom'; $pnl.Height=50; $pnl.BackColor=$T.Bg1
        $bPlay=New-FlatButton 'OYNAT' 130 34; $bPlay.BackColor=$T.Accent; $bPlay.Left=445; $bPlay.Top=8
        $bPlay.Font=New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Bold)
        $pnl.Controls.Add($bPlay); $dlg.Controls.Add($lb); $dlg.Controls.Add($pnl)
        $playEp={ $i=$lb.SelectedIndex; if($i -lt 0){return}; $ep=$eps[$i]; $u=[Uri]::EscapeDataString($Script:User); $p=[Uri]::EscapeDataString($Script:Pass); $ext= if($ep.container_extension){$ep.container_extension}else{'mp4'}; Play-Url "$Script:Base/series/$u/$p/$($ep.id).$ext" }
        $bPlay.Add_Click($playEp); $lb.Add_DoubleClick($playEp)
        [void]$dlg.ShowDialog($form)
    } catch { $form.Cursor='Default'; [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Hata','OK','Error') }
}

function Set-Mode($m){
    $Script:CurrentMode=$m
    foreach($b in @($btnLive,$btnVod,$btnSeries)){ $b.BackColor=$T.InputBg; $b.ForeColor=$T.Sub }
    switch($m){ 'live'{$btnLive.BackColor=$T.Accent;$btnLive.ForeColor=$T.Text} 'vod'{$btnVod.BackColor=$T.Accent;$btnVod.ForeColor=$T.Text} 'series'{$btnSeries.BackColor=$T.Accent;$btnSeries.ForeColor=$T.Text} }
    if ($Script:LiveAll.Count -or $Script:VodAll.Count -or $Script:SerAll.Count) { Fill-Categories; Fill-Channels }
}

# ---- Olaylar ----
$btnConnect.Add_Click({ Connect-Panel })
$btnLive.Add_Click({ Set-Mode 'live' })
$btnVod.Add_Click({ Set-Mode 'vod' })
$btnSeries.Add_Click({ Set-Mode 'series' })
$lstCat.Add_SelectedIndexChanged({ Fill-Channels })
$txtSearch.Add_TextChanged({ Fill-Channels })
$lstChan.Add_DoubleClick({ Play-Selected })
$lstChan.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { Play-Selected } })
$txtPass.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { Connect-Panel } })

# ---- Baslangic ----
# Uzaktan (update.json) sunucu adresi geldiyse onu kullan
if ($Script:RemoteServer) { $Cfg.server = $Script:RemoteServer }
$txtServer.Text = if ($Cfg.server) { $Cfg.server } else { 'http://nexa4k.space:8080' }
$txtUser.Text   = [string]$Cfg.username
$txtPass.Text   = [string]$Cfg.password
$chkRemember.Checked = [bool]$Cfg.remember
$cmbFormat.Text = if ($Cfg.format) { $Cfg.format } else { 'ts' }
Set-Mode 'live'

$form.Add_Shown({
    try { $split.Panel1MinSize=120; $split.Panel2MinSize=200; if ($split.Width -gt 460) { $split.SplitterDistance=270 } } catch {}
    $txtServer.Focus() | Out-Null
})

[void]$form.ShowDialog()

