# 사용법:  powershell -NoProfile -ExecutionPolicy Bypass -File code\build.ps1 -Password <사이트 비밀번호>
# 결과:   레포의 index.html (암호화된 공개용), 드라이브의 _src\out\trip.html (원본 미리보기), _src\out\kml\*.kml (마이맵용)
param([Parameter(Mandatory=$true)][string]$Password, [string]$DrivePath)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot "drive.ps1")
$code = $PSScriptRoot                                       # 코드 (레포)
$root = Split-Path -Parent $PSScriptRoot                    # index.html 을 만들 레포 폴더
$src  = Join-Path (Get-TripFolder $DrivePath) "_src"        # 일정 자료 (드라이브)
$out  = Join-Path $src 'out'
$kmlDir = Join-Path $out 'kml'
New-Item -ItemType Directory -Force $out, $kmlDir | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
function ReadText($p) { [System.IO.File]::ReadAllText($p, $utf8) }
function WriteText($p, $t) { [System.IO.File]::WriteAllText($p, $t, $utf8) }

# ---------- 1. 원본 HTML 조립 ----------
$baseTxt = ReadText (Join-Path $src 'data.json')
$daysTxt = ReadText (Join-Path $src 'days.json')
$app = ReadText (Join-Path $code 'app.html')
$base = $baseTxt | ConvertFrom-Json
$days = $daysTxt | ConvertFrom-Json
if (-not $app.Contains('/*BASE*/null') -or -not $app.Contains('/*DAYS*/null')) { throw 'app.html placeholder missing' }
$html = $app.Replace('/*BASE*/null', $baseTxt.Trim()).Replace('/*DAYS*/null', $daysTxt.Trim())
WriteText (Join-Path $out 'trip.html') $html
"원본 미리보기: $out\trip.html ($($html.Length) chars)"

# ---------- 2. AES-256-GCM 암호화 (PBKDF2-SHA256 600000회) ----------
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class GcmBox {
  [DllImport("bcrypt.dll", CharSet=CharSet.Unicode)] static extern int BCryptOpenAlgorithmProvider(out IntPtr h, string alg, string impl, int flags);
  [DllImport("bcrypt.dll", CharSet=CharSet.Unicode)] static extern int BCryptSetProperty(IntPtr h, string prop, byte[] input, int len, int flags);
  [DllImport("bcrypt.dll")] static extern int BCryptGenerateSymmetricKey(IntPtr alg, out IntPtr key, IntPtr obj, int objLen, byte[] secret, int secretLen, int flags);
  [DllImport("bcrypt.dll")] static extern int BCryptEncrypt(IntPtr key, byte[] input, int inLen, ref AUTH info, IntPtr iv, int ivLen, byte[] output, int outLen, out int result, int flags);
  [DllImport("bcrypt.dll")] static extern int BCryptDestroyKey(IntPtr k);
  [DllImport("bcrypt.dll")] static extern int BCryptCloseAlgorithmProvider(IntPtr h, int f);
  [StructLayout(LayoutKind.Sequential)] struct AUTH {
    public int cbSize; public int dwInfoVersion; public IntPtr pbNonce; public int cbNonce; public IntPtr pbAuthData; public int cbAuthData;
    public IntPtr pbTag; public int cbTag; public IntPtr pbMacContext; public int cbMacContext; public int cbAAD; public long cbData; public int dwFlags; }
  static void Ok(int s, string w){ if (s != 0) throw new Exception(w + " failed: 0x" + s.ToString("X8")); }
  public static byte[] Encrypt(byte[] key, byte[] nonce, byte[] plain){
    IntPtr alg, hk; Ok(BCryptOpenAlgorithmProvider(out alg, "AES", null, 0), "open");
    try {
      byte[] mode = System.Text.Encoding.Unicode.GetBytes("ChainingModeGCM\0");
      Ok(BCryptSetProperty(alg, "ChainingMode", mode, mode.Length, 0), "mode");
      Ok(BCryptGenerateSymmetricKey(alg, out hk, IntPtr.Zero, 0, key, key.Length, 0), "key");
      byte[] tag = new byte[16]; byte[] ct = new byte[plain.Length];
      GCHandle hn = GCHandle.Alloc(nonce, GCHandleType.Pinned), ht = GCHandle.Alloc(tag, GCHandleType.Pinned);
      try {
        AUTH a = new AUTH(); a.cbSize = Marshal.SizeOf(typeof(AUTH)); a.dwInfoVersion = 1;
        a.pbNonce = hn.AddrOfPinnedObject(); a.cbNonce = nonce.Length; a.pbTag = ht.AddrOfPinnedObject(); a.cbTag = 16;
        int got; Ok(BCryptEncrypt(hk, plain, plain.Length, ref a, IntPtr.Zero, 0, ct, ct.Length, out got, 0), "encrypt");
      } finally { hn.Free(); ht.Free(); BCryptDestroyKey(hk); }
      byte[] res = new byte[ct.Length + 16]; Buffer.BlockCopy(ct, 0, res, 0, ct.Length); Buffer.BlockCopy(tag, 0, res, ct.Length, 16);
      return res;
    } finally { BCryptCloseAlgorithmProvider(alg, 0); }
  }
}
'@
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$salt = New-Object byte[] 16; $rng.GetBytes($salt)
$iv = New-Object byte[] 12; $rng.GetBytes($iv)
$kdf = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $salt, 600000, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
$key = $kdf.GetBytes(32)
$enc = [GcmBox]::Encrypt($key, $iv, $utf8.GetBytes($html))
$wrapper = ReadText (Join-Path $code 'wrapper.html')
$index = $wrapper.Replace('__S__', [Convert]::ToBase64String($salt)).Replace('__I__', [Convert]::ToBase64String($iv)).Replace('__C__', [Convert]::ToBase64String($enc))
WriteText (Join-Path $root 'index.html') $index
"암호화 완료: index.html ($($index.Length) chars)"

# ---------- 3. 마이맵용 KML (날짜별 1개 + 전체 1개) ----------
$P = $base.places
function Pl($k) { if ($k) { $P.$k } else { $null } }
$catName = @{ flight='항공'; train='기차'; tour='가이드 투어'; visit='관광지'; meal='식사·카페'; hotel='호텔'; move='이동·공항' }
$catColor = @{ flight='ffc27119'; train='ff0c59e8'; tour='ff449e2f'; visit='ffe84870'; meal='ff6c33d6'; hotel='ff99850c'; move='ff968e86' }
$modeName = @{ walk='도보'; metro='지하철'; bus='버스'; taxi='택시'; train='기차'; boat='수상버스'; flight='비행기' }
$lineColor = @{ flight='ffc27119'; train='ff0c59e8'; walk='ff555555'; metro='ff9c36b5'; bus='ff2f9e44'; taxi='ff00b4fa'; boat='ffb08f00' }
$wd = '일','월','화','수','목','금','토'
function DLabel($date) { $d = [datetime]::ParseExact($date, 'yyyy-MM-dd', $null); '{0}/{1:00}({2})' -f $d.Month, $d.Day, $wd[[int]$d.DayOfWeek] }
function X($s) { [System.Security.SecurityElement]::Escape([string]$s) }

$num = '①','②','③','④','⑤','⑥'
function DayPoints($d) {
  $pts = New-Object System.Collections.ArrayList
  $add = {
    param($key, $it, $kind, $label, $how, $alt)
    if (-not $key -or -not $P.$key) { return }
    if ($pts.Count -gt 0 -and $pts[$pts.Count-1].key -eq $key) { return }
    [void]$pts.Add([pscustomobject]@{ key=$key; it=$it; k=$kind; label=$label; how=$how; alt=$alt })
  }
  $first = $d.items | Where-Object { $_.p } | Select-Object -First 1
  if ($d.start -and (-not $first -or $first.p -ne $d.start)) { & $add $d.start $null 'hotel' ('출발: ' + $P.($d.start).n) $null }
  foreach ($it in $d.items) {
    $how = if ($it.go) { $it.go.m } else { 'walk' }
    & $add $it.p $it $it.k $it.title $how
    foreach ($k in @($it.ps)) { if ($k) { & $add $k $it $it.k $P.$k.n 'walk' } }
    # 택1 후보: 모두 표시하되 번호는 사이트와 같게, 선은 ①번으로만 이어요 (아래 DayFolder)
    $ai = 0
    foreach ($k in @($it.alt)) { if ($k -and $P.$k) { & $add $k $it $it.k ('택1 ' + $num[$ai] + ' ' + $P.$k.n) $how $ai; $ai++ } }
    if ($it.to) { & $add $it.to $it $it.k ('도착: ' + $P.($it.to).n) $it.k }
  }
  return ,$pts
}

$styles = ''
foreach ($k in $catColor.Keys) {
  $styles += "<Style id=`"c-$k`"><IconStyle><color>$($catColor[$k])</color><scale>1</scale><Icon><href>https://www.gstatic.com/mapspro/images/stock/503-wht-blank_maps.png</href></Icon></IconStyle><LabelStyle><scale>0</scale></LabelStyle></Style>`n"
}
foreach ($k in $lineColor.Keys) {
  $w = if ($k -eq 'walk') { 3 } else { 4 }
  $styles += "<Style id=`"l-$k`"><LineStyle><color>$($lineColor[$k])</color><width>$w</width></LineStyle></Style>`n"
}

# 도보·택시·버스 구간은 실제 길을 따라 그려요 (OpenStreetMap 길찾기, 결과는 routes.json 에 저장해 다시 받지 않아요)
# 지하철·기차·비행기·수상버스는 직선 그대로예요
$routeFile = Join-Path $src 'routes.json'
$routes = @{}
if (Test-Path $routeFile) { (ReadText $routeFile | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $routes[$_.Name] = $_.Value } }
$script:routesChanged = $false
function RouteCoords($a, $b, $how) {
  $prof = if ($how -in 'taxi','bus') { 'car' } elseif ($how -in 'metro','train','flight','boat') { $null } else { 'foot' }
  if (-not $prof) { return $null }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $from = [string]::Format($inv, '{0:F6},{1:F6}', $a.lng, $a.lat); $to = [string]::Format($inv, '{0:F6},{1:F6}', $b.lng, $b.lat)
  $key = "$prof|$from|$to"
  if (-not $routes.ContainsKey($key)) {
    $url = "https://routing.openstreetmap.de/routed-$prof/route/v1/driving/$from;$($to)?overview=full&geometries=geojson"
    try {
      $r = Invoke-RestMethod -Uri $url -UserAgent 'trip-site-builder/1.0' -TimeoutSec 30
      Start-Sleep -Milliseconds 1100
      $line = ($r.routes[0].geometry.coordinates | ForEach-Object { [string]::Format($inv, '{0:F6},{1:F6},0', $_[0], $_[1]) }) -join ' '
      $routes[$key] = [pscustomobject]@{ d = [math]::Round($r.routes[0].distance); c = "$from,0 $line $to,0" }
      $script:routesChanged = $true
      Write-Host "경로: $prof $($a.n) → $($b.n) $([math]::Round($r.routes[0].distance))m"
    } catch { Write-Warning "경로 못 받음 ($($a.n) → $($b.n)): $_"; return $null }
  }
  return $routes[$key].c
}

