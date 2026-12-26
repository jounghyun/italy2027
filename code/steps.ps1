# 날짜별 걸음수 추정 (사이트 빌드와 무관 · 결과만 출력)
#  1) 장소와 장소 사이 도보 구간: OpenStreetMap 보행 경로 거리 (routes.json 캐시 공유)
#  2) 지하철·버스·택시 구간: 설명의 "도보 N분"(첫 번째 방법만) × 75m, 없으면 기본값
#  3) 관광지·역·공항 안에서 걷는 거리: 드라이브의 steps.json 추정표
param([double]$StepsPerKm = 1350, [switch]$Detail, [string]$DrivePath)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot "drive.ps1")
$src = Join-Path (Get-TripFolder $DrivePath) "_src"
$utf8 = New-Object System.Text.UTF8Encoding $false
function ReadText($p) { [IO.File]::ReadAllText($p, $utf8) }
$days = ReadText (Join-Path $src 'days.json') | ConvertFrom-Json
$P = (ReadText (Join-Path $src 'data.json') | ConvertFrom-Json).places
$routeFile = Join-Path $src 'routes.json'
$routes = [ordered]@{}
if (Test-Path $routeFile) { (ReadText $routeFile | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $routes[$_.Name] = $_.Value } }
$script:changed = $false
$inv = [Globalization.CultureInfo]::InvariantCulture
$wd = '일','월','화','수','목','금','토'

function Hav($a, $b) { $r = [math]::PI / 180; $x = [math]::Pow([math]::Sin(($b.lat - $a.lat) * $r / 2), 2) + [math]::Cos($a.lat * $r) * [math]::Cos($b.lat * $r) * [math]::Pow([math]::Sin(($b.lng - $a.lng) * $r / 2), 2); 12742000 * [math]::Asin([math]::Sqrt($x)) }
function FootMeters($a, $b) {
  $from = [string]::Format($inv, '{0:F6},{1:F6}', $a.lng, $a.lat); $to = [string]::Format($inv, '{0:F6},{1:F6}', $b.lng, $b.lat)
  $key = "foot|$from|$to"
  if (-not $routes.Contains($key)) {
    $url = "https://routing.openstreetmap.de/routed-foot/route/v1/driving/$from;$($to)?overview=full&geometries=geojson"
    try {
      $r = Invoke-RestMethod -Uri $url -UserAgent 'trip-site-builder/1.0' -TimeoutSec 30
      Start-Sleep -Milliseconds 1100
      $line = ($r.routes[0].geometry.coordinates | ForEach-Object { [string]::Format($inv, '{0:F6},{1:F6},0', $_[0], $_[1]) }) -join ' '
      $routes[$key] = [pscustomobject]@{ d = [math]::Round($r.routes[0].distance); c = "$from,0 $line $to,0" }
      $script:changed = $true
    } catch { Write-Warning "경로 못 받음 ($($a.n) → $($b.n)), 직선×1.3으로 계산"; return [math]::Round((Hav $a $b) * 1.3) }
  }
  [double]$routes[$key].d
}

# 관광지·역·공항 안에서 걷는 거리 (m, 추정)
$inside = @{}
(ReadText (Join-Path $src 'steps.json') | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $inside[$_.Name] = $_.Value }
$accessDefault = @{ metro = 400; bus = 300; taxi = 50; boat = 150; train = 0; flight = 0 }

