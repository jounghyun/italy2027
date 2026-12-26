# 로컬 확인용 서버: http://localhost:8765/ = 레포의 index.html, http://localhost:8765/_src/out/trip.html = 드라이브의 미리보기
param([int]$Port = 8765, [string]$DrivePath)
. (Join-Path $PSScriptRoot "drive.ps1")
$repoRoot = Split-Path -Parent $PSScriptRoot
$outRoot = Join-Path (Get-TripFolder $DrivePath) "_src\out"   # 드라이브에서는 빌드 결과만 보여 줌 (예약 자료는 안 보여 줌)
$l = New-Object System.Net.HttpListener
$l.Prefixes.Add("http://localhost:$Port/")
$l.Start()
Write-Output "serving $repoRoot on http://localhost:$Port/"
$types = @{ '.html'='text/html; charset=utf-8'; '.js'='text/javascript'; '.css'='text/css'; '.json'='application/json'; '.kml'='application/vnd.google-earth.kml+xml'; '.png'='image/png' }
while ($l.IsListening) {
  $c = $l.GetContext()
  try {
    $path = [Uri]::UnescapeDataString($c.Request.Url.AbsolutePath.TrimStart('/'))
    if ($path -eq '') { $path = 'index.html' }
    $root = $repoRoot
    if ($path -like "_src/out/*") { $root = $outRoot; $path = $path.Substring(9) }
    $f = [System.IO.Path]::GetFullPath((Join-Path $root $path))
    if (-not $f.StartsWith("$root\") -or -not (Test-Path $f -PathType Leaf)) { $c.Response.StatusCode = 404; $c.Response.Close(); continue }
    $b = [System.IO.File]::ReadAllBytes($f)
    $ext = [System.IO.Path]::GetExtension($f).ToLower()
    $c.Response.ContentType = $(if ($types[$ext]) { $types[$ext] } else { 'application/octet-stream' })
    $c.Response.Headers.Add('Cache-Control', 'no-store')
    $c.Response.OutputStream.Write($b, 0, $b.Length)
    $c.Response.Close()
  } catch { try { $c.Response.StatusCode = 500; $c.Response.Close() } catch {} }
}
