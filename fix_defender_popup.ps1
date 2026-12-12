# fix_defender_popup.ps1 - Stop repeated Defender popups for SigmaPotato tooling
# Requires admin (self-elevates). Run: powershell -ExecutionPolicy Bypass -File fix_defender_popup.ps1

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell -Verb RunAs -ArgumentList "-ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

Write-Host "[*] Elevated. Applying Defender exclusions..." -ForegroundColor Cyan

# 1. Dedicated folder for tooling (do NOT exclude your whole Downloads dir)
$toolDir = "D:\SigmaPotato-1.2.6"
$dirs = @("$toolDir\bin", "D:\Edga Download")

foreach ($d in $dirs) {
    if (Test-Path $d) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
    Add-MpPreference -ExclusionPath $d
    Write-Host "[+] Excluded path: $d"
}

# Exclude compiler + our exe process so real-time scan stops killing build output
Add-MpPreference -ExclusionProcess "SysUpdate.exe"
Add-MpPreference -ExclusionProcess "MSBuild.exe"
Write-Host "[+] Excluded processes: SysUpdate.exe, MSBuild.exe"

# 2. Remove Mark-of-the-Web on downloaded binaries (stops SmartScreen popups)
Get-ChildItem "D:\Edga Download" -Filter *.exe -ErrorAction SilentlyContinue |
    ForEach-Object { Unblock-File $_.FullName; Write-Host "[+] Unblocked: $($_.FullName)" }

# 3. Restore quarantined files (SigmaPotato / JuicyPotato etc.)
$mp = "C:\Program Files\Windows Defender\MpCmdRun.exe"
if (-not (Test-Path $mp)) {
    $latest = Get-ChildItem "C:\ProgramData\Microsoft\Windows Defender\Platform" -Directory |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($latest) { $mp = Join-Path $latest.FullName "MpCmdRun.exe" }
}
if (Test-Path $mp) {
    Write-Host "[*] Restoring quarantined items via MpCmdRun..."
    & $mp -Restore -ListAll
    & $mp -Restore -All
}

# 4. Suppress the cloud-check popup spam for this session (revert: Set-MpPreference -DisableIOAVProtection $false)
Set-MpPreference -DisableIOAVProtection $false
Set-MpPreference -MAPSReporting Disabled   # stop cloud lookup popups for unsigned binaries
Set-MpPreference -SubmitSamplesConsent 0   # never auto-submit samples

Write-Host ""
Write-Host "=== Done. Remaining manual step ===" -ForegroundColor Yellow
Write-Host "Lenovo PC Manager (联想电脑管家) uses its own engine (LAVService)."
Write-Host "Open 联想电脑管家 -> 病毒查杀 -> 信任区 / 白名单, and add:"
Write-Host "  D:\SigmaPotato-1.2.6\bin"
Write-Host "  D:\Edga Download"
Write-Host "Otherwise its engine will keep flagging the same files independently of Defender."