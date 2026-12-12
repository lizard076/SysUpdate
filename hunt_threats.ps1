# hunt_threats.ps1 - Local threat hunt / triage script (READ-ONLY, deletes nothing)
# Suggest running elevated (admin). Non-admin run works but some queries return empty.
# Usage: powershell -ExecutionPolicy Bypass -File hunt_threats.ps1
# Output: console summary + full report on Desktop.

$ErrorActionPreference = "Continue"
$lines  = New-Object System.Collections.Generic.List[string]
function Log { param($s) $lines.Add($s); Write-Host $s }
function Section { param($t) Log ""; Log ("=" * 70); Log ("[SECTION] " + $t); Log ("=" * 70) }

Log ("Threat hunt started: " + (Get-Date))
Log ("Host: $env:COMPUTERNAME / User: $env:USERNAME")

# ------------------------------------------------------------------
Section "1. Defender detection history (official record of what was flagged)"
try {
    Get-MpThreatDetection | Sort-Object InitialDetectionTime -Descending |
        Select-Object InitialDetectionTime,
                      @{n='Threat';e={ $_.ThreatID }},
                      @{n='Resources';e={ ($_.Resources -join '; ') }},
                      @{n='Cleaned';e={ $_.ThreatStatusID -eq 0 -or $_.ActionSuccess }} |
        ForEach-Object { Log ($_.InitialDetectionTime + "  " + $_.Resources + "  cleaned=" + $_.Cleaned) }
} catch { Log ("[!] Get-MpThreatDetection failed: " + $_.Exception.Message) }

try {
    Log ""
    Log "-- Threat names --"
    Get-MpThreat | Select-Object ThreatName, SeverityID, @{n='Resources';e={$_.Resources -join '; '}} |
        ForEach-Object { Log ($_.ThreatName + " (sev " + $_.SeverityID + ")  " + $_.Resources) }
} catch { Log ("[!] Get-MpThreat failed: " + $_.Exception.Message) }

# ------------------------------------------------------------------
Section "2. Defender exclusions (CRITICAL: malware loves living under excluded paths)"
try {
    $p = Get-MpPreference
    Log "ExclusionPath:"
    if ($p.ExclusionPath) { $p.ExclusionPath | ForEach-Object { Log "  $_" } } else { Log "  (none)" }
    Log "ExclusionProcess:"
    if ($p.ExclusionProcess) { $p.ExclusionProcess | ForEach-Object { Log "  $_" } } else { Log "  (none)" }
    Log "ExclusionExtension:"
    if ($p.ExclusionExtension) { $p.ExclusionExtension | ForEach-Object { Log "  $_" } } else { Log "  (none)" }
    Log ("RealTimeProtection enabled: " + (-not $p.DisableRealtimeMonitoring))
    Log ("IOAV (downloaded file scan) enabled: " + (-not $p.DisableIOAVProtection))
} catch { Log ("[!] Get-MpPreference failed: " + $_.Exception.Message) }

# ------------------------------------------------------------------
Section "3. Quarantine contents"
$mp = "C:\Program Files\Windows Defender\MpCmdRun.exe"
if (-not (Test-Path $mp)) {
    $latest = Get-ChildItem "C:\ProgramData\Microsoft\Windows Defender\Platform" -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($latest) { $mp = Join-Path $latest.FullName "MpCmdRun.exe" }
}
if (Test-Path $mp) { & $mp -Restore -ListAll 2>&1 | ForEach-Object { Log "$_" } }
else { Log "[!] MpCmdRun.exe not found" }
Log "[i] Lenovo PC Manager (LAVService) keeps a SEPARATE quarantine: check its UI -> 病毒查杀 -> 隔离区"

# ------------------------------------------------------------------
Section "4. Recent executables/scripts in classic drop zones (last 14 days)"
$dropDirs = @(
    $env:TEMP, $env:APPDATA, $env:LOCALAPPDATA,
    "C:\ProgramData", "C:\Users\Public",
    "C:\Windows\Temp", "C:\PerfLogs", "C:\Windows\Tasks",
    "C:\Windows\System32\spool\PRINTERS",
    "C:\`$Recycle.Bin"
)
$exts = ".exe",".dll",".ps1",".bat",".cmd",".vbs",".js",".jse",".wsf",".hta",".scr",".lnk",".pif"
$cutoff = (Get-Date).AddDays(-14)
foreach ($d in $dropDirs) {
    if (-not $d -or -not (Test-Path $d)) { continue }
    Log ""
    Log ("-- $d --")
    try {
        Get-ChildItem -Path $d -Recurse -Force -File -ErrorAction SilentlyContinue |
            Where-Object { $exts -contains $_.Extension.ToLower() -and $_.LastWriteTime -ge $cutoff } |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 50 |
            ForEach-Object {
                $sig = ""
                try { $sig = (Get-AuthenticodeSignature $_.FullName).Status } catch {}
                Log ("  " + $_.LastWriteTime + "  " + $_.FullName + "  [" + $sig + "]")
            }
    } catch { Log ("  [!] scan failed: " + $_.Exception.Message) }
}

