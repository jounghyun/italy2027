# JOUNGHYUN 구글 드라이브의 italy2027 폴더(일정과 예약 자료)를 찾는 공용 함수. setup / build / serve / print / steps 가 함께 쓴다.
function Test-TripFolder([string]$Folder) {
  $Folder -and (Test-Path -LiteralPath "$Folder\README.md") -and (Test-Path -LiteralPath "$Folder\_src\days.json") -and (Test-Path -LiteralPath "$Folder\_src\data.json") -and (Test-Path -LiteralPath "$Folder\Data")
}
# 열려 있는 '내 드라이브' 목록 (드라이브 문자 또는 사용자 폴더)
function Get-MyDrives {
  $bases = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady } | ForEach-Object { $_.Name.TrimEnd('\') }) + $env:USERPROFILE
  foreach ($b in $bases) { foreach ($n in '내 드라이브', 'My Drive') { if (Test-Path -LiteralPath "$b\$n") { "$b\$n" } } }
}
# 폴더 하나를 정확히 찾으면 경로를, 아니면 이유를 알려 주고 멈춘다
function Get-TripFolder([string]$Folder) {
  if (-not $Folder) {
    $found = @(Get-MyDrives | ForEach-Object { "$_\italy2027" } | Where-Object { Test-TripFolder $_ })
    if ($found.Count -gt 1) { throw "italy2027 폴더가 여러 개예요. -DrivePath 로 하나를 골라 주세요: $($found -join ', ')" }
    if ($found.Count -eq 1) { $Folder = $found[0] }
  }
  if (-not (Test-TripFolder $Folder)) { throw '드라이브의 italy2027 폴더를 찾지 못했어요. 레포 폴더의 setup.ps1 을 먼저 실행해 주세요.' }
  $Folder
}
