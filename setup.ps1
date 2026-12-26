# JOUNGHYUN 구글 드라이브의 italy2027 폴더를 찾아 경로를 알려 준다. 자료를 PC로 복사하거나 연결하지 않는다.
# 드라이브가 안 열려 있으면 무엇이 빠졌는지(설치 / 로그인 / 계정) 알려 주고 로그인 창을 띄운다.
# 사용법:  powershell -NoProfile -ExecutionPolicy Bypass -File setup.ps1  [-DrivePath 'G:\내 드라이브\italy2027']
# 종료 코드: 0 준비 끝, 2 앱 설치 필요, 3 로그인 필요, 4 폴더 없음(계정 확인), 5 폴더가 여러 개
param([string]$DrivePath, [string]$AppDir = "$env:ProgramFiles\Google\Drive File Stream")
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch {}
$repo = $PSScriptRoot
$account = 'JOUNGHYUN'

function Test-TripFolder($p) { $p -and (Test-Path -LiteralPath "$p\README.md") -and (Test-Path -LiteralPath "$p\_src\build.ps1") -and (Test-Path -LiteralPath "$p\Data") }

# 1. 열려 있는 구글 드라이브 찾기 (드라이브 문자 또는 사용자 폴더)
$bases = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady } | ForEach-Object { $_.Name.TrimEnd('\') }) + $env:USERPROFILE
$drives = @(foreach ($b in $bases) { foreach ($n in '내 드라이브', 'My Drive') { if (Test-Path -LiteralPath "$b\$n") { "$b\$n" } } })
if (-not $DrivePath) {
  $found = @($drives | ForEach-Object { "$_\italy2027" } | Where-Object { Test-TripFolder $_ })
  if ($found.Count -gt 1) { Write-Host '[폴더가 여러 개] -DrivePath 로 하나를 골라 주세요:'; $found; exit 5 }
  if ($found.Count -eq 1) { $DrivePath = $found[0] }
}

# 2. 없으면 이유를 알려 주고 멈춘다
if (-not (Test-TripFolder $DrivePath)) {
  if ($drives.Count) {
    Write-Host "[폴더 없음] 구글 드라이브는 열려 있는데 italy2027 폴더가 없어요: $($drives -join ', ')"
    Write-Host "  - $account 계정이 맞는지 확인해 주세요. 다른 계정이면 작업 표시줄의 드라이브 아이콘 → 설정 → 계정 추가로 로그인해요."
    Write-Host '  - 방금 로그인했다면 폴더가 나타날 때까지 잠시 기다렸다가 다시 실행해 주세요.'
    exit 4
  }
  $launcher = "$AppDir\launch.bat"
  if (-not (Test-Path -LiteralPath $launcher)) {
    Write-Host "[설치 필요] 이 PC에 '데스크톱용 Google Drive'가 없어요. 설치한 뒤 다시 실행해 주세요."
    Write-Host '  winget install -e --id Google.GoogleDrive   (또는 https://www.google.com/drive/download/)'
    exit 2
  }
  Start-Process -FilePath $launcher -WindowStyle Hidden
  Write-Host "[로그인 필요] 구글 드라이브 로그인 창을 띄웠어요. $account 계정으로 직접 로그인해 주세요."
  Write-Host "  - 창이 안 보이면 작업 표시줄 오른쪽 아래의 드라이브 아이콘을 누르고 '로그인'을 눌러요."
  Write-Host "  - 로그인하고 '내 드라이브'가 보이면 다시 실행해 주세요."
  exit 3
}

# 3. 미리보기 서버 설정: 드라이브의 serve.ps1 을 바로 실행한다 (이 PC 전용, 커밋되지 않음)
$cfg = [ordered]@{ version = '0.0.1'; configurations = @([ordered]@{
  name = 'trip-local'; runtimeExecutable = 'powershell'
  runtimeArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$DrivePath\_src\serve.ps1", '-Repo', $repo); port = 8765 }) }
$null = New-Item -ItemType Directory -Force "$repo\.claude"
[IO.File]::WriteAllText("$repo\.claude\launch.json", ($cfg | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding $false))

Write-Host "[준비 끝] 드라이브 폴더: $DrivePath"
Write-Host "먼저 읽을 파일: $DrivePath\README.md"
foreach ($n in '_src', 'Data') { if (Test-Path -LiteralPath "$repo\$n") { Write-Host "주의: 레포 안의 '$n' 폴더는 예전 것이에요. 참고하지 말고 드라이브만 쓰세요." } }
exit 0