# ------------------------------------------------------------------
Section "5. Alternate Data Streams (payloads hidden inside stream :...)"
Log "-- non-default ADS found --"
$adsFound = 0
foreach ($d in @($env:TEMP, $env:APPDATA, $env:LOCALAPPDATA, "C:\ProgramData", "C:\Users\Public")) {
    if (-not (Test-Path $d)) { continue }
    try {
        Get-ChildItem -Path $d -Recurse -File -ErrorAction SilentlyContinue |
            ForEach-Object {
                $f = $_
                try {
                    $f | Get-Item -Stream * -ErrorAction SilentlyContinue |
                        Where-Object { $_.Stream -ne ':$DATA' -and $_.Stream -ne 'Zone.Identifier' } |
                        ForEach-Object {
                            $script:adsFound++
                            Log ("  ADS: " + $f.FullName + " :: " + $_.Stream + " (" + $_.Length + " bytes)")
                        }
                } catch {}
            }
    } catch {}
}
if ($adsFound -eq 0) { Log "  (none found)" }

# ------------------------------------------------------------------
Section "6. Persistence: Run/RunOnce registry keys"
$runKeys = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run",
    "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
    "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce"
)
foreach ($k in $runKeys) {
    if (-not (Test-Path $k)) { continue }
    Log ("-- $k --")
    $props = Get-ItemProperty -Path $k
    foreach ($name in $props.PSObject.Properties.Name | Where-Object { $_ -notlike "PS*" }) {
        Log ("  " + $name + " = " + $props.$name)
    }
}
Log ""
Log "-- Startup folders --"
foreach ($sf in @("$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup",
                  "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup")) {
    if (Test-Path $sf) {
        Get-ChildItem $sf -Force -ErrorAction SilentlyContinue | ForEach-Object { Log ("  " + $_.FullName) }
    }
}

# ------------------------------------------------------------------
Section "7. Persistence: non-Microsoft scheduled tasks"
try {
    Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object { $_.TaskPath -notlike "\Microsoft\*" } |
        ForEach-Object {
            $acts = ($_.Actions | ForEach-Object { $_.Execute + " " + $_.Arguments }) -join " | "
            Log ("  [" + $_.State + "] " + $_.TaskPath + $_.TaskName + "  ->  " + $acts)
        }
} catch { Log ("[!] " + $_.Exception.Message) }

# ------------------------------------------------------------------
Section "8. Persistence: services running from odd paths"
try {
    Get-CimInstance Win32_Service -ErrorAction SilentlyContinue |
        Where-Object { $_.PathName -and $_.PathName -notmatch "Windows\\|Program Files" } |
        ForEach-Object {
            Log ("  [" + $_.State + "] " + $_.Name + "  ->  " + $_.PathName)
        }
} catch { Log ("[!] " + $_.Exception.Message) }

# ------------------------------------------------------------------
Section "9. Persistence: WMI event subscriptions"
foreach ($ns in @("root\subscription")) {
    foreach ($cls in @("__EventFilter","CommandLineEventConsumer","ActiveScriptEventConsumer","__FilterToConsumerBinding")) {
        try {
            $items = Get-WmiObject -Namespace $ns -Class $cls -ErrorAction SilentlyContinue
            if ($items) {
                Log "-- $ns : $cls --"
                $items | ForEach-Object {
                    if ($_.PSObject.Properties["CommandLineTemplate"]) { Log ("  " + $_.Name + "  CMD: " + $_.CommandLineTemplate) }
                    elseif ($_.PSObject.Properties["ScriptText"])       { Log ("  " + $_.Name + "  SCRIPT: " + $_.ScriptText.Substring(0, [Math]::Min(200, $_.ScriptText.Length))) }
                    elseif ($_.PSObject.Properties["Query"])            { Log ("  " + $_.Name + "  QUERY: " + $_.Query) }
                    else { Log ("  " + $_.Name) }
                }
            }
        } catch {}
    }
}
Log "[i] empty output above = clean"

# ------------------------------------------------------------------
Section "10. Active network connections (established, with owning process)"
try {
    Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue |
        ForEach-Object {
            $proc = try { (Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName } catch { "?" }
            [PSCustomObject]@{ Local = "$($_.LocalAddress):$($_.LocalPort)"; Remote = "$($_.RemoteAddress):$($_.RemotePort)"; Proc = $proc; PID = $_.OwningProcess }
        } |
        Sort-Object Proc -Unique |
        ForEach-Object { Log ("  " + $_.Proc + " (pid " + $_.PID + ")  " + $_.Local + "  ->  " + $_.Remote) }
} catch { Log ("[!] " + $_.Exception.Message) }
Log "[i] flag any unknown process with connections to odd external IPs/ports"

# ------------------------------------------------------------------
$out = "$env:USERPROFILE\Desktop\threat_hunt_report.txt"
$lines | Out-File -FilePath $out -Encoding UTF8
Log ""
Log ("=" * 70)
Log ("[+] Full report saved: " + $out)
Log "[i] READ-ONLY script: nothing was deleted or modified."
Log "[i] Interpretation tips:"
Log "    - Section 2: any exclusion you did not create yourself = red flag."
Log "    - Section 4: unsigned EXE/DLL in user-writable dirs created recently = investigate."
Log "    - Section 7/8/9: anything you do not recognize = take the name and check online."
