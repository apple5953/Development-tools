# BEAI 儀表板「📍 在 Revit 開啟」— 同事電腦版跳轉服務（2026-11-25）
# 不需要 Python：Windows 內建 PowerShell 5.1 就能跑。只聽本機 127.0.0.1:8791。
# 點儀表板連結 → 這支程式透過 bim-mcp 外掛的本機具名管道，讓「這台電腦」的 Revit 開圖紙、選取、縮放。
# 只做畫面動作（開視圖、選取、縮放），不寫模型、不關任何視窗或文件。
# 需要：Revit 2024 已裝 bim-mcp（BIM MCP 1.0.1）外掛，並開著該棟模型。
$ErrorActionPreference = 'Stop'
$Port = 8791
$Disc = Join-Path $env:USERPROFILE '.horizun\discovery'
$Bldgs = @('地下層', '行政棟', '實驗棟')
Add-Type -AssemblyName System.Web
$Utf8 = New-Object System.Text.UTF8Encoding($false)

function Get-Bridges {
    $pipes = @([System.IO.Directory]::GetFiles('\\.\pipe\') | ForEach-Object { $_.Substring($_.LastIndexOf('\') + 1) })
    $out = @()
    if (-not (Test-Path $Disc)) { return $out }
    foreach ($f in Get-ChildItem -Path $Disc -Filter 'revit-*.json') {
        try { $d = [IO.File]::ReadAllText($f.FullName, $Utf8) | ConvertFrom-Json } catch { continue }
        if ($pipes -contains $d.pipe_name) { $out += [pscustomobject]@{ Pid = $d.pid; Pipe = $d.pipe_name; Token = $d.auth_token } }
    }
    return $out
}

function Invoke-Revit($Bridge, [string]$Command, $Params) {
    $allowed = @('horizun_health', 'horizun_query_model', 'horizun_navigate')
    if ($allowed -notcontains $Command) { throw "不允許的指令 $Command" }
    $pipe = New-Object System.IO.Pipes.NamedPipeClientStream('.', $Bridge.Pipe, [System.IO.Pipes.PipeDirection]::InOut)
    $pipe.Connect(5000)
    try {
        $line = (@{ id = 'jump-' + [guid]::NewGuid().ToString('N'); command = $Command; params = $Params; token = $Bridge.Token } | ConvertTo-Json -Depth 20 -Compress) + "`n"
        $b = $Utf8.GetBytes($line); $pipe.Write($b, 0, $b.Length); $pipe.Flush()
        $ms = New-Object System.IO.MemoryStream; $buf = New-Object byte[] 65536
        while ($true) {
            $n = $pipe.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            $ms.Write($buf, 0, $n)
            if ($buf[$n - 1] -eq 10) { break }
        }
        return ($Utf8.GetString($ms.ToArray()) | ConvertFrom-Json)
    } finally { $pipe.Dispose() }
}

function ErrText($r) { if ($r.error) { if ($r.error.message) { return '失敗：' + $r.error.message } return '失敗：' + ($r.error | Out-String) } return '失敗' }

function Do-Jump($q) {
    $steps = New-Object System.Collections.ArrayList; $ok = $false
    $b = "$($q['b'])".Trim(); $sheet = "$($q['sheet'])".Trim(); $w = "$($q['w'])"
    $sid = 0; [void][int]::TryParse("$($q['sid'])", [ref]$sid)
    $zoom = @([regex]::Matches("$($q['z'])$($q['ids'])", '\d+') | ForEach-Object { [long]$_.Value } | Select-Object -First 50)
    $alt = @([regex]::Matches("$($q['m'])", '\d+') | ForEach-Object { [long]$_.Value } | Select-Object -First 50)
    if ($Bldgs -notcontains $b) { return @($false, @("連結沒有帶棟別（請從儀表板最新版的「📍 在 Revit 開啟」點）")) }
    $key = "_AR$($b)_"; $br = $null; $doc = $null; $seen = @()
    foreach ($x in Get-Bridges) {
        try { $h = (Invoke-Revit $x 'horizun_health' @{}).data; $act = "$($h.active_document.title)" } catch { $seen += "pid $($x.Pid) 沒回應"; continue }
        $seen += "pid $($x.Pid) 作用中：$act"
        if ($act.Contains($key)) { $br = $x; $doc = $act; break }
    }
    if (-not $br) {
        if ($seen.Count -eq 0) { return @($false, @('這台電腦的 Revit 沒有開 bim-mcp 通道：請確認 Revit 2024 開著，而且裝了 BIM MCP 外掛（功能區有「BIM MCP」頁籤）')) }
        return @($false, (@("這台電腦開著的 Revit，作用中文件都不是$($b)模型，請先切到$($b)的視窗再點一次") + $seen))
    }
    [void]$steps.Add("目標 Revit pid $($br.Pid)，作用中文件 $doc")
    if ($sheet) {
        try {
            $r = Invoke-Revit $br 'horizun_query_model' @{ categories = @('OST_Sheets'); include_links = $false; target_document = $doc; max_rows = 5
                parameters = @(@{ name = 'SHEET_NUMBER'; operator = 'equals'; value = $sheet }); return_fields = @('name') }
            $rows = @($r.data.rows); if ($rows.Count -eq 1) { $sid = [long]$rows[0].element_id }
        } catch {}
    }
    if ($sid) {
        $r = Invoke-Revit $br 'horizun_navigate' @{ operation = 'open_view'; view_id = $sid }
        [void]$steps.Add("開圖紙 $sheet（id $sid）：" + $(if ($r.success) { '成功' } else { ErrText $r })); $ok = [bool]$r.success
    } elseif ($sheet) { [void]$steps.Add("找不到圖紙 $sheet") }
    if ($zoom.Count -gt 0 -and ($sid -or $w -ne 'mark')) {
        $r = Invoke-Revit $br 'horizun_navigate' @{ operation = 'select_and_zoom'; element_ids = $zoom }
        $what = $(if ($w -eq 'mark') { 'AI 問題標記紅圈' } else { '問題元件' })
        [void]$steps.Add("選取並縮放到$what：" + $(if ($r.success) { '成功' } else { ErrText $r }))
        $ok = $ok -or [bool]$r.success
        if ($w -eq 'mark' -and $alt.Count -gt 0 -and (-not $r.success -or -not $r.data.elements_resolved)) {
            $r2 = Invoke-Revit $br 'horizun_navigate' @{ operation = 'select_and_zoom'; element_ids = $alt }
            [void]$steps.Add('這台 Revit 找不到紅圈（可能還沒與中央同步），改縮放到問題元件：' + $(if ($r2.success) { '成功' } else { ErrText $r2 }))
            $ok = $ok -or [bool]$r2.success
        }
    } elseif (-not $sid) { [void]$steps.Add('這筆沒有圖紙也沒有元件可定位（全案單），請看儀表板說明') }
    return @($ok, $steps)
}

function Send-Http($stream, [int]$code, [string]$ctype, [string]$body) {
    $bb = $Utf8.GetBytes($body)
    $hd = "HTTP/1.1 $code OK`r`nContent-Type: $ctype`r`nContent-Length: $($bb.Length)`r`nAccess-Control-Allow-Origin: *`r`nConnection: close`r`n`r`n"
    $hb = [Text.Encoding]::ASCII.GetBytes($hd); $stream.Write($hb, 0, $hb.Length); $stream.Write($bb, 0, $bb.Length); $stream.Flush()
}

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
try { $listener.Start() } catch { Write-Host "8791 已被佔用（可能已在執行），結束"; exit 0 }
Write-Host "BEAI Revit 跳轉服務：http://127.0.0.1:$Port （關掉這個視窗就停止）"
while ($true) {
    $c = $listener.AcceptTcpClient()
    try {
        $s = $c.GetStream(); $s.ReadTimeout = 5000
        $rd = New-Object System.IO.StreamReader($s, $Utf8, $false, 8192, $true)
        $first = $rd.ReadLine(); while (($l = $rd.ReadLine()) -ne $null -and $l -ne '') {}
        $path = ($first -split ' ')[1]; $u = [Uri]("http://127.0.0.1$path"); $q = [System.Web.HttpUtility]::ParseQueryString($u.Query)
        if ($u.AbsolutePath -eq '/status') {
            $o = @(Get-Bridges | ForEach-Object { try { @{ pid = $_.Pid; active = (Invoke-Revit $_ 'horizun_health' @{}).data.active_document.title } } catch { @{ pid = $_.Pid; error = "$_" } } })
            Send-Http $s 200 'application/json; charset=utf-8' (ConvertTo-Json @($o) -Compress); continue
        }
        if ($u.AbsolutePath -ne '/jump') { Send-Http $s 404 'text/plain; charset=utf-8' '只有 /jump 與 /status'; continue }
        try { $res = Do-Jump $q } catch { $res = @($false, @("錯誤：$_")) }
        $ok = $res[0]; $st = @($res[1])
        if ($q['fmt'] -eq 'json') { Send-Http $s 200 'application/json; charset=utf-8' (@{ ok = $ok; steps = $st } | ConvertTo-Json -Compress); continue }
        $li = ($st | ForEach-Object { '<li>' + [System.Web.HttpUtility]::HtmlEncode($_) + '</li>' }) -join ''
        $title = $(if ($ok) { '已在 Revit 跳到位置' } else { '沒有跳成' }); $col = $(if ($ok) { '#7CFC9A' } else { '#ff8080' })
        Send-Http $s 200 'text/html; charset=utf-8' "<!doctype html><meta charset=utf-8><title>Revit 跳轉</title><body style=""background:#111;color:#f1f1f1;font:16px 'Microsoft JhengHei',sans-serif;padding:24px""><h3 style=""color:$col"">$title</h3><ul>$li</ul><p style=""color:#bbb"">這個分頁可以關掉；回到 Revit 看位置。</p></body>"
    } catch { } finally { $c.Close() }
}
