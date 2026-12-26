# 인쇄용 일정표 만들기 (검토용 · 사이트에는 올리지 않음)
# 결과: 드라이브의 _src\out\일정표.html, _src\out\일정표.pdf
param([string]$DrivePath)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot "drive.ps1")
$src = Join-Path (Get-TripFolder $DrivePath) "_src"
$out = Join-Path $src 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding $false

$days = [IO.File]::ReadAllText((Join-Path $src 'days.json'), $utf8)
$data = [IO.File]::ReadAllText((Join-Path $src 'data.json'), $utf8)
$tpl  = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'print.html'), $utf8)
$html = $tpl.Replace('/*@DATA@*/', "const DAYS=$days;`nconst BASE=$data;")
$htmlPath = Join-Path $out '일정표.html'
[IO.File]::WriteAllText($htmlPath, $html, $utf8)
Write-Host "HTML: $htmlPath"

$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edge) { Write-Host 'Edge/Chrome 없음: HTML을 브라우저에서 열어 Ctrl+P로 인쇄하세요'; exit 0 }
$pdfPath = Join-Path $out '일정표.pdf'
$prof = Join-Path $env:TEMP 'trip-print-profile'
$url = ([Uri]$htmlPath).AbsoluteUri
$edgeArgs = @('--headless=new', '--disable-gpu', '--no-first-run', "`"--user-data-dir=$prof`"", '--no-pdf-header-footer', '--virtual-time-budget=5000', "`"--print-to-pdf=$pdfPath`"", "`"$url`"")
$p = Start-Process -FilePath $edge -ArgumentList $edgeArgs -Wait -PassThru -WindowStyle Hidden
if (Test-Path $pdfPath) { Write-Host "PDF:  $pdfPath ($([math]::Round((Get-Item $pdfPath).Length/1KB)) KB)" } else { Write-Host "PDF 생성 실패 (exit $($p.ExitCode)) · HTML을 열어 Ctrl+P로 인쇄하세요" }
