# GioDayPro v3 - MAY CHU MANG LAN (PowerShell co san trong Windows 10/11, khong can cai them)
# Phuc vu ung dung cho moi may cung mang: http://<IP-may-tinh>:8686 ; luu du lieu vao thu muc DuLieu canh tep nay.
# Tuy chon (bien moi truong): GDP_PIN, GDP_ORIGINS (vd https://ten.github.io), GDP_HOSTS, GDP_LOCAL_NOPIN=0
param([int]$Port = 8686)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$Base = Split-Path -Parent $MyInvocation.MyCommand.Path
$Data = Join-Path $Base 'DuLieu'; $Blobs = Join-Path $Data 'Anh'; $Bk = Join-Path $Data 'SaoLuu'; $Arch = Join-Path $Data 'LuuTru'
foreach ($d in @($Data, $Blobs, $Bk, $Arch)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null } }
$StateFile = Join-Path $Data 'state.json'; $MetaFile = Join-Path $Data 'meta.json'
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$MaxState = 150MB; $MaxBlob = 40MB; $MaxArch = 300MB; $MaxSmall = 1MB
$ExtraOrigins = @(); if ($env:GDP_ORIGINS) { $ExtraOrigins = @($env:GDP_ORIGINS -split ',' | ForEach-Object { $_.Trim().TrimEnd('/') } | Where-Object { $_ }) }
$LocalNoPin = ($env:GDP_LOCAL_NOPIN -ne '0')
$Static = @{ '/manifest.webmanifest' = 'application/manifest+json'; '/sw.js' = 'text/javascript; charset=utf-8'; '/icons/icon-192.png' = 'image/png'; '/icons/icon-512.png' = 'image/png'; '/icons/icon-maskable-512.png' = 'image/png' }

# BAO MAT: ghep noi bang ma PIN -> moi thiet bi nhan mot khoa rieng (token); chi luu ma bam SHA-256 trong DuLieu\tokens.json
$TokFile = Join-Path $Data 'tokens.json'
$Rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
function Get-RandBytes([int]$n) { $b = New-Object byte[] $n; $Rng.GetBytes($b); return $b }
if ($env:GDP_PIN) { $Pin = $env:GDP_PIN } else { $rb = Get-RandBytes 4; $Pin = '{0:D6}' -f ([BitConverter]::ToUInt32($rb, 0) % 1000000) }
$Fails = @{}; $GFail = @{ N = 0; Start = (Get-Date); Until = [datetime]::MinValue }
function Get-Sha([string]$s) { $h = [Security.Cryptography.SHA256]::Create(); try { return (($h.ComputeHash($Utf8.GetBytes($s)) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $h.Dispose() } }
function Test-Eq([string]$a, [string]$b) { if ($a.Length -ne $b.Length) { return $false }; $r = 0; for ($i = 0; $i -lt $a.Length; $i++) { $r = $r -bor ([int][char]$a[$i] -bxor [int][char]$b[$i]) }; return ($r -eq 0) }
function Save-Tokens($h) { Write-Atomic $TokFile ($Utf8.GetBytes(($h | ConvertTo-Json -Depth 4))) }
function Get-Tokens {
  $h = @{}; $mig = $false
  if (Test-Path $TokFile) { try { $o = [IO.File]::ReadAllText($TokFile, $Utf8) | ConvertFrom-Json; foreach ($p in $o.PSObject.Properties) { if ($p.Name -match '^[0-9a-f]{64}\z') { $h[$p.Name] = $p.Value } else { $h[(Get-Sha $p.Name)] = $p.Value; $mig = $true } } } catch {} }
  if ($mig) { Save-Tokens $h }
  return $h }
function New-Token { return ([Convert]::ToBase64String((Get-RandBytes 32)) -replace '\+', '-' -replace '/', '_' -replace '=', '') }

function Get-Rev { if (Test-Path $MetaFile) { try { return [int](([IO.File]::ReadAllText($MetaFile, $Utf8) | ConvertFrom-Json).rev) } catch { return 0 } } return 0 }
function Get-Ips { $r = @(); foreach ($a in [Net.Dns]::GetHostAddresses([Net.Dns]::GetHostName())) { if ($a.AddressFamily -eq 'InterNetwork' -and -not $a.ToString().StartsWith('127.')) { $r += $a.ToString() } }
  try { $s = New-Object Net.Sockets.Socket([Net.Sockets.AddressFamily]::InterNetwork, [Net.Sockets.SocketType]::Dgram, [Net.Sockets.ProtocolType]::Udp); $s.Connect('10.255.255.255', 1); $ip = $s.LocalEndPoint.Address.ToString(); $s.Close(); if ($r -notcontains $ip -and -not $ip.StartsWith('127.')) { $r = @($ip) + $r } } catch {}
  return $r }
function Get-Hosts { $h = @('localhost', '127.0.0.1', '[::1]', [Net.Dns]::GetHostName().ToLower(), ([Net.Dns]::GetHostName().ToLower() + '.local')) + @(Get-Ips)
  if ($env:GDP_HOSTS) { $h += @($env:GDP_HOSTS -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ }) }
  return $h }
$script:Hosts = Get-Hosts; $script:HostsAt = Get-Date
function Write-Atomic([string]$path, [byte[]]$bytes) { $tmp = $path + '.tmp'; [IO.File]::WriteAllBytes($tmp, $bytes); [IO.File]::Copy($tmp, $path, $true); [IO.File]::Delete($tmp) }
function Backup-State { if (-not (Test-Path $StateFile)) { return }; $dst = Join-Path $Bk ('state_' + (Get-Date -Format 'yyyyMMdd_HHmm') + '.json'); if (-not (Test-Path $dst)) { Copy-Item $StateFile $dst }
  $all = @(Get-ChildItem $Bk -Filter 'state_*.json' | Sort-Object Name); if ($all.Count -gt 90) { $all[0..($all.Count - 91)] | Remove-Item } }
function Find-App { foreach ($n in @('index.html', 'GioDayPro_QuanLyGiangDay.html')) { $p = Join-Path $Base $n; if (Test-Path $p) { return (Get-Item $p) } }; return (Get-ChildItem $Base -Filter '*GioDayPro*.html' | Select-Object -First 1) }

$script:Origin = $null; $script:Cors = $false; $script:Pna = $false
function Send($stream, [int]$code, [byte[]]$body, [string]$ctype, [bool]$html = $false) {
  if ($null -eq $body) { $body = [byte[]]@() }
  $txt = @{200 = 'OK'; 204 = 'No Content'; 400 = 'Bad Request'; 401 = 'Unauthorized'; 403 = 'Forbidden'; 404 = 'Not Found'; 409 = 'Conflict'; 413 = 'Payload Too Large'; 421 = 'Misdirected Request'; 429 = 'Too Many Requests'; 500 = 'Error' }[$code]
  $h = "HTTP/1.1 $code $txt`r`nContent-Type: $ctype`r`nContent-Length: $($body.Length)`r`n"
  if ($script:Cors) { $h += "Access-Control-Allow-Origin: $($script:Origin)`r`nVary: Origin`r`nAccess-Control-Allow-Methods: GET,PUT,POST,OPTIONS`r`nAccess-Control-Allow-Headers: Content-Type, X-GDP-Token`r`nAccess-Control-Max-Age: 600`r`n"; if ($script:Pna) { $h += "Access-Control-Allow-Private-Network: true`r`n" } }
  $csp = if ($html) { "frame-ancestors 'none'; base-uri 'none'; object-src 'none'" } else { "default-src 'none'; frame-ancestors 'none'" }
  $h += "X-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`nX-Frame-Options: DENY`r`nContent-Security-Policy: $csp`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
  $hb = [Text.Encoding]::ASCII.GetBytes($h); $stream.Write($hb, 0, $hb.Length); if ($body.Length) { $stream.Write($body, 0, $body.Length) }; $stream.Flush()
}
function SendText($stream, [int]$code, [string]$s, [string]$ctype = 'application/json; charset=utf-8') { Send $stream $code ($Utf8.GetBytes($s)) $ctype }

$listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Any, $Port)
$listener.Start()
[void](Get-Tokens)
Write-Host ('=' * 64); Write-Host '  GIODAY PRO v3 - MAY CHU MANG LAN  (dong cua so nay de dung)'; Write-Host ('=' * 64)
Write-Host "  Du lieu luu tai: $Data"; Write-Host "  Tren may nay mo:  http://localhost:$Port"
foreach ($ip in Get-Ips) { Write-Host "  Dien thoai/may khac cung wifi mo:  http://${ip}:$Port" -ForegroundColor Green }
if ($ExtraOrigins.Count) { Write-Host ('  Cho phep trang online: ' + ($ExtraOrigins -join ', ')) }
Write-Host ('-' * 64); Write-Host "  MA PIN GHEP NOI THIET BI:  $Pin   (nhap 1 lan tren moi dien thoai/may khac)" -ForegroundColor Yellow
Write-Host ("  Thiet bi da ghep noi: " + (Get-Tokens).Count + "  (xoa DuLieu\tokens.json de thu hoi tat ca)")
Write-Host '  Luu y: mang LAN dung http - hay bat "Mat khau bao ve du lieu" trong ung dung.'
Write-Host ('=' * 64)
$safe = '^[A-Za-z0-9_\-][A-Za-z0-9_.\-]{0,127}\z'
while ($true) {
  $client = $listener.AcceptTcpClient()
  try {
    $client.ReceiveTimeout = 30000; $client.SendTimeout = 30000; $stream = $client.GetStream()
    # doc phan dau (header) den \r\n\r\n (toi da 64 KB)
    $buf = New-Object byte[] 65536; $ms = New-Object IO.MemoryStream; $hdrEnd = -1
    while ($hdrEnd -lt 0 -and $ms.Length -lt 65536) {
      $n = $stream.Read($buf, 0, $buf.Length); if ($n -le 0) { break }
      $ms.Write($buf, 0, $n); $arr = $ms.ToArray()
      for ($i = [Math]::Max(0, $arr.Length - $n - 3); $i -le $arr.Length - 4; $i++) { if ($arr[$i] -eq 13 -and $arr[$i + 1] -eq 10 -and $arr[$i + 2] -eq 13 -and $arr[$i + 3] -eq 10) { $hdrEnd = $i; break } }
    }
    if ($hdrEnd -lt 0) { $client.Close(); continue }
    $all = $ms.ToArray(); $head = [Text.Encoding]::ASCII.GetString($all, 0, $hdrEnd)
    $lines = $head -split "`r`n"; $parts = $lines[0] -split ' '; $method = $parts[0]; $path = [Uri]::UnescapeDataString(($parts[1] -split '\?')[0])
    $len = 0; $script:Origin = $null; $hasOrigin = $false; $tok = ''; $hostHdr = ''; $script:Cors = $false; $script:Pna = $false
    foreach ($l in $lines) {
      if ($l -match '^Content-Length:\s*(\d{1,12})\s*$') { $len = [int64]$Matches[1] }
      elseif ($l -match '^Origin:\s*(.+)$') { $script:Origin = $Matches[1].Trim(); $hasOrigin = $true }
      elseif ($l -match '^X-GDP-Token:\s*(.{1,200})$') { $tok = $Matches[1].Trim() }
      elseif ($l -match '^Host:\s*(.+)$') { $hostHdr = $Matches[1].Trim().ToLower() }
      elseif ($l -match '^Access-Control-Request-Private-Network:') { $script:Pna = $true }
    }
    $rip = $client.Client.RemoteEndPoint.Address
    # 1) Host phai la dia chi cua chinh may chu (chong DNS rebinding)
    $hname = if ($hostHdr.EndsWith(']')) { $hostHdr } else { ($hostHdr -replace ':\d+$', '') }
    if (((Get-Date) - $script:HostsAt).TotalSeconds -gt 30 -and $script:Hosts -notcontains $hname) { $script:Hosts = Get-Hosts; $script:HostsAt = Get-Date }
    $hostOk = $hostHdr -and ($script:Hosts -contains $hname)
    # 2) Origin: cung nguon / tep (null) / trang online duoc phep
    $sameOrigin = $hasOrigin -and ($script:Origin.ToLower() -eq ('http://' + $hostHdr))
    $originOk = (-not $hasOrigin) -or $sameOrigin -or ($script:Origin -eq 'null') -or ($ExtraOrigins -contains $script:Origin.TrimEnd('/'))
    $script:Cors = $hasOrigin -and $originOk -and -not $sameOrigin
    $isLocal = $LocalNoPin -and [Net.IPAddress]::IsLoopback($rip) -and (@("localhost:$Port", "127.0.0.1:$Port", "[::1]:$Port") -contains $hostHdr) -and ((-not $hasOrigin) -or $sameOrigin)
    $authed = $isLocal -or ($tok -and (Get-Tokens).ContainsKey((Get-Sha $tok)))
    $isApi = $path.StartsWith('/api/') -and $path -ne '/api/ping' -and $path -ne '/api/pair'
    Write-Host ("{0}  {1}  {2} {3}" -f (Get-Date -Format 'HH:mm:ss'), $rip, $method, $path)
    if (-not $hostOk) { SendText $stream 421 '{"error":"host"}'; Write-Host "  ! Tu choi Host la: $hostHdr" -ForegroundColor Red; continue }
    if (-not $originOk) { SendText $stream 403 '{"error":"origin"}'; continue }
    if ($method -eq 'OPTIONS') { Send $stream 204 $null 'text/plain'; continue }
    if ($isApi -and -not $authed) { SendText $stream 401 '{"error":"auth"}'; continue }
    # 3) Gioi han kich thuoc truoc khi doc than yeu cau
    $limit = $MaxSmall; if ($path -eq '/api/state') { $limit = $MaxState } elseif ($path -eq '/api/gc') { $limit = $MaxState } elseif ($path.StartsWith('/api/blob/')) { $limit = $MaxBlob } elseif ($path.StartsWith('/api/archive/')) { $limit = $MaxArch }
    if ($len -gt $limit) { SendText $stream 413 '{"error":"too_large"}'; continue }
    $body = New-Object IO.MemoryStream; $have = $all.Length - ($hdrEnd + 4); if ($have -gt 0) { $body.Write($all, $hdrEnd + 4, [Math]::Min($have, $len)) }
    while ($body.Length -lt $len) { $n = $stream.Read($buf, 0, [int][Math]::Min($buf.Length, $len - $body.Length)); if ($n -le 0) { break }; $body.Write($buf, 0, $n) }
    $bytes = $body.ToArray()

    if ($method -eq 'POST' -and $path -eq '/api/pair') {
      $ipk = $rip.ToString(); $f = $Fails[$ipk]; $now = Get-Date
      if ($GFail.Until -gt $now -or ($f -and $f.Until -gt $now)) { SendText $stream 429 '{"error":"Nhap sai nhieu lan - thu lai sau"}' }
      else {
        $j = $null; try { $j = $Utf8.GetString($bytes) | ConvertFrom-Json } catch {}
        if (-not $j -or -not (Test-Eq ([string]$j.pin).Trim() $Pin)) {
          if (-not $f) { $f = @{ N = 0; Until = [datetime]::MinValue } }; $f.N++; if ($f.N -ge 5) { $f = @{ N = 0; Until = $now.AddMinutes(5) } }; $Fails[$ipk] = $f
          if (($now - $GFail.Start).TotalMinutes -gt 10) { $GFail.N = 0; $GFail.Start = $now }; $GFail.N++
          if ($GFail.N -ge 20) { $GFail.N = 0; $GFail.Until = $now.AddMinutes(10); Write-Host '  ! Qua nhieu lan nhap sai PIN - tam khoa ghep noi 10 phut' -ForegroundColor Red }
          Start-Sleep -Milliseconds 500
          SendText $stream 403 '{"error":"Ma PIN khong dung"}'
        } else {
          $Fails.Remove($ipk); $t = Get-Tokens; $nt = New-Token; $nm = ([string]$j.name) -replace '[\x00-\x1f<>]', ''; if ($nm.Length -gt 60) { $nm = $nm.Substring(0, 60) }
          $t[(Get-Sha $nt)] = @{ name = $nm; ip = $ipk; created = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') }
          Save-Tokens $t
          Write-Host "  Da ghep noi thiet bi: $nm ($ipk)" -ForegroundColor Green
          SendText $stream 200 ('{"token":"' + $nt + '"}')
        }
      }
    }
    elseif ($method -eq 'GET' -and ($path -eq '/' -or $path -eq '/index.html')) {
      $f = Find-App; if ($f) { Send $stream 200 ([IO.File]::ReadAllBytes($f.FullName)) 'text/html; charset=utf-8' $true } else { SendText $stream 404 'Thieu tep index.html canh may chu' 'text/plain; charset=utf-8' }
    }
    elseif ($method -eq 'GET' -and $Static.ContainsKey($path)) {
      $fp = Join-Path $Base ($path.TrimStart('/') -replace '/', '\'); if (Test-Path $fp -PathType Leaf) { Send $stream 200 ([IO.File]::ReadAllBytes($fp)) $Static[$path] } else { SendText $stream 404 '{}' }
    }
    elseif ($method -eq 'GET' -and $path -eq '/api/ping') {
      $urls = @(); if ($authed) { $urls = @(Get-Ips | ForEach-Object { "http://${_}:$Port" }) }
      $obj = @{ app = 'GioDayPro'; v = 3; time = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0; host = $(if ($authed) { [Net.Dns]::GetHostName() } else { $null }); auth = $true; authed = [bool]$authed; urls = $urls; rev = $(if ($authed) { (Get-Rev) } else { $null }) }
      SendText $stream 200 ($obj | ConvertTo-Json -Compress)
    }
    elseif ($method -eq 'GET' -and $path -eq '/api/state') {
      $st = 'null'; if (Test-Path $StateFile) { $st = [IO.File]::ReadAllText($StateFile, $Utf8) }
      SendText $stream 200 ('{"rev":' + (Get-Rev) + ',"state":' + $st + '}')
    }
    elseif ($method -eq 'GET' -and $path -eq '/api/blobs') {
      $ids = @(Get-ChildItem $Blobs -Filter '*.txt' -File | ForEach-Object { '"' + $_.BaseName + '"' })
      SendText $stream 200 ('[' + ($ids -join ',') + ']')
    }
    elseif ($method -eq 'GET' -and $path.StartsWith('/api/blob/')) {
      $k = $path.Substring(10)
      if ($k -cnotmatch $safe) { SendText $stream 400 '{}' } else { $fp = Join-Path $Blobs ($k + '.txt'); if (Test-Path $fp -PathType Leaf) { Send $stream 200 ([IO.File]::ReadAllBytes($fp)) 'text/plain; charset=utf-8' } else { SendText $stream 404 '{}' } }
    }
    elseif ($method -eq 'POST' -and $path -eq '/api/gc') {
      $j = $null; try { $j = $Utf8.GetString($bytes) | ConvertFrom-Json } catch {}
      $keep = @{}; if ($j -and $j.keep) { foreach ($x in $j.keep) { $keep[[string]$x] = 1 } }
      $n = 0
      if ($keep.Count -gt 0) {
        $rac = Join-Path $Blobs '_Rac'; if (-not (Test-Path $rac)) { New-Item -ItemType Directory -Path $rac | Out-Null }
        $lim = (Get-Date).AddDays(-7)
        foreach ($f in @(Get-ChildItem $Blobs -Filter '*.txt' -File)) { if (-not $keep.ContainsKey($f.BaseName) -and $f.LastWriteTime -lt $lim) { Move-Item $f.FullName (Join-Path $rac $f.Name) -Force; $n++ } }
      }
      SendText $stream 200 ('{"moved":' + $n + '}')
    }
    elseif (($method -eq 'PUT' -or $method -eq 'POST') -and $path -eq '/api/state') {
      $txt = $Utf8.GetString($bytes)
      # tach baseRev va state ma khong phai phan tich toan bo JSON (nhanh, giu nguyen du lieu)
      $m = [regex]::Match($txt, '^\s*\{\s*"baseRev"\s*:\s*(null|-?\d{1,12})\s*,\s*"state"\s*:\s*')
      $tail = $txt.TrimEnd()
      if (-not $m.Success -or -not $tail.EndsWith('}')) { SendText $stream 400 '{"error":"format"}' }
      else {
        $rev = Get-Rev; $baseRevTxt = $m.Groups[1].Value
        if ($baseRevTxt -ne 'null' -and [int64]$baseRevTxt -ne $rev) { SendText $stream 409 ('{"rev":' + $rev + '}') }
        else {
          $stateJson = $tail.Substring($m.Length); $stateJson = $stateJson.Substring(0, $stateJson.Length - 1).TrimEnd()
          if (-not ($stateJson.StartsWith('{') -or $stateJson -eq 'null')) { SendText $stream 400 '{"error":"format"}' }
          else {
            Backup-State; Write-Atomic $StateFile ($Utf8.GetBytes($stateJson))
            $rev++; Write-Atomic $MetaFile ($Utf8.GetBytes((@{ rev = $rev; updated = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') } | ConvertTo-Json -Compress)))
            SendText $stream 200 ('{"rev":' + $rev + '}')
          }
        }
      }
    }
    elseif (($method -eq 'PUT' -or $method -eq 'POST') -and $path.StartsWith('/api/blob/')) {
      $k = $path.Substring(10); if ($k -cnotmatch $safe) { SendText $stream 400 '{}' } else { Write-Atomic (Join-Path $Blobs ($k + '.txt')) $bytes; SendText $stream 200 '{}' }
    }
    elseif (($method -eq 'PUT' -or $method -eq 'POST') -and $path.StartsWith('/api/archive/')) {
      $k = $path.Substring(13); if ($k -cnotmatch $safe) { SendText $stream 400 '{}' } else { Write-Atomic (Join-Path $Arch ('GioDayPro_' + $k + '.json')) $bytes; SendText $stream 200 '{}' }
    }
    else { SendText $stream 404 '{}' }
  } catch { Write-Host ('Loi: ' + $_.Exception.Message + ' @ ' + $_.InvocationInfo.ScriptLineNumber) -ForegroundColor Red; try { SendText $stream 500 '{}' } catch {} }
  finally { $client.Close() }
}
