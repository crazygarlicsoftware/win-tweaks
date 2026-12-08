#Requires -RunAsAdministrator
<#
  Disables Windows "You're almost done setting up your PC" / OOBE continuation prompts
  and other built-in nags that block or delay login.
#>

$ErrorActionPreference = 'SilentlyContinue'

function Set-RegistryValue {
    param($Path, $Name, $Value, $Type = 'DWord')
    if (-not (Test-Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type $Type -Force
    Write-Host "  SET  $Path\$Name = $Value"
}

Write-Host "`n=== Disabling OOBE / Setup Continuation Prompts ===`n"

# "You're almost done setting up your PC" / SCOOBE (Second Chance Out-of-Box Experience)
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\UserProfileEngagement' `
    'ScoobeSystemSettingEnabled' 0

# "Let's finish setting up your device" shown after login
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'SoftLandingEnabled' 0

# Windows Welcome Experience ("See what's new after updates")
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'SubscribedContent-310093Enabled' 0

# "Suggest ways I can finish setting up my device to get more out of Windows"
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'SubscribedContent-338389Enabled' 0

# Spotlight / lock screen ads
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'RotatingLockScreenOverlayEnabled' 0

Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'SubscribedContent-338388Enabled' 0

# "Tips and suggestions when I use Windows"
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'SubscribedContent-338387Enabled' 0

# Disable OOBE privacy setup page for this machine (admin)
Set-RegistryValue `
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE' `
    'DisablePrivacyExperience' 1

# Disable "Get even more out of Windows" Start menu nag
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'SubscribedContent-353698Enabled' 0

# Disable Start menu suggested apps
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'SystemPaneSuggestionsEnabled' 0

Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'OemPreInstalledAppsEnabled' 0

Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'PreInstalledAppsEnabled' 0

Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
    'SilentInstalledAppsEnabled' 0

Write-Host "`n=== Disabling Ads and Suggestions ===`n"

# Start menu "Recommended" promotions (tips, shortcuts, new apps)
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced' `
    'Start_IrisRecommendations' 0

# Account nags in Start ("Back up your PC", Microsoft 365 offers)
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced' `
    'Start_AccountNotifications' 0

# Suggested content on the Settings home page
foreach ($id in '338393', '353694', '353696') {
    Set-RegistryValue `
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' `
        "SubscribedContent-${id}Enabled" 0
}

# OneDrive and Microsoft 365 ads in File Explorer
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced' `
    'ShowSyncProviderNotifications' 0

# Bing web results in Start search. The policy also hides recent searches in
# the File Explorer search box.
Set-RegistryValue `
    'HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer' `
    'DisableSearchBoxSuggestions' 1

Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search' `
    'BingSearchEnabled' 0

# Search highlights (daily pictures and trending searches in Start search)
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\SearchSettings' `
    'IsDynamicSearchBoxEnabled' 0

Set-RegistryValue `
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' `
    'EnableDynamicContentInWSB' 0

# Personalized ads: advertising ID and "tailored experiences"
Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\AdvertisingInfo' `
    'Enabled' 0

Set-RegistryValue `
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' `
    'DisabledByGroupPolicy' 1

Set-RegistryValue `
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Privacy' `
    'TailoredExperiencesWithDiagnosticDataEnabled' 0

Set-RegistryValue `
    'HKCU:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' `
    'DisableTailoredExperiencesWithDiagnosticData' 1

Write-Host "`n=== Removing Edge Desktop Shortcut ===`n"

foreach ($path in @("$env:USERPROFILE\Desktop\Microsoft Edge.lnk", "C:\Users\Public\Desktop\Microsoft Edge.lnk")) {
    if (Test-Path $path) {
        Remove-Item $path -Force
        Write-Host "  REMOVED  $path"
    }
}

Write-Host "`n=== Done. Sign out and back in (or reboot) for changes to take effect. ===`n"