function DayFolder($d, $n) {
  $pts = DayPoints $d
  $name = '{0:00}. {1} {2}' -f $n, (DLabel $d.date), $d.title
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append("<Folder><name>$(X $name)</name>`n")
  for ($i = 0; $i -lt $pts.Count; $i++) {
    # 주의: PowerShell 변수는 대소문자 구분이 없어서 $p 를 쓰면 장소 목록 $P 를 덮어써요
    $pt = $pts[$i]; $pl = $P.($pt.key); $it = $pt.it
    $time = if ($it) { $it.t + $(if ($it.kst) { ' (한국)' } else { '' }) } else { '' }
    if ($pt.label -like '도착:*') {
      if ($it.arr) { $time = $it.arr } elseif ($it.e) { $time = $it.e + $(if ($it.kst) { ' (한국)' } else { '' }) } else { $time = '' }
    }
    $label = $pt.label
    if (-not $label.Contains($pl.n)) { $label = $label + ' · ' + $pl.n }
    $title = '{0:00}. {1}{2}' -f ($i + 1), $(if ($time) { $time + ' ' } else { '' }), $label
    $desc = @()
    $desc += '분류: ' + $catName[$pt.k]
    $desc += '장소: ' + $pl.n
    if ($pl.tip) { $desc += '팁: ' + $pl.tip }
    if ($it -and $it.rec) { $desc += '지인 추천' }
    if ($it -and $it.note) { $desc += '메모: ' + $it.note }
    if ($it -and $it.go -and $pt.label -notlike '도착:*') { $desc += '가는 법 (' + $modeName[$it.go.m] + '): ' + $it.go.d }
    $desc += '길찾기: https://www.google.com/maps/dir/?api=1&destination=' + [uri]::EscapeDataString([string]$pl.q)
    [void]$sb.Append("<Placemark><name>$(X $title)</name><description>$(X ($desc -join "`n"))</description><styleUrl>#c-$($pt.k)</styleUrl><Point><coordinates>$($pl.lng),$($pl.lat),0</coordinates></Point></Placemark>`n")
  }
  $prev = 0
  for ($i = 1; $i -lt $pts.Count; $i++) {
    if ($pts[$i].alt -gt 0) { continue }   # ②③ 후보는 선 없이 점만
    $a = $P.($pts[$prev].key); $b = $P.($pts[$i].key); $how = $pts[$i].how; $prev = $i
    if (-not $how -or -not $lineColor.ContainsKey($how)) { $how = 'walk' }
    $lname = '{0} {1} → {2}' -f $modeName[$how], $a.n, $b.n
    $ldesc = if ($pts[$i].it -and $pts[$i].it.go -and $pts[$i].label -notlike '도착:*') { $pts[$i].it.go.d } else { '' }
    $coords = RouteCoords $a $b $how
    if (-not $coords) { $coords = "$($a.lng),$($a.lat),0 $($b.lng),$($b.lat),0" }
    [void]$sb.Append("<Placemark><name>$(X $lname)</name><description>$(X $ldesc)</description><styleUrl>#l-$how</styleUrl><LineString><tessellate>1</tessellate><coordinates>$coords</coordinates></LineString></Placemark>`n")
  }
  [void]$sb.Append("</Folder>`n")
  return @{ xml = $sb.ToString(); name = $name; count = $pts.Count }
}

Get-ChildItem $kmlDir -Filter *.kml | Remove-Item -Force
$all = ''
$n = 0
foreach ($d in $days) {
  $n++
  $f = DayFolder $d $n
  $doc = "<?xml version=`"1.0`" encoding=`"UTF-8`"?>`n<kml xmlns=`"http://www.opengis.net/kml/2.2`"><Document><name>$(X $f.name)</name>`n$styles$($f.xml)</Document></kml>`n"
  $file = Join-Path $kmlDir ('{0:00}_{1}.kml' -f $n, $d.date)
  WriteText $file $doc
  $all += $f.xml
  "KML: $file  (장소 $($f.count)곳)"
}
if ($script:routesChanged) { WriteText $routeFile ($routes | ConvertTo-Json -Depth 4 -Compress); "경로 저장: $routeFile ($($routes.Count)개)" }
$allDoc ="<?xml version=`"1.0`" encoding=`"UTF-8`"?>`n<kml xmlns=`"http://www.opengis.net/kml/2.2`"><Document><name>이탈리아 2027 전체 일정</name>`n$styles$all</Document></kml>`n"
WriteText (Join-Path $kmlDir '00_all.kml') $allDoc
"KML: 00_all.kml"
