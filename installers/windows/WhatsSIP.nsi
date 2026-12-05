Unicode true
!include "x64.nsh"

Name "WhatsSIP Personal"
OutFile "${OutputFile}"
InstallDir "$PROGRAMFILES64\WhatsSIP Personal"
RequestExecutionLevel admin
ShowInstDetails show

Page directory
Page instfiles
UninstPage uninstConfirm
UninstPage instfiles

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "WhatsSIP Personal requires 64-bit Windows."
    Abort
  ${EndIf}
  SetRegView 64
FunctionEnd

Section "Install"
  SetShellVarContext all
  SetOutPath "$INSTDIR"
  File "service.ps1"
  nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\service.ps1" -Action Prepare'
  Pop $0
  StrCmp $0 "0" serviceStopped
    Abort "Could not stop the previous WhatsSIP service."

  serviceStopped:
  File "${RuntimeDir}/whatssip.exe"
  File "firewall.ps1"

  File "../../LICENSE"
  SetOutPath "$INSTDIR\licenses"
  File /r "${RuntimeDir}/licenses/*"
  SetOutPath "$INSTDIR"

  nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\firewall.ps1" -Action Install -Edition Personal -Program "$INSTDIR\whatssip.exe"'
  Pop $0
  StrCmp $0 "0" firewallReady
    Abort "Windows Firewall setup failed. See installation details."

  firewallReady:
  nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\service.ps1" -Action Install'
  Pop $0
  StrCmp $0 "0" serviceReady
    Abort "Windows service setup failed. See installation details."

  serviceReady:
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\WhatsSIP Personal"
  Delete "$SMPROGRAMS\WhatsSIP Personal\Start WhatsSIP.lnk"
  WriteINIStr "$SMPROGRAMS\WhatsSIP Personal\WhatsSIP Dashboard.url" "InternetShortcut" "URL" "http://127.0.0.1:8443/"
  CreateShortcut "$SMPROGRAMS\WhatsSIP Personal\Uninstall WhatsSIP.lnk" "$INSTDIR\Uninstall.exe"
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP Personal" "DisplayName" "WhatsSIP Personal"
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP Personal" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP Personal" "Publisher" "Waller.UK"
SectionEnd

Section "Uninstall"
  SetRegView 64
  SetShellVarContext all
  nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\service.ps1" -Action Remove'
  Pop $0
  StrCmp $0 "0" serviceRemoved
    Abort "Could not remove the WhatsSIP service."

  serviceRemoved:
  nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\firewall.ps1" -Action Remove -Edition Personal'
  Pop $0
  StrCmp $0 "0" firewallRemoved
    Abort "Windows Firewall cleanup failed. See uninstall details."

  firewallRemoved:
  Delete "$SMPROGRAMS\WhatsSIP Personal\Start WhatsSIP.lnk"
  Delete "$SMPROGRAMS\WhatsSIP Personal\Uninstall WhatsSIP.lnk"
  RMDir "$SMPROGRAMS\WhatsSIP Personal"
  DeleteRegKey HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP Personal"
  Delete "$INSTDIR\whatssip.exe"
  Delete "$INSTDIR\firewall.ps1"
  Delete "$INSTDIR\start.ps1"
  Delete "$INSTDIR\service.ps1"
  Delete "$SMPROGRAMS\WhatsSIP Personal\WhatsSIP Dashboard.url"
  Delete "$INSTDIR\LICENSE"
  Delete "$INSTDIR\licenses\*"
  RMDir "$INSTDIR\licenses"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
