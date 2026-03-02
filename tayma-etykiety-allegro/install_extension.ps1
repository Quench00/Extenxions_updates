# install_extension.ps1
# Instaluje (force install) rozszerzenie Chrome z update.xml + dodaje allowlist/sources.
# Działa na HKLM (admin) albo fallback na HKCU (bez admina).

$appid = "icigjpokkpjgkiedoipkjpbojpodmehn"
$updateUrl = "https://quench00.github.io/Extenxions_updates/tayma-etykiety-allegro/update.xml"
$installSource = "https://quench00.github.io/*"

function Test-IsAdmin {
  try {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  } catch { return $false }
}

function Ensure-Key($path) {
  if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
}

function Get-NextNumericValueName($keyPath) {
  $props = (Get-ItemProperty -Path $keyPath -ErrorAction SilentlyContinue) |
    Select-Object -Property * -ExcludeProperty PSPath,PSParentPath,PSChildName,PSDrive,PSProvider

  $nums = @()
  if ($props) {
    foreach ($p in $props.PSObject.Properties) {
      if ($p.Name -match '^\d+$') { $nums += [int]$p.Name }
    }
  }
  if ($nums.Count -gt 0) { return (($nums | Measure-Object -Maximum).Maximum + 1).ToString() }
  return "1"
}

function Upsert-StringValue($keyPath, $name, $value) {
  New-ItemProperty -Path $keyPath -Name $name -Value $value -PropertyType String -Force | Out-Null
}

function Add-ToAllowlistMultiSz($keyPath, $valueToAdd) {
  # ExtensionInstallAllowlist jest listą stringów; w rejestrze zwykle REG_MULTI_SZ
  # Dodajemy bez duplikatów.
  $existing = @()
  try {
    $cur = (Get-ItemProperty -Path $keyPath -ErrorAction SilentlyContinue).$valueToAdd
  } catch { }

  $props = (Get-ItemProperty -Path $keyPath -ErrorAction SilentlyContinue) |
    Select-Object -Property * -ExcludeProperty PSPath,PSParentPath,PSChildName,PSDrive,PSProvider

  # Najprościej: trzymaj allowlist jako numerowane REG_SZ ("1","2"...), tak jak forcelist.
  # To działa stabilnie w praktyce.
  $next = Get-NextNumericValueName $keyPath
  $already = $false
  if ($props) {
    foreach ($p in $props.PSObject.Properties) {
      if ($p.Value -eq $valueToAdd) { $already = $true }
    }
  }
  if (-not $already) {
    Upsert-StringValue $keyPath $next $valueToAdd
  }
}

# -------------------------
# Wybór gałęzi: HKLM vs HKCU
# -------------------------
$useHKLM = Test-IsAdmin
$root = if ($useHKLM) { "HKLM:\SOFTWARE\Policies\Google\Chrome" } else { "HKCU:\SOFTWARE\Policies\Google\Chrome" }

Write-Host "== Chrome policy root: $root"
if (-not $useHKLM) {
  Write-Host "(!) Brak uprawnień admin – zapisuję do HKCU (tylko dla bieżącego użytkownika)." -ForegroundColor Yellow
}

# Klucze
Ensure-Key $root
$forceKey  = Join-Path $root "ExtensionInstallForcelist"
$srcKey    = Join-Path $root "ExtensionAllowedInstallSources"
$allowKey  = Join-Path $root "ExtensionInstallAllowlist"

Ensure-Key $forceKey
Ensure-Key $srcKey
Ensure-Key $allowKey

# 1) Force install (kolejny numer, bez nadpisywania)
$forceValue = "$appid;$updateUrl"

# nie duplikuj jeśli już istnieje identyczny wpis
$propsForce = (Get-ItemProperty -Path $forceKey -ErrorAction SilentlyContinue) |
  Select-Object -Property * -ExcludeProperty PSPath,PSParentPath,PSChildName,PSDrive,PSProvider

$alreadyForce = $false
if ($propsForce) {
  foreach ($p in $propsForce.PSObject.Properties) {
    if ($p.Value -eq $forceValue) { $alreadyForce = $true; $forceName = $p.Name }
  }
}

if ($alreadyForce) {
  Write-Host "ForceList: wpis już istnieje jako '$forceName'."
} else {
  $nextForce = Get-NextNumericValueName $forceKey
  Upsert-StringValue $forceKey $nextForce $forceValue
  Write-Host "ForceList: dodano '$nextForce' => $forceValue"
}

# 2) Dozwolone źródło instalacji/aktualizacji (GitHub Pages)
# (numerowane, nie nadpisuje innych)
$propsSrc = (Get-ItemProperty -Path $srcKey -ErrorAction SilentlyContinue) |
  Select-Object -Property * -ExcludeProperty PSPath,PSParentPath,PSChildName,PSDrive,PSProvider

$alreadySrc = $false
if ($propsSrc) {
  foreach ($p in $propsSrc.PSObject.Properties) {
    if ($p.Value -eq $installSource) { $alreadySrc = $true; $srcName = $p.Name }
  }
}

if ($alreadySrc) {
  Write-Host "AllowedSources: wpis już istnieje jako '$srcName'."
} else {
  $nextSrc = Get-NextNumericValueName $srcKey
  Upsert-StringValue $srcKey $nextSrc $installSource
  Write-Host "AllowedSources: dodano '$nextSrc' => $installSource"
}

# 3) Allowlist samego ID (na wypadek restrykcji/bloklist)
$propsAllow = (Get-ItemProperty -Path $allowKey -ErrorAction SilentlyContinue) |
  Select-Object -Property * -ExcludeProperty PSPath,PSParentPath,PSChildName,PSDrive,PSProvider

$alreadyAllow = $false
if ($propsAllow) {
  foreach ($p in $propsAllow.PSObject.Properties) {
    if ($p.Value -eq $appid) { $alreadyAllow = $true; $allowName = $p.Name }
  }
}

if ($alreadyAllow) {
  Write-Host "Allowlist: ID już istnieje jako '$allowName'."
} else {
  $nextAllow = Get-NextNumericValueName $allowKey
  Upsert-StringValue $allowKey $nextAllow $appid
  Write-Host "Allowlist: dodano '$nextAllow' => $appid"
}

Write-Host ""
Write-Host "OK. Teraz:" -ForegroundColor Green
Write-Host "1) Zamknij Chrome calkowicie (sprawdz w Menedzerze zadan czy nie ma chrome.exe)."
Write-Host "2) Otworz Chrome -> chrome://policy -> 'Reload policies'."
Write-Host "3) Wejdz w chrome://extensions i sprawdz czy rozszerzenie sie zainstalowalo."