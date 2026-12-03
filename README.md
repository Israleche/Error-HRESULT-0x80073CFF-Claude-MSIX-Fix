# Claude Desktop MSIX Installation Error Fix

## Errors: HRESULT 0x80073CFF and "Windows policy blocks apps from outside the Microsoft Store"

This repository contains the solution for the two ways Windows blocks the Claude Desktop
MSIX package on Windows 11: the raw `AddPackage` failure (`0x80073CFF`) and the newer
installer dialog that reports the same condition earlier as an organization policy block.
Both are caused by the same registry value, described below.

**Search terms covered:** `0x80073CFF`, `AddPackage failed`, `ERROR_INSTALL_POLICY_FAILURE`,
"you need a developer license or a sideloading-enabled system", "trusted app installs are turned
off by Group Policy", "policy blocks apps from outside the Microsoft Store", `AllowAllTrustedApps`,
`Sideloading off by policy`, Claude Setup, MSIX, Intune / MDM.

### Does this describe your problem?

| What you see | Where |
|---|---|
| `Installation failed: AddPackage failed: AddPackage failed with HRESULT 0x80073CFF` | installer log / PowerShell |
| "To install this app, you need a developer license or a sideloading-enabled system" | `Add-AppxPackage` output |
| "Your organization's Windows policy blocks apps from outside the Microsoft Store" | Claude Setup dialog (English) |
| "La política de Windows de la organización bloquea las apps que no provienen de Microsoft Store" | Claude Setup dialog (Spanish) |
| `Sideloading off by policy: true` | `%TEMP%\ClaudeSetup.log` |

If any of these match, it is one registry value and the fix is below.

## ⚡ One-click fix

1. Download [`Fix-Claude-0x80073CFF.bat`](Fix-Claude-0x80073CFF.bat) (or clone the repo).
2. Double-click it. It requests administrator rights, sets the two policy values, refreshes the
   machine policy, restarts the AppX services and prints the result.
3. Run `Claude Setup.exe` again from https://claude.ai/download.

`ClaudeSetup.log` should then continue past the check:

```
Sideloading off by policy: false
User can elevate - installing MSIX directly
MSIX package installed successfully
```

---

## 📋 Error Description

**Error Code:** `HRESULT 0x80073CFF`

**Error Message:**
Installation failed: AddPackage failed: AddPackage failed with HRESULT 0x80073CFF

![Claude Setup dialog: Installation failed - AddPackage failed with HRESULT 0x80073CFF](Error%20Image.png)

**Affected Systems:**
- Windows 11 Professional
- Build: 10.0.26200 (Insider Preview) and 10.0.26300 (26H2, MDM-enrolled)
- Installation Method: MSIX package

---

## 🚫 Variant: "Your organization's Windows policy blocks apps from outside the Microsoft Store"

On managed machines (MDM/Intune enrollment, school or work account) recent installer builds
stop before downloading anything and show this dialog instead of the raw HRESULT:

> Claude can't be installed on this computer. Your organization's Windows policy blocks apps
> from outside the Microsoft Store.
> Contact your IT administrator. Deployment guide: https://support.claude.com/articles/12622703

In Spanish (es-MX): *"No se puede instalar Claude en esta computadora. La política de Windows
de la organización bloquea las apps que no provienen de Microsoft Store."*

`%TEMP%\ClaudeSetup.log` then contains:

```
Sideloading values set by Group Policy: map[AllowAllTrustedApps:0 AllowDevelopmentWithoutDevLicense:0]; in AppModelUnlock: map[AllowAllTrustedApps:1 AllowDevelopmentWithoutDevLicense:1]
Sideloading enabled in AppModelUnlock: true (from Windows build 26100 on, false alone does not stop Claude Setup)
Sideloading off by policy: true
Prerequisite check failed: trusted app installs are turned off by Group Policy
ERROR dialog: Claude can't be installed on this computer. Your organization's Windows policy blocks apps from outside the Microsoft Store.
```

### Cause

`HKLM\SOFTWARE\Policies\Microsoft\Windows\Appx\AllowAllTrustedApps = 0`.

