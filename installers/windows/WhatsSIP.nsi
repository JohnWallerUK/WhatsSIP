Unicode true
!include "x64.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"
!include "nsDialogs.nsh"
!include "MUI2.nsh"

!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "WhatsSIP-header.bmp"
!define MUI_HEADERIMAGE_UNBITMAP "WhatsSIP-header.bmp"
!define MUI_WELCOMEPAGE_TITLE "Welcome to WhatsSIP Setup"
!define MUI_WELCOMEPAGE_TEXT "Let's get WhatsSIP ready on your PC.$\r$\n$\r$\nIf this is your first install, have the IP address of your SIP phone or PBX handy."

!ifndef AppVersion
!define AppVersion "0.1.12"
!endif
Name "WhatsSIP"
VIProductVersion "${AppVersion}.0"
VIAddVersionKey "ProductName" "WhatsSIP"
VIAddVersionKey "CompanyName" "Waller.UK"
VIAddVersionKey "FileDescription" "WhatsSIP Windows setup"
VIAddVersionKey "FileVersion" "${AppVersion}"
VIAddVersionKey "ProductVersion" "${AppVersion}"
VIAddVersionKey "LegalCopyright" "Waller.UK"
OutFile "${OutputFile}"
InstallDir "$PROGRAMFILES64\WhatsSIP"
InstallDirRegKey HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP" "InstallLocation"
RequestExecutionLevel admin
ShowInstDetails show
ShowUninstDetails show
Var maintenance
Var cleanupMode
Var removalChoice
Var purgeChoice
Var modeChosen
Var dashboardSetupCode
Var dashboardURL
Var peerInput
Var setupPeer
Var backupChoice
Var backupFileInput

!insertmacro MUI_PAGE_WELCOME
Page custom MaintenancePage MaintenanceLeave
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipInstallDirectory
!insertmacro MUI_PAGE_DIRECTORY
Page custom SIPNetworkPage SIPNetworkLeave
!insertmacro MUI_PAGE_INSTFILES
Page custom DashboardSetupPage
UninstPage custom un.BackupOptions un.BackupOptionsLeave
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "WhatsSIP requires 64-bit Windows."
    Abort
  ${EndIf}
  SetRegView 64
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/PURGE" $1
  ${IfNot} ${Errors}
    StrCpy $maintenance "Purge"
    Return
  ${EndIf}
  ClearErrors
  ${GetOptions} $0 "/REMOVE" $1
  ${IfNot} ${Errors}
    StrCpy $maintenance "Remove"
  ${Else}
    ClearErrors
    ${GetOptions} $0 "/DIAGNOSTICS" $1
    ${IfNot} ${Errors}
      StrCpy $maintenance "Diagnostics"
    ${EndIf}
  ${EndIf}
  IfSilent 0 initDone
  StrCmp $maintenance "" 0 initDone
  ClearErrors
  ${GetOptions} $0 "/SIPPEER=" $setupPeer
  ${If} ${Errors}
    StrCpy $setupPeer ""
  ${EndIf}
  initDone:
FunctionEnd

Function SIPNetworkPage
  !insertmacro MUI_HEADER_TEXT "SIP device" "Enter the IP address of the phone or PBX."
  StrCpy $setupPeer ""
  StrCmp $maintenance "" 0 networkSkip
  ReadEnvStr $0 "ProgramData"
  StrCmp $0 "" networkSkip
  IfFileExists "$0\WhatsSIP\state\session.db" networkSkip
  IfFileExists "$0\Waller.UK\WhatsSIP Personal\state\session.db" networkSkip
  nsDialogs::Create 1018
  Pop $0
  StrCmp $0 error networkSkip
  ${NSD_CreateLabel} 0 0 100% 27u "Enter the private IPv4 address of your SIP phone or PBX. WhatsSIP selects this PC's listening address automatically."
  Pop $0
  ${NSD_CreateLabel} 0 40u 100% 13u "SIP device or PBX IP address"
  Pop $0
  ${NSD_CreateText} 0 56u 100% 15u ""
  Pop $peerInput
  nsDialogs::Show
  Return
  networkSkip:
  Abort
FunctionEnd

