# BitLocker protection of C: or Secure Boot is off or suspended.
# NOTE: ASCII-only on purpose so it parses under Windows PowerShell 5.1 (used by scheduled tasks).

# 1 is "on"; a suspended or decrypted drive has another value. The Explorer property needs no elevation, unlike
# manage-bde and Get-BitLockerVolume.
function Get-BitLockerProtection([string]$Drive = 'C:\') {
  $shell = New-Object -ComObject Shell.Application
  $shell.NameSpace($Drive).Self.ExtendedProperty('System.Volume.BitLockerProtection')
}

function Get-EncryptionFindings([string]$SecureBootKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State') {
  $protection = Get-BitLockerProtection
  if ($protection -ne 1) {
    if ($null -eq $protection) { $protection = 'not readable' }
    "encryption: BitLocker protection of C: is off or suspended (state $protection); see 'manage-bde -status C:' elevated"
  }
  # The key is missing on a PC that starts in legacy BIOS mode, which has no Secure Boot.
  if ((Get-ItemProperty -LiteralPath $SecureBootKey -ErrorAction SilentlyContinue).UEFISecureBootEnabled -ne 1) {
    'encryption: Secure Boot is off; turn it on in the UEFI settings'
  }
}
