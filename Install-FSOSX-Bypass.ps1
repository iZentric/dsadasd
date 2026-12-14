<#
.SYNOPSIS
    FSOS-X Playbook Auto-Patcher & Requirements Bypass Tool (v2 - Full Robust)
.DESCRIPTION
    Descarca automat ultima versiune de FSOS-X (FSOS-XR12H1.apbx) si AME Wizard (daca nu exista),
    dezarhiveaza playbook-ul (parola standard AME: "malte"), elimina toate verificarile care dau
    "Requirements not met" (inclusiv Windows vechi >40h, build nesuportat, anti-custom-OS stacking,
    BitLocker, update-uri in asteptare, antivirus, ProductCode verification) si reimpacheteaza
    intr-un fisier nou: FSOS-X-Bypassed.apbx gata de tras in AME Wizard!
#>

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   FSOS-X Auto-Installer & 'Requirements Not Met' Bypass  " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""

# 1. Auto-ridicare la Administrator daca nu ruleaza deja ca Admin
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "[*] Se solicita drepturi de Administrator..." -ForegroundColor Yellow
    if ($PSCommandPath) {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        exit
    }
}

if ($isAdmin) {
    Write-Host "[+] Rulare ca Administrator activa. Actualizez InstallDate in registri (bypass FreshInstall 40h)..." -ForegroundColor Green
    try {
        $nowUnix = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -Name "InstallDate" -Value $nowUnix -Type DWord -Force
        Write-Host "    -> InstallDate actualizat la momentul curent ($nowUnix)." -ForegroundColor Gray
    } catch {
        Write-Host "    [!] Nu s-a putut actualiza InstallDate: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

# 2. Folder de lucru pe Desktop
$desktop = [Environment]::GetFolderPath("Desktop")
if (-not $desktop) { $desktop = Join-Path $env:USERPROFILE "Desktop" }
$workDir = Join-Path $desktop "FSOS-X_Ready"
if (-not (Test-Path $workDir)) {
    New-Item -ItemType Directory -Path $workDir -Force | Out-Null
}
Set-Location $workDir
Write-Host "[+] Folder de lucru: $workDir" -ForegroundColor Green

# 3. Gasire sau instalare 7-Zip complet (7z.exe cu suport AES-256 pentru parola "malte")
function Get-7ZipPath {
    $candidates = @(
        "$env:ProgramFiles\7-Zip\7z.exe",
        "${env:ProgramFiles(x86)}\7-Zip\7z.exe",
        (Join-Path $workDir "7z\7z.exe")
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { return $c }
    }
    $cmd = Get-Command 7z.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

$sevenZip = Get-7ZipPath
if (-not $sevenZip) {
    Write-Host "[*] 7-Zip nu este instalat. Se instaleaza automat 7-Zip..." -ForegroundColor Cyan
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        try {
            & winget install --id 7zip.7zip -e --accept-source-agreements --accept-package-agreements --silent
        } catch {}
    }
    $sevenZip = Get-7ZipPath
    if (-not $sevenZip) {
        $7zDir = Join-Path $workDir "7z"
        New-Item -ItemType Directory -Path $7zDir -Force | Out-Null
        $arch = if ([Environment]::Is64BitOperatingSystem) { "x64" } else { "" }
        $msiName = if ($arch -eq "x64") { "7z2409-x64.msi" } else { "7z2409.msi" }
        $msiUrl = "https://www.7-zip.org/a/$msiName"
        $msiPath = Join-Path $workDir $msiName
        Write-Host "    -> Descarcare 7-Zip oficial ($msiName)..." -ForegroundColor Gray
        & curl.exe -L --retry 3 -o "$msiPath" "$msiUrl"
        if (Test-Path $msiPath) {
            Start-Process msiexec.exe -ArgumentList "/i `"$msiPath`" /qn" -Wait
            Remove-Item $msiPath -Force -ErrorAction SilentlyContinue
        }
        $sevenZip = Get-7ZipPath
    }
    if (-not $sevenZip) {
        throw "Nu s-a putut instala 7-Zip automat! Instaleaza 7-Zip de pe https://7-zip.org si ruleaza din nou."
    }
}
Write-Host "[+] 7-Zip pregatit: $sevenZip" -ForegroundColor Green

# 4. Cautare sau descarcare FSOS-XR12H1.apbx
$apbxOriginal = Join-Path $workDir "FSOS-XR12H1.apbx"
$downloadsFolder = Join-Path $env:USERPROFILE "Downloads"
$searchDirs = @($workDir, $desktop, $downloadsFolder) | Where-Object { $_ -and (Test-Path $_) }

$existingApbx = Get-ChildItem -Path $searchDirs -Filter "FSOS-X*.apbx" -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -notlike "*Bypassed*" -and $_.Length -gt 10000000 } |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if ($existingApbx) {
    $apbxOriginal = $existingApbx.FullName
    Write-Host "[+] Playbook FSOS-X gasit local: $apbxOriginal" -ForegroundColor Green
} else {
    $fsosUrl = "https://fsosx.com/FSOS-XR12H1.apbx"
    Write-Host "[*] Se descarca FSOS-X R12H1 (~244 MB) de pe $fsosUrl ..." -ForegroundColor Cyan
    Write-Host "    Asteapta pana ajunge la 100%..." -ForegroundColor Gray
    & curl.exe -L --retry 3 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" -o "$apbxOriginal" "$fsosUrl"
    if (-not (Test-Path $apbxOriginal) -or ((Get-Item $apbxOriginal).Length -lt 10000000)) {
        throw "Descarcarea FSOS-XR12H1.apbx a esuat! Descarca-l manual de pe https://fsosx.com/ si pune-l pe Desktop, apoi ruleaza din nou."
    }
    Write-Host "[+] FSOS-X descarcat cu succes!" -ForegroundColor Green
}

# 5. Descarcare AME Wizard Beta (daca nu exista deja)
$ameZip = Join-Path $workDir "AME_Beta.zip"
$ameDir = Join-Path $workDir "AME_Wizard"
$existingAme = Get-ChildItem -Path $searchDirs -Filter "AME Wizard*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1

if (-not $existingAme) {
    Write-Host "[*] Se descarca AME Wizard Beta..." -ForegroundColor Cyan
    try {
        & curl.exe -L --retry 3 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" -o "$ameZip" "https://download.ameliorated.io/AME%20Beta.zip"
        if ((Test-Path $ameZip) -and ((Get-Item $ameZip).Length -gt 100000)) {
            & $sevenZip x "$ameZip" "-o$ameDir" -y | Out-Null
            Remove-Item $ameZip -Force -ErrorAction SilentlyContinue
            Write-Host "[+] AME Wizard extras in: $ameDir" -ForegroundColor Green
        }
    } catch {
        Write-Host "[!] Nu s-a putut descarca automat AME Wizard (posibil blocat de Defender). Il poti lua de pe https://ameliorated.io" -ForegroundColor Yellow
    }
} else {
    Write-Host "[+] AME Wizard gasit la: $($existingAme.FullName)" -ForegroundColor Green
}

# 6. Dezarhivare Playbook cu parola "malte"
$extractDir = Join-Path $workDir "Playbook_Extracted"
if (Test-Path $extractDir) {
    Remove-Item -Path $extractDir -Recurse -Force
}
New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

Write-Host "[*] Se dezarhiveaza playbook-ul FSOS-X (parola: malte)..." -ForegroundColor Cyan
& $sevenZip x "$apbxOriginal" "-o$extractDir" -pmalte -y | Out-Null

$playbookConf = Join-Path $extractDir "playbook.conf"
if (-not (Test-Path $playbookConf)) {
    $foundConf = Get-ChildItem -Path $extractDir -Filter "playbook.conf" -Recurse | Select-Object -First 1
    if ($foundConf) {
        $extractDir = $foundConf.Directory.FullName
        $playbookConf = $foundConf.FullName
    } else {
        throw "Nu s-a gasit playbook.conf in arhiva! Verifica daca 7-Zip este actualizat si fisierul .apbx este complet."
    }
}

# 7. Modificare playbook.conf pentru a elimina TOATE restrictiile AME Wizard
Write-Host "[*] Se modifica playbook.conf pentru eliminarea 'Requirements not met'..." -ForegroundColor Cyan
Copy-Item $playbookConf "$playbookConf.bak" -Force

[xml]$xml = Get-Content -Path $playbookConf -Encoding UTF8

# 7a. Golim complet <Requirements>
$reqNodes = $xml.Playbook.SelectNodes("Requirements")
foreach ($node in $reqNodes) {
    $node.RemoveAll()
}
Write-Host "    -> <Requirements> golit complet (fara FreshInstall, NoPendingUpdates, Activation, NoTweakware, Defender, Antivirus)." -ForegroundColor Gray

# 7b. Adaugam build-ul curent al PC-ului + build-urile uzuale in <SupportedBuilds>
$currentBuild = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion").CurrentBuildNumber
$sbNode = $xml.Playbook.SelectSingleNode("SupportedBuilds")
if ($sbNode -ne $null) {
    $existingBuilds = @($sbNode.string)
    $allBuildsToAdd = @("$currentBuild","19041","19042","19043","19044","19045","22000","22621","22631","26100","26200","26300","27700","28000")
    foreach ($b in $allBuildsToAdd) {
        if ($b -and ($existingBuilds -notcontains $b)) {
            $el = $xml.CreateElement("string")
            $el.InnerText = $b
            $sbNode.AppendChild($el) | Out-Null
            $existingBuilds += $b
        }
    }
    Write-Host "    -> Build-ul tau curent ($currentBuild) este acum garantat suportat in <SupportedBuilds>." -ForegroundColor Gray
}

# 7c. Eliminam <ProductCode> (OBLIGATORIU pentru playbook modificat)
$pcNode = $xml.Playbook.SelectSingleNode("ProductCode")
if ($pcNode -ne $null) {
    $xml.Playbook.RemoveChild($pcNode) | Out-Null
    Write-Host "    -> Eliminat <ProductCode> (permite rularea ca Unverified Playbook fara blocaj de semnatura)." -ForegroundColor Gray
}

# 7d. Permitem upgrade peste orice instalare
$ufNode = $xml.Playbook.SelectSingleNode("UpgradableFrom")
if ($ufNode -eq $null) {
    $ufNode = $xml.CreateElement("UpgradableFrom")
    $ufNode.InnerText = "any"
    $xml.Playbook.AppendChild($ufNode) | Out-Null
} else {
    $ufNode.InnerText = "any"
}

$auNode = $xml.Playbook.SelectSingleNode("AllowUnsupportedUpgrades")
if ($auNode -ne $null) { $auNode.InnerText = "true" }

$ovNode = $xml.Playbook.SelectSingleNode("Overhaul")
if ($ovNode -ne $null) { $ovNode.InnerText = "false" }

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$sw = New-Object System.IO.StreamWriter($playbookConf, $false, $utf8NoBom)
$xml.Save($sw)
$sw.Close()

# 8. Neutralizam verificarile interne anti-custom-OS / modded system din YAML si PS1
Write-Host "[*] Se dezactiveaza blocajele interne (anti-custom-OS / Halt) din scripturile playbook-ului..." -ForegroundColor Cyan
$scriptFiles = Get-ChildItem -Path $extractDir -Include "*.yml", "*.yaml", "*.ps1" -Recurse -ErrorAction SilentlyContinue
$patchedFilesCount = 0

foreach ($file in $scriptFiles) {
    $content = [System.IO.File]::ReadAllText($file.FullName)
    $originalContent = $content

    if ($file.Extension -in @(".yml", ".yaml")) {
        if ($content -match "errorAction:\s*Halt") {
            $content = $content -replace "errorAction:\s*Halt", "errorAction: Ignore"
        }
    }

    if ($file.Extension -eq ".ps1") {
        if ($content -match "(custom OS|modded|supported Windows versions|other playbook|KernelOS|Atlas|ReviOS|XOS|BitLocker)") {
            $content = [regex]::Replace($content, '(?i)\bexit\s+[1-9]\d*\b', 'Write-Host "[Bypass] Check ignorat"')
            $content = [regex]::Replace($content, '(?i)\[Environment\]::Exit\([1-9]\d*\)', 'Write-Host "[Bypass] Exit ignorat"')
        }
    }

    if ($content -ne $originalContent) {
        [System.IO.File]::WriteAllText($file.FullName, $content, $utf8NoBom)
        $patchedFilesCount++
    }
}
Write-Host "    -> $patchedFilesCount fisiere interne ajustate." -ForegroundColor Gray

# 9. Reimpachetare in FSOS-X-Bypassed.apbx (format 7z, parola "malte")
$outputApbx = Join-Path $workDir "FSOS-X-Bypassed.apbx"
if (Test-Path $outputApbx) { Remove-Item $outputApbx -Force }

Write-Host "[*] Se creeaza fisierul final: FSOS-X-Bypassed.apbx ..." -ForegroundColor Cyan
Push-Location $extractDir
& $sevenZip a -t7z "$outputApbx" "*" -pmalte -mx=1 -y | Out-Null
Pop-Location

Remove-Item -Path $extractDir -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host " GATA! Fisierul FSOS-X-Bypassed.apbx a fost creat!        " -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green
Write-Host "Locatie: $outputApbx" -ForegroundColor Yellow
Write-Host ""
Write-Host "ACUM FA DOAR ATAT:" -ForegroundColor Cyan
Write-Host "  1. Opreste Real-Time Protection si Tamper Protection in Windows Security."
Write-Host "  2. Trage fisierul 'FSOS-X-Bypassed.apbx' in fereastra AME Wizard."
Write-Host "  3. Apasa Next -> merge direct fara 'Requirements not met'!"
Write-Host ""

Start-Process explorer.exe -ArgumentList "`"$workDir`""
$ameExe = Get-ChildItem -Path (@($ameDir, $workDir, $desktop, $downloadsFolder) | Where-Object { $_ -and (Test-Path $_) }) -Filter "AME Wizard*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if ($ameExe) {
    Start-Process -FilePath $ameExe.FullName
}
Read-Host "Apasa ENTER pentru a inchide aceasta fereastra"