Function SIPNetworkLeave
  ${NSD_GetText} $peerInput $setupPeer
  StrCmp $setupPeer "" requireSIPPeer
  Call ValidateSIPPeer
  Return
  requireSIPPeer:
    MessageBox MB_ICONEXCLAMATION "Enter the SIP device or PBX IP address to continue."
    Abort
FunctionEnd

Function ValidateSIPPeer
  InitPluginsDir
  SetOutPath "$PLUGINSDIR"
  File "service.ps1"
  ClearErrors
  FileOpen $0 "$PLUGINSDIR\sip-device-check" w
  IfErrors checkFailed
  FileWriteUTF16LE $0 "$setupPeer"
  FileClose $0
  IfErrors checkFailed
  nsExec::ExecToStack /TIMEOUT=12000 '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\service.ps1" -Action ValidateNetwork -NetworkSettingsFile "$PLUGINSDIR\sip-device-check"'
  Pop $0
  Pop $1
  Delete "$PLUGINSDIR\sip-device-check"
  StrCmp $0 "0" deviceValid
  checkFailed:
    Delete "$PLUGINSDIR\sip-device-check"
    IfSilent silentFailure
      MessageBox MB_ICONEXCLAMATION "Enter a valid private IPv4 address for the SIP device or PBX."
      Abort
    silentFailure:
      SetErrorLevel 10
      Abort "Enter a valid private IPv4 address for the SIP device or PBX."
  deviceValid:
FunctionEnd

Function DashboardSetupPage
  StrCmp $dashboardURL "" noDashboardSetup
  !insertmacro MUI_HEADER_TEXT "WhatsSIP is ready" "Open the Dashboard or restore saved data."
  nsDialogs::Create 1018
  Pop $0
  StrCmp $0 error noDashboardSetup
  ${NSD_CreateLabel} 0 0 100% 26u "Open the Dashboard to finish setting up WhatsSIP, or restore an encrypted .wsbackup file."
  Pop $0
  ${NSD_CreateButton} 0 36u 65% 18u "Open WhatsSIP Dashboard"
  Pop $0
  ${NSD_OnClick} $0 OpenSetupDashboard
  ${NSD_CreateButton} 0 61u 65% 18u "Restore from backup"
  Pop $0
  ${NSD_OnClick} $0 OpenSetupRestore
  nsDialogs::Show
  Return
  noDashboardSetup:
  Abort
FunctionEnd

Function OpenSetupDashboard
  Pop $0
  StrCmp $dashboardSetupCode "" existingDashboard
  StrCpy $0 "login"
  ExecShell "open" "$dashboardURL$0#setup=$dashboardSetupCode"
  Return
  existingDashboard:
  ExecShell "open" "$dashboardURL"
FunctionEnd

Function OpenSetupRestore
  Pop $0
  StrCmp $dashboardSetupCode "" existingRestore
  StrCpy $0 "login?setup=restore"
  ExecShell "open" "$dashboardURL$0#setup=$dashboardSetupCode"
  Return
  existingRestore:
  StrCpy $0 "login?view=backup"
  ExecShell "open" "$dashboardURL$0"
FunctionEnd

Function MaintenancePage
  !insertmacro MUI_HEADER_TEXT "WhatsSIP maintenance" "Choose what you want to do."
  StrCmp $maintenance "" 0 skipMaintenancePage
  nsDialogs::Create 1018
  Pop $0
  StrCmp $0 error skipMaintenancePage
  ${NSD_CreateLabel} 0 0 100% 24u "Choose what you want to do with WhatsSIP."
  Pop $0
  ${NSD_CreateRadioButton} 0 28u 100% 18u "Install or repair WhatsSIP"
  Pop $0
  ${NSD_Check} $0
  ${NSD_CreateRadioButton} 0 54u 100% 18u "Remove WhatsSIP and keep settings"
  Pop $removalChoice
  ${NSD_CreateRadioButton} 0 80u 100% 18u "Remove WhatsSIP and delete all settings"
  Pop $purgeChoice
  nsDialogs::Show
  Return
  skipMaintenancePage:
  Abort
FunctionEnd