function DayPoints($d) {
  $pts = New-Object System.Collections.ArrayList
  $add = { param($key, $it, $how, $isTo)
    if (-not $key -or -not $P.$key) { return }
    if ($pts.Count -gt 0 -and $pts[$pts.Count - 1].key -eq $key) { return }
    [void]$pts.Add([pscustomobject]@{ key = $key; it = $it; how = $how; isTo = $isTo }) }
  $first = $d.items | Where-Object { $_.p } | Select-Object -First 1
  if ($d.start -and (-not $first -or $first.p -ne $d.start)) { & $add $d.start $null $null $false }
  foreach ($it in $d.items) {
    $how = if ($it.go) { $it.go.m } else { 'walk' }
    $key = if ($it.p) { $it.p } elseif ($it.alt) { $it.alt[0] } else { $null }   # 후보(택1)는 첫 번째 후보 위치로 계산
    & $add $key $it $how $false
    foreach ($k in @($it.ps)) { if ($k) { & $add $k $it 'walk' $false } }
    if ($it.to) { & $add $it.to $it $(if ($it.k -eq 'tour') { 'walk' } else { $it.k }) $true }
  }
  # 저녁 먹고 끝나는 날은 숙소까지 걸어 돌아가는 길도 셈
  if ($d.hotel -and $pts.Count -gt 0 -and $pts[$pts.Count - 1].key -ne $d.hotel) { & $add $d.hotel $null 'walk' $false }
  ,$pts
}

$rows = @()
foreach ($d in $days) {
  $pts = DayPoints $d
  $leg = 0.0; $acc = 0.0; $ins = 0.0; $notes = @()
  for ($i = 1; $i -lt $pts.Count; $i++) {
    $a = $P.($pts[$i - 1].key); $b = $P.($pts[$i].key); $how = $pts[$i].how
    if (-not $how -or $how -eq 'tour') { $how = 'walk' }
    if ($how -eq 'walk') { $m = FootMeters $a $b; $leg += $m; $notes += [pscustomobject]@{ m = $m; t = "도보 $($a.n) → $($b.n)" } }
    elseif (-not $pts[$i].isTo) {
      $txt = if ($pts[$i].it.go) { ($pts[$i].it.go.d -split '또는')[0] } else { '' }
      $mins = [regex]::Matches($txt, '도보\s*(?:약\s*)?(\d+)(?:~(\d+))?분') | ForEach-Object { if ($_.Groups[2].Success) { ([int]$_.Groups[1].Value + [int]$_.Groups[2].Value) / 2 } else { [int]$_.Groups[1].Value } }
      $m = if ($mins) { ($mins | Measure-Object -Sum).Sum * 75 } else { $accessDefault[$how] }
      if ($m) { $acc += $m; $notes += [pscustomobject]@{ m = $m; t = "$how 타러·내려서 걷기 ($($b.n))" } }
    }
  }
  $seen = @{}
  foreach ($pt in $pts) {
    if ($pt.isTo -and $pt.how -eq 'flight' -and $pt.it.arr -match '^\d+/\d+') { continue }   # 다음 날 도착하는 공항은 도착하는 날에 셈
    $k = $pt.key; $title = if ($pt.it) { $pt.it.title } else { '' }
    if ($seen[$k]) { if ($title -match '일몰|야경|외관') { $ins += 300 } ; continue }
    $seen[$k] = $true
    if ($inside.ContainsKey($k)) { $ins += $inside[$k]; $notes += [pscustomobject]@{ m = $inside[$k]; t = "안에서 걷기: $($P.$k.n)" } }
  }
  $tot = $leg + $acc + $ins
  $dt = [datetime]::ParseExact($d.date, 'yyyy-MM-dd', $null)
  $rows += [pscustomobject]@{
    날짜 = '{0}/{1}({2})' -f $dt.Month, $dt.Day, $wd[[int]$dt.DayOfWeek]; 일정 = $d.title
    도보구간km = [math]::Round($leg / 1000, 1); 역정류장km = [math]::Round($acc / 1000, 1); 관광지안km = [math]::Round($ins / 1000, 1)
    합계km = [math]::Round($tot / 1000, 1); 걸음수 = [int]([math]::Round($tot / 1000 * $StepsPerKm / 100) * 100)
  }
  if ($Detail) { "== $($d.date) $($d.title)"; $notes | Sort-Object m -Descending | Select-Object -First 6 | ForEach-Object { '   {0,5}m  {1}' -f [math]::Round($_.m), $_.t } }
}
if ($script:changed) { [IO.File]::WriteAllText($routeFile, ($routes | ConvertTo-Json -Depth 4 -Compress), $utf8); Write-Host '(routes.json 에 새 보행 경로 저장)' }
$rows | Format-Table -AutoSize | Out-String -Width 200