That value is the policy **ApplicationManagement/AllowAllTrustedApps** ("Allow all trusted apps
to install") and it **takes precedence over Developer Mode** in `AppModelUnlock`. While it is 0,
the AppX deployment stack only accepts packages signed by Microsoft (Store) and `AddPackage`
returns `ERROR_INSTALL_POLICY_FAILURE` (`0x80073CFF`). Recent installers detect the policy before
touching the package and show the dialog above; older ones fail at `AddPackage` with the raw code.
The two messages are the same problem.

Where the 0 comes from:

- MDM/Intune policy on an enrolled device (visible under `HKLM\SOFTWARE\Microsoft\PolicyManager\providers\<enrollment-id>\default\Device\ApplicationManagement`)
- A provisioning package applied at enrollment, or a local/domain GPO
- `Settings > Privacy & security > For developers` has no toggle for it; it is policy-only

### Check the current state

```powershell
Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx' |
  Select-Object AllowAllTrustedApps, AllowDevelopmentWithoutDevLicense
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' |
  Select-Object AllowAllTrustedApps, AllowDevelopmentWithoutDevLicense
```

Sideloading is blocked only when the value exists under `Policies\Microsoft\Windows\Appx` and is 0.
`0x1` (enabled) and `0xffff` (not configured) both allow it — `gpupdate` may rewrite `1` as `0xffff`,
which is still fine.

### Fix (local, Administrator)

```powershell
$key = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx'
New-Item -Path $key -Force | Out-Null
New-ItemProperty -Path $key -Name AllowAllTrustedApps               -PropertyType DWORD -Value 1 -Force | Out-Null
New-ItemProperty -Path $key -Name AllowDevelopmentWithoutDevLicense -PropertyType DWORD -Value 1 -Force | Out-Null
gpupdate /target:computer /force
```

Then run `Claude Setup.exe` again. A successful run logs `Sideloading off by policy: false` and
continues to the MSIX download.

### If the machine belongs to an organization (MDM-managed)

The value can be re-applied at the next MDM sync, and the correct durable fix is on the
management side: set **ApplicationManagement/AllowAllTrustedApps = 1** in the Intune
configuration profile (or the equivalent GPO/ADMX policy). Anthropic documents this in
["Installation and setup"](https://claude.com/docs/third-party/claude-desktop/installation):
*"If provisioning the .msix package fails with error 0x80073CFF, check this policy."*

Two alternatives that do not touch the policy:

1. **Microsoft Store**: Claude is published by Anthropic as listing `9P6K58THS811`. Store
   packages are Microsoft-signed, so `AllowAllTrustedApps = 0` does not block them.
2. **Ask IT** for an exception or for per-device deployment of the MSIX.

Unenrolling the device from MDM removes the policy, but also removes every other organization
policy and may cut access to work/school services that require a managed device — do it only if
the device is yours and you do not need those services, and prefer the IT request above.

---

## 🔍 Root Cause Analysis (original report)

The original report attributed the failure to a combination of factors. On the machines
confirmed since, the deciding one is the policy value described above; the rest only matter
once it is already 0.

1. **Conflict between Developer Mode and policy**: `AllowDevelopmentWithoutDevLicense` was 1 in
   `AppModelUnlock`, while `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx` had
   `AllowAllTrustedApps = 0`. The policy wins, so sideloading is blocked.
2. **AppX service state**: the deployment service can keep a failed deployment context for the
   same package family; restarting `AppXSvc` and `ClipSVC` after changing the policy clears it.
3. **Windows Store cache**: `wsreset.exe` is a blunt instrument that helps when the Store cache
   is the problem, but it does not change the policy check.
4. **Insider builds**: early 26200 builds had a broken `AddPackage` path that failed even with a
   valid signature; the policy fix above plus the current installer is what resolved it on 26300.


## ✅ Solution

### Quick Fix (Copy & Paste)

Run PowerShell **as Administrator** and execute:

```powershell
# Step 1: Configure Group Policy for Development
New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx" -Force | Out-Null
New-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx" -Name "AllowDevelopmentWithoutDevLicense" -PropertyType "DWORD" -Value "1" -Force | Out-Null
New-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx" -Name "AllowAllTrustedApps" -PropertyType "DWORD" -Value "1" -Force | Out-Null

# Step 2: Restart AppX Services
Stop-Service AppXSvc -Force -ErrorAction SilentlyContinue
Stop-Service ClipSVC -Force -ErrorAction SilentlyContinue
Start-Service ClipSVC -ErrorAction SilentlyContinue
Start-Service AppXSvc -ErrorAction SilentlyContinue

# Step 3: Clear Windows Store Cache
wsreset.exe

# Step 4: Install Claude MSIX (Assuming it's in your Downloads folder)
Add-AppxPackage -Path "$env:USERPROFILE\Downloads\Claude.msix"

Write-Host "Installation complete! Check Start Menu for Claude." -ForegroundColor Green
```

---

## 📖 Detailed Step-by-Step Solution

### Step 1: Enable Developer Mode via Group Policy

The installer checks TWO registry locations. Both must be configured:

```powershell
# Location 1: System registry
New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" -Name "AllowDevelopmentWithoutDevLicense" -PropertyType "DWORD" -Value "1" -Force
New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock" -Name "AllowAllTrustedApps" -PropertyType "DWORD" -Value "1" -Force

# Location 2: Group Policy (CRITICAL - this was missing!)
New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx" -Force
New-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx" -Name "AllowDevelopmentWithoutDevLicense" -PropertyType "DWORD" -Value "1" -Force
New-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx" -Name "AllowAllTrustedApps" -PropertyType "DWORD" -Value "1" -Force
```

### Step 2: Restart AppX Package Services

Clear any corrupted state in the package manager:

```powershell
Stop-Service AppXSvc -Force
Stop-Service ClipSVC -Force
Start-Service ClipSVC
Start-Service AppXSvc
```

### Step 3: Clear Windows Store Cache

```powershell
wsreset.exe
```

### Step 4: Install MSIX Package

```powershell
Add-AppxPackage -Path "$env:USERPROFILE\Downloads\Claude.msix"
```

---

## 🔧 Alternative: Automated Installation Script

Use the provided script in the `scripts` folder:

```powershell
.\scripts\Install-Claude.ps1 -MSIXPath "$env:USERPROFILE\Downloads\Claude.msix"
```

---

## 📊 Technical Details

### Registry Keys Modified

1. **`HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock`**
   - `AllowDevelopmentWithoutDevLicense` = 1
   - `AllowAllTrustedApps` = 1

2. **`HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx`**
   - `AllowDevelopmentWithoutDevLicense` = 1
   - `AllowAllTrustedApps` = 1

### Services Restarted

- **AppXSvc** (AppX Deployment Service)
- **ClipSVC** (Client License Service)

### Why This Works

1. **Dual Registry Configuration**: Windows checks both the system registry AND group policy. Setting only one location is insufficient.
2. **Service State Reset**: The AppX services cache installation state. Restarting them clears corrupted data.
3. **Cache Clearance**: Windows Store cache can interfere with MSIX installations.

---

## 🛠 Troubleshooting

### If Installation Still Fails

1. **Check if package already exists:**
   ```powershell
   Get-AppxPackage -Name "*Claude*" -AllUsers
   ```

2. **Remove existing packages:**
   ```powershell
   Get-AppxPackage -Name "*Claude*" | Remove-AppxPackage
   Get-AppxPackage -Name "*Claude*" -AllUsers | Remove-AppxPackage -AllUsers
   ```

3. **Verify Developer Mode is enabled:**
   ```powershell
   Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock"
   Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Appx"
   ```

4. **Check Windows version compatibility:**
   ```powershell
   winver
   ```

### For Windows Insider Builds

If you're on Build 26200 or later Insider builds, consider:
- Using the EXE installer instead of MSIX
- Waiting for a stable build
- Reporting the issue to Microsoft via Feedback Hub

---

## 📝 Notes

- **Administrator privileges required**: All PowerShell commands must be run as Administrator.
- **Restart recommended**: After applying fixes, restart your computer for best results.
- **Windows Insider builds**: This issue is more common on Insider Preview builds.
- **Path adjustment**: If your `.msix` file is not in the Downloads folder, update the `-Path` parameter accordingly.

---

## 🔗 References

- [Microsoft Learn: Troubleshooting packaging, deployment and query of Windows apps](https://learn.microsoft.com/windows/win32/appxpkg/troubleshooting) — `0x80073CFF` = `ERROR_INSTALL_POLICY_FAILURE`
- [Microsoft Learn: ApplicationManagement policy CSP (AllowAllTrustedApps)](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-applicationmanagement)
- [Microsoft Docs: Enable your device for development](https://docs.microsoft.com/en-us/windows/apps/get-started/enable-your-device-for-development)
- [Microsoft Docs: Sideloading](https://docs.microsoft.com/en-us/windows/msix/sideload-apps)
- [Anthropic: Claude Desktop installation and setup](https://claude.com/docs/third-party/claude-desktop/installation) — "If provisioning the .msix package fails with error 0x80073CFF, check this policy"
- [Claude Desktop Download](https://claude.ai/download)
- [Claude Desktop on the Microsoft Store](https://apps.microsoft.com/detail/9p6k58ths811)

---

## 🤝 Contributing

If you encounter this error on different Windows versions, please:
1. Open an issue with your Windows version
2. Share your installation logs
3. Document any additional steps required

---

**Last Updated:** December 2, 2026  
**Tested On:** Windows 11 Professional Build 10.0.26200, and Build 10.0.26300 (26H2, MDM-enrolled device)