Function MaintenanceLeave
  StrCpy $modeChosen 1
  ${NSD_GetState} $purgeChoice $0
  ${If} $0 == ${BST_CHECKED}
    MessageBox MB_YESNO|MB_DEFBUTTON2|MB_ICONEXCLAMATION "Permanently delete all WhatsSIP settings, credentials, caller lists and linked sessions?" IDYES confirmPurge
    Abort
    confirmPurge:
    StrCpy $maintenance "Purge"
  ${Else}
    ${NSD_GetState} $removalChoice $0
    ${If} $0 == ${BST_CHECKED}
      StrCpy $maintenance "Remove"
    ${EndIf}
  ${EndIf}
FunctionEnd

Function SkipInstallDirectory
  StrCmp $maintenance "" 0 +2
  Return
  Abort
FunctionEnd

!macro WhatsSIPCleanup
  SetShellVarContext all
  StrCpy $cleanupMode "Remove"
  StrCmp $modeChosen 1 selectData
  IfSilent 0 askData
  selectData:
  StrCmp $maintenance "Purge" 0 keepData
    StrCpy $cleanupMode "Purge"
    Goto keepData
  askData:
  MessageBox MB_YESNO|MB_DEFBUTTON2|MB_ICONEXCLAMATION "Permanently delete WhatsSIP settings, credentials, caller lists and linked sessions? Choose No to keep your data." IDNO keepData
  StrCpy $cleanupMode "Purge"
  keepData:
  InitPluginsDir
  SetOutPath "$PLUGINSDIR"
  File "service.ps1"
  File "firewall.ps1"
  nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\service.ps1" -Action $cleanupMode'
  Pop $0
  StrCmp $0 "0" serviceRemoved
    SetErrorLevel 1
    Abort "Could not remove the WhatsSIP service. See installation details."
  serviceRemoved:
  nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\firewall.ps1" -Action Remove -Edition Personal'
  Pop $0
  StrCmp $0 "0" firewallRemoved
    SetErrorLevel 1
    Abort "Firewall cleanup failed. See installation details."
  firewallRemoved:
  Delete "$SMPROGRAMS\WhatsSIP\WhatsSIP Dashboard.url"
  Delete "$SMPROGRAMS\WhatsSIP\Uninstall WhatsSIP.lnk"
  RMDir "$SMPROGRAMS\WhatsSIP"
  Delete "$SMPROGRAMS\WhatsSIP Personal\Start WhatsSIP.lnk"
  Delete "$SMPROGRAMS\WhatsSIP Personal\WhatsSIP Dashboard.url"
  Delete "$SMPROGRAMS\WhatsSIP Personal\Uninstall WhatsSIP.lnk"
  RMDir "$SMPROGRAMS\WhatsSIP Personal"
  DeleteRegKey HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP"
  DeleteRegKey HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP Personal"
  Delete /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal\whatssip.exe"
  Delete /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal\firewall.ps1"
  Delete /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal\service.ps1"
  Delete /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal\start.ps1"
  Delete /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal\LICENSE"
  Delete /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal\licenses\*"
  RMDir /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal\licenses"
  Delete /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal\Uninstall.exe"
  RMDir /REBOOTOK "$PROGRAMFILES64\WhatsSIP Personal"
  Delete /REBOOTOK "$INSTDIR\whatssip.exe"
  Delete /REBOOTOK "$INSTDIR\firewall.ps1"
  Delete /REBOOTOK "$INSTDIR\service.ps1"
  Delete /REBOOTOK "$INSTDIR\LICENSE"
  Delete /REBOOTOK "$INSTDIR\licenses\*"
  RMDir /REBOOTOK "$INSTDIR\licenses"
  Delete /REBOOTOK "$INSTDIR\Uninstall.exe"
  RMDir /REBOOTOK "$INSTDIR"
  IfRebootFlag 0 cleanupComplete
    DetailPrint "Restart Windows before reinstalling so it can remove locked WhatsSIP files."
    SetErrorLevel 3010
  cleanupComplete:
!macroend

Section "Install"
  ${If} $maintenance == "Remove"
  ${OrIf} $maintenance == "Purge"
    !insertmacro WhatsSIPCleanup
    Goto done
  ${ElseIf} $maintenance == "Diagnostics"
    InitPluginsDir
    SetOutPath "$PLUGINSDIR"
    File "service.ps1"
    nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\service.ps1" -Action Diagnostics'
    Pop $0
    SetErrorLevel $0
    Goto done
  ${EndIf}
  ReadEnvStr $0 "ProgramData"
  IfFileExists "$0\WhatsSIP\state\session.db" preserveNetwork
  IfFileExists "$0\Waller.UK\WhatsSIP Personal\state\session.db" preserveNetwork
  StrCmp $setupPeer "" 0 installHasNetwork
  SetErrorLevel 11
  Abort "Fresh setup requires the SIP device or PBX IP address. Run interactive setup or pass /SIPPEER=address with /S."
  preserveNetwork:
  StrCpy $setupPeer ""
  installHasNetwork:
  IfSilent 0 networkReady
  StrCmp $setupPeer "" networkReady
  Call ValidateSIPPeer
  networkReady:
  SetShellVarContext all
  SetOutPath "$INSTDIR"
  File "service.ps1"
  nsExec::ExecToLog '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\service.ps1" -Action Prepare'
  Pop $0
  StrCmp $0 "0" serviceStopped
    SetErrorLevel 12
    Abort "Could not stop the previous WhatsSIP service."

  serviceStopped:
  File "${RuntimeDir}\whatssip.exe"
  File "firewall.ps1"
  InitPluginsDir
  SetOutPath "$PLUGINSDIR"
  File "service.ps1"
  File "firewall.ps1"
  File /oname=whatssip-firewall.exe "${RuntimeDir}\whatssip.exe"
  SetOutPath "$INSTDIR"

  File "${SourceLicense}"
  SetOutPath "$INSTDIR\licenses"
  File /r "${RuntimeDir}\licenses\*"
  SetOutPath "$INSTDIR"

  DetailPrint "Setting up the Windows service"
  InitPluginsDir
  StrCpy $1 ""
  StrCmp $setupPeer "" executeServiceInstall
  ClearErrors
  FileOpen $0 "$PLUGINSDIR\sip-network" w
  IfErrors passwordWriteFailed
  FileWriteUTF16LE $0 "$setupPeer"
  FileClose $0
  IfErrors passwordWriteFailed
  StrCpy $1 '$1 -NetworkSettingsFile "$PLUGINSDIR\sip-network"'
  executeServiceInstall:
  nsExec::ExecToLog /TIMEOUT=150000 '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\service.ps1" -Action Install -InstallDirectory "$INSTDIR" -SetupResultFile "$PLUGINSDIR\dashboard.ini" $1'
  Pop $0
  Delete "$PLUGINSDIR\sip-network"
  Goto checkService
  passwordWriteFailed:
    Delete "$PLUGINSDIR\sip-network"
    SetErrorLevel 13
    Abort "Could not pass initial settings to Windows service setup."
  checkService:
  StrCmp $0 "0" serviceReady
    IfFileExists "$PLUGINSDIR\dashboard.ini.error" 0 +2
      CopyFiles /SILENT "$PLUGINSDIR\dashboard.ini.error" "$INSTDIR"
    SetErrorLevel 14
    Abort "Windows service setup failed. See installation details."

  serviceReady:
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\WhatsSIP"
  Delete "$SMPROGRAMS\WhatsSIP\Start WhatsSIP.lnk"
  ReadINIStr $0 "$PLUGINSDIR\dashboard.ini" "Dashboard" "URL"
  StrCpy $dashboardURL $0
  nsExec::ExecToStack '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\service.ps1" -Action ReadSetupCode'
  Pop $0
  Pop $dashboardSetupCode
  StrCmp $0 "0" setupRead
    SetErrorLevel 15
    Abort "Could not prepare Dashboard password creation."
  setupRead:
  StrCpy $0 $dashboardURL
  Delete "$PLUGINSDIR\dashboard.ini"
  ${If} $0 == ""
    StrCpy $0 "http://127.0.0.1:8443/"
  ${EndIf}
  StrCpy $dashboardURL $0
  WriteINIStr "$SMPROGRAMS\WhatsSIP\WhatsSIP Dashboard.url" "InternetShortcut" "URL" "$0"
  CreateShortcut "$SMPROGRAMS\WhatsSIP\Uninstall WhatsSIP.lnk" "$INSTDIR\Uninstall.exe"
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP" "DisplayName" "WhatsSIP"
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP" "DisplayVersion" "${AppVersion}"
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP" "Publisher" "Waller.UK"
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP" "InstallLocation" "$INSTDIR"
  done:
SectionEnd

Function un.BackupOptions
  !insertmacro MUI_HEADER_TEXT "Uninstall WhatsSIP" "Choose how to handle your settings and backup."
  nsDialogs::Create 1018
  Pop $0
  ${If} $0 == error
    MessageBox MB_ICONSTOP "Could not open the uninstall options."
    Quit
  ${EndIf}
  ${NSD_CreateRadioButton} 0 0 100% 13u "Back up and uninstall"
  Pop $backupChoice
  ${NSD_CreateRadioButton} 0 16u 100% 13u "Uninstall and keep settings"
  Pop $removalChoice
  ${NSD_Check} $removalChoice
  ${NSD_CreateRadioButton} 0 32u 100% 13u "Uninstall and delete settings"
  Pop $purgeChoice
  ${NSD_CreateLabel} 0 54u 100% 30u "To back up, open Backup and restore in the Dashboard, download an encrypted backup, then select the downloaded .wsbackup file here. This option keeps your settings."
  Pop $0
  ${NSD_CreateButton} 0 88u 54% 16u "Open WhatsSIP Dashboard"
  Pop $0
  ${NSD_OnClick} $0 un.OpenBackup
  ${NSD_CreateButton} 55% 88u 45% 16u "Select backup file"
  Pop $0
  ${NSD_OnClick} $0 un.SelectBackupFile
  ${NSD_CreateText} 0 110u 100% 14u ""
  Pop $backupFileInput
  nsDialogs::Show
FunctionEnd

Function un.OpenBackup
  Pop $0
  SetShellVarContext all
  ReadINIStr $0 "$SMPROGRAMS\WhatsSIP\WhatsSIP Dashboard.url" "InternetShortcut" "URL"
  ${If} $0 == ""
    StrCpy $0 "http://127.0.0.1:8443/"
  ${EndIf}
  ExecShell "open" "$0#backup"
FunctionEnd

Function un.SelectBackupFile
  Pop $0
  nsDialogs::SelectFileDialog open "" "WhatsSIP encrypted backup (*.wsbackup)|*.wsbackup"
  Pop $0
  ${If} $0 != ""
  ${AndIf} $0 != "error"
    ${NSD_SetText} $backupFileInput $0
    ${NSD_Uncheck} $removalChoice
    ${NSD_Uncheck} $purgeChoice
    ${NSD_Check} $backupChoice
  ${EndIf}
FunctionEnd

Function un.BackupOptionsLeave
  StrCpy $maintenance "Remove"
  ${NSD_GetState} $backupChoice $0
  ${If} $0 == ${BST_CHECKED}
    ${NSD_GetText} $backupFileInput $0
    ClearErrors
    FileOpen $1 $0 r
    IfErrors invalidBackup
    ClearErrors
    FileSeek $1 0 END $2
    IfErrors closeInvalidBackup
    IntCmp $2 63 checkBackupHeader closeInvalidBackup checkBackupHeader
    checkBackupHeader:
    ClearErrors
    FileSeek $1 0 SET
    IfErrors closeInvalidBackup
    FileRead $1 $2 19
    FileClose $1
    StrCmpS $2 "WhatsSIP backup v1$\n" optionsReady invalidBackup
    closeInvalidBackup:
    FileClose $1
    invalidBackup:
    MessageBox MB_ICONEXCLAMATION "Select the encrypted .wsbackup file downloaded from the WhatsSIP Dashboard."
    Abort
  ${EndIf}
  ${NSD_GetState} $purgeChoice $0
  ${If} $0 == ${BST_CHECKED}
    MessageBox MB_YESNO|MB_DEFBUTTON2|MB_ICONEXCLAMATION "Permanently delete all WhatsSIP settings, credentials, caller lists and linked sessions?" IDYES confirmDelete
    Abort
    confirmDelete:
    StrCpy $maintenance "Purge"
  ${EndIf}
  optionsReady:
  StrCpy $modeChosen 1
FunctionEnd

Section "Uninstall"
  SetRegView 64
  !insertmacro WhatsSIPCleanup
SectionEnd
