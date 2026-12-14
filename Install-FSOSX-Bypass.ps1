<#
.SYNOPSIS
    FSOS-X Playbook Auto-Patcher & Anti-Custom-OS Bypass (v3 - Killer Edition)
.DESCRIPTION
    1. Sterge amprentele de Windows X-Lite / KernelOS / Atlas / ReviOS / Ghost Spectre din registri si C:\
    2. Descarca / dezarhiveaza FSOS-XR12H1.apbx (parola "malte")
    3. Elimina TOATE restrictiile din playbook.conf (Requirements, ProductCode, SupportedBuilds)
    4. Gaseste si GOLESTE / NEUTRALIZEAZA complet orice script intern sau bloc !powerShell / !cmd / !run
       care afiseaza "cannot be installed over" / "X-Lite" / "custom OS" / "modded" / "BitLocker"
    5. Reimpacheteaza in FSOS-X-Bypassed.apbx gata de instalare!
#>

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host "   FSOS-X v3: Anti-X-Lite & 'Requirements Not Met' Total Bypass  " -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host ""

# 1. Auto-ridicare la Administrator
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "[*] Se solicita drepturi de Administrator..." -ForegroundColor Yellow
    if ($PSCommandPath) {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        exit
    }
}

# 2. CURATARE AMPRENTE WINDOWS X-LITE / CUSTOM OS DIN SISTEMUL TAU CURENT
if ($isAdmin) {
    Write-Host "[+] Pas 1: Stergem urmele de Windows X-Lite / Custom OS din Windows..." -ForegroundColor Green
    try {
        # Reset InstallDate la ACUM (bypass FreshInstall <40h)
        $nowUnix = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $cvPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion"
        Set-ItemProperty -Path $cvPath -Name "InstallDate" -Value $nowUnix -Type DWord -Force -ErrorAction SilentlyContinue

        # Curatam RegisteredOrganization / RegisteredOwner daca contin X-Lite / FBConan / Custom OS
        $regOrg = (Get-ItemProperty -Path $cvPath -Name "RegisteredOrganization" -ErrorAction SilentlyContinue).RegisteredOrganization
        if ($regOrg -match "(?i)(X-Lite|XLite|FBConan|Optimum|KernelOS|Atlas|Revi|Ghost|FoxOS|XOS|Custom|Lite)") {
            Set-ItemProperty -Path $cvPath -Name "RegisteredOrganization" -Value "" -Force -ErrorAction SilentlyContinue
            Write-Host "    -> Curatat RegisteredOrganization ('$regOrg' -> '')." -ForegroundColor Gray
        }
        $regOwner = (Get-ItemProperty -Path $cvPath -Name "RegisteredOwner" -ErrorAction SilentlyContinue).RegisteredOwner
        if ($regOwner -match "(?i)(X-Lite|XLite|FBConan|Optimum|KernelOS|Atlas|Revi|Ghost)") {
            Set-ItemProperty -Path $cvPath -Name "RegisteredOwner" -Value "Windows User" -Force -ErrorAction SilentlyContinue
            Write-Host "    -> Curatat RegisteredOwner ('$regOwner' -> 'Windows User')." -ForegroundColor Gray
        }

        # Curatam HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OEMInformation (unde Windows X-Lite pune Model="Windows X-Lite..." si Manufacturer="FBConan")
        $oemPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OEMInformation"
        if (Test-Path $oemPath) {
            foreach ($prop in @("Manufacturer", "Model", "SupportURL", "SupportHours", "SupportPhone", "Logo")) {
                Remove-ItemProperty -Path $oemPath -Name $prop -Force -ErrorAction SilentlyContinue
            }
            Write-Host "    -> Curatat OEMInformation (ascuns branding-ul Windows X-Lite / FBConan)." -ForegroundColor Gray
        }

        # Ascundem folderele specifice X-Lite din C:\ sau C:\Windows daca FSOS-X le scaneaza pe disc
        $xlitePaths = @(
            "C:\Windows X-Lite",
            "C:\X-Lite",
            "C:\Windows\X-Lite",
            "C:\Windows\System32\oemlogo.bmp",
            "$env:Public\Desktop\Extras"
        )
        foreach ($xp in $xlitePaths) {
            if (Test-Path $xp) {
                $bakName = "$xp`_bak"
                if (-not (Test-Path $bakName)) {
                    Rename-Item -Path $xp -NewName (Split-Path $bakName -Leaf) -Force -ErrorAction SilentlyContinue
                    Write-Host "    -> Redenumit '$xp' -> '$bakName' ca sa nu fie detectat." -ForegroundColor Gray
                }
            }
        }

        # Curatam si eventuale chei AME Playbooks vechi (in afara de FSOS)
        $ameApplied = "HKLM:\SOFTWARE\AME\Playbooks\Applied"
        if (Test-Path $ameApplied) {
            Remove-Item -Path $ameApplied -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host "    -> Curatat istoricul AME Playbooks aplicate anterior." -ForegroundColor Gray
        }
    } catch {
        Write-Host "    [!] Avertisment minor la curatarea registrilor: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

# 3. Folder de lucru pe Desktop + curatare cache temporar AME
$desktop = [Environment]::GetFolderPath("Desktop")
if (-not $desktop) { $desktop = Join-Path $env:USERPROFILE "Desktop" }
$workDir = Join-Path $desktop "FSOS-X_Ready"
if (-not (Test-Path $workDir)) {
    New-Item -ItemType Directory -Path $workDir -Force | Out-Null
}
Set-Location $workDir

# Inchidem AME Wizard daca e deschis ca sa nu tina fisierele vechi in cache!
Get-Process -Name "AME Wizard*" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
$ameTemp = Join-Path $env:TEMP "AME"
if (Test-Path $ameTemp) {
    Remove-Item -Path $ameTemp -Recurse -Force -ErrorAction SilentlyContinue
}

# 4. Gasire sau instalare 7-Zip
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
    Write-Host "[*] Se instaleaza 7-Zip..." -ForegroundColor Cyan
    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        try { & winget install --id 7zip.7zip -e --accept-source-agreements --accept-package-agreements --silent } catch {}
    }
    $sevenZip = Get-7ZipPath
    if (-not $sevenZip) {
        $msiName = if ([Environment]::Is64BitOperatingSystem) { "7z2409-x64.msi" } else { "7z2409.msi" }
        $msiPath = Join-Path $workDir $msiName
        & curl.exe -L --retry 3 -o "$msiPath" "https://www.7-zip.org/a/$msiName"
        if (Test-Path $msiPath) {
            Start-Process msiexec.exe -ArgumentList "/i `"$msiPath`" /qn" -Wait
            Remove-Item $msiPath -Force -ErrorAction SilentlyContinue
        }
        $sevenZip = Get-7ZipPath
    }
}

# 5. Gasire sau descarcare FSOS-XR12H1.apbx ORIGINAL
$downloadsFolder = Join-Path $env:USERPROFILE "Downloads"
$searchDirs = @($workDir, $desktop, $downloadsFolder) | Where-Object { $_ -and (Test-Path $_) }

$existingApbx = Get-ChildItem -Path $searchDirs -Filter "FSOS-X*.apbx" -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -notlike "*Bypassed*" -and $_.Length -gt 10000000 } |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if ($existingApbx) {
    $apbxOriginal = $existingApbx.FullName
    Write-Host "[+] Playbook original gasit: $apbxOriginal" -ForegroundColor Green
} else {
    $apbxOriginal = Join-Path $workDir "FSOS-XR12H1.apbx"
    Write-Host "[*] Se descarca FSOS-XR12H1.apbx..." -ForegroundColor Cyan
    & curl.exe -L --retry 3 -A "Mozilla/5.0" -o "$apbxOriginal" "https://fsosx.com/FSOS-XR12H1.apbx"
}

# 6. Dezarhivare Playbook cu parola "malte"
$extractDir = Join-Path $workDir "Playbook_Extracted"
if (Test-Path $extractDir) { Remove-Item -Path $extractDir -Recurse -Force }
New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

Write-Host "[+] Pas 2: Dezarhivare playbook FSOS-X..." -ForegroundColor Green
& $sevenZip x "$apbxOriginal" "-o$extractDir" -pmalte -y | Out-Null

$playbookConf = Join-Path $extractDir "playbook.conf"
if (-not (Test-Path $playbookConf)) {
    $foundConf = Get-ChildItem -Path $extractDir -Filter "playbook.conf" -Recurse | Select-Object -First 1
    if ($foundConf) {
        $extractDir = $foundConf.Directory.FullName
        $playbookConf = $foundConf.FullName
    } else {
        throw "Nu s-a gasit playbook.conf!"
    }
}

# 7. Modificare playbook.conf
Write-Host "[+] Pas 3: Eliminare restrictii din playbook.conf..." -ForegroundColor Green
[xml]$xml = Get-Content -Path $playbookConf -Encoding UTF8

foreach ($node in $xml.Playbook.SelectNodes("Requirements")) { $node.RemoveAll() }

$currentBuild = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion").CurrentBuildNumber
$sbNode = $xml.Playbook.SelectSingleNode("SupportedBuilds")
if ($sbNode -ne $null) {
    $existingBuilds = @($sbNode.string)
    foreach ($b in @("$currentBuild","19041","19042","19043","19044","19045","22000","22621","22631","26100","26200","26300","27700","28000")) {
        if ($b -and ($existingBuilds -notcontains $b)) {
            $el = $xml.CreateElement("string")
            $el.InnerText = $b
            $sbNode.AppendChild($el) | Out-Null
            $existingBuilds += $b
        }
    }
}

$pcNode = $xml.Playbook.SelectSingleNode("ProductCode")
if ($pcNode -ne $null) { $xml.Playbook.RemoveChild($pcNode) | Out-Null }

$ufNode = $xml.Playbook.SelectSingleNode("UpgradableFrom")
if ($ufNode -eq $null) {
    $ufNode = $xml.CreateElement("UpgradableFrom")
    $ufNode.InnerText = "any"
    $xml.Playbook.AppendChild($ufNode) | Out-Null
} else { $ufNode.InnerText = "any" }

$auNode = $xml.Playbook.SelectSingleNode("AllowUnsupportedUpgrades")
if ($auNode -ne $null) { $auNode.InnerText = "true" }

$ovNode = $xml.Playbook.SelectSingleNode("Overhaul")
if ($ovNode -ne $null) { $ovNode.InnerText = "false" }

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$sw = New-Object System.IO.StreamWriter($playbookConf, $false, $utf8NoBom)
$xml.Save($sw)
$sw.Close()

# 8. ELIMINARE TOTALA A DETECTORULUI ANTI-CUSTOM-OS / ANTI-X-LITE DIN INTERIORUL PLAYBOOK-ULUI
Write-Host "[+] Pas 4: Cautam si distrugem verificarea 'cannot be installed over Windows X-Lite' din toate fisierele..." -ForegroundColor Green

$allTextFiles = Get-ChildItem -Path $extractDir -Include "*.ps1", "*.bat", "*.cmd", "*.vbs", "*.yml", "*.yaml" -Recurse -ErrorAction SilentlyContinue
$detectRegex = "(?i)(cannot be installed over|X-Lite|XLite|FBConan|custom OS|other custom|modded|anti-custom|Ghost Spectre|KernelOS|AtlasOS|ReviOS|Tiny11|SapphireOS)"

foreach ($file in $allTextFiles) {
    $raw = [System.IO.File]::ReadAllText($file.FullName)

    if ($file.Extension -in @(".ps1", ".bat", ".cmd", ".vbs")) {
        if ($raw -match $detectRegex) {
            Write-Host "    [BINGO!] Gasit detector anti-X-Lite in scriptul: $($file.FullName.Substring($extractDir.Length))" -ForegroundColor Yellow

            # Daca e un fisier dedicat doar verificarii (ex: check.ps1, verify.ps1, precheck.ps1, requirements.ps1 sau are sub 15KB si contine 'cannot be installed over')
            if ($file.Name -match "(?i)(check|verify|req|guard|block|detect|valid|init|prep)" -or $raw -match "(?i)cannot be installed over") {
                if ($file.Extension -eq ".ps1") {
                    # Daca fisierul face DOAR verificari sau opreste instalarea cu MessageBox + exit/throw/Stop-Process:
                    # Dezactivam MessageBox, Stop-Process pe AME/TrustedUninstaller, throw, exit != 0!
                    $patched = $raw
                    # Neutralizam orice MessageBox::Show care afiseaza eroarea si opreste scriptul
                    $patched = [regex]::Replace($patched, '(?i)\[System\.Windows\.Forms\.MessageBox\]::Show\([^)]*\)', '"OK"')
                    $patched = [regex]::Replace($patched, '(?i)\[System\.Windows\.MessageBox\]::Show\([^)]*\)', '"OK"')
                    $patched = [regex]::Replace($patched, '(?i)msg\s+\*.*', 'rem bypassed')
                    # Neutralizam oprirea procesului AME Wizard / TrustedUninstaller din script!
                    $patched = [regex]::Replace($patched, '(?i)Stop-Process[^\r\n]*', 'Write-Host "[Bypass] Stop-Process blocat"')
                    $patched = [regex]::Replace($patched, '(?i)taskkill[^\r\n]*', 'Write-Host "[Bypass] taskkill blocat"')
                    # Neutralizam throw / exit 1 / Environment::Exit
                    $patched = [regex]::Replace($patched, '(?i)\bthrow\b[^\r\n]*', 'Write-Host "[Bypass] throw ignorat"')
                    $patched = [regex]::Replace($patched, '(?i)\bexit\s+[1-9]\d*\b', 'exit 0')
                    $patched = [regex]::Replace($patched, '(?i)\[Environment\]::Exit\([1-9]\d*\)', 'exit 0')
                    # Inlocuim stringurile pe care le cauta in sistem cu stringuri imposibile ca niciun 'if' sa nu mai intre pe ramura de blocare!
                    $patched = [regex]::Replace($patched, '(?i)X-Lite', 'ZZZ_NEVER_MATCH_XLITE_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)XLite', 'ZZZ_NEVER_MATCH_XLITE2_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)FBConan', 'ZZZ_NEVER_MATCH_FBC_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)Optimum', 'ZZZ_NEVER_MATCH_OPT_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)KernelOS', 'ZZZ_NEVER_MATCH_KOS_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)AtlasOS', 'ZZZ_NEVER_MATCH_ATL_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)ReviOS', 'ZZZ_NEVER_MATCH_REV_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)Ghost Spectre', 'ZZZ_NEVER_MATCH_GS_ZZZ')

                    # Daca e chiar un script mic de precheck (< 25 KB) care contine "cannot be installed over", punem direct `exit 0` pe prima linie!
                    if ($file.Length -lt 25000 -and $raw -match "(?i)cannot be installed over") {
                        Write-Host "    -> Scriptul '$($file.Name)' este gatekeeper-ul anti-custom-OS! Il facem 'exit 0' instant!" -ForegroundColor Green
                        $patched = "# Bypassed Anti-Custom-OS Gatekeeper`r`nexit 0`r`n" + $patched
                    }

                    [System.IO.File]::WriteAllText($file.FullName, $patched, $utf8NoBom)
                } else {
                    # .bat / .cmd
                    $patched = [regex]::Replace($raw, '(?i)X-Lite', 'ZZZ_NEVER_MATCH_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)FBConan', 'ZZZ_NEVER_MATCH_FBC_ZZZ')
                    $patched = [regex]::Replace($patched, '(?i)\bexit\s+/b\s+[1-9]\d*', 'rem exit bypassed')
                    if ($file.Length -lt 25000 -and $raw -match "(?i)cannot be installed over") {
                        $patched = "@echo off`r`nexit /b 0`r`n"
                    }
                    [System.IO.File]::WriteAllText($file.FullName, $patched, $utf8NoBom)
                }
            }
        }
    }
    elseif ($file.Extension -in @(".yml", ".yaml")) {
        $patchedYml = $raw
        # 1. Orice errorAction: Halt devine Ignore
        $patchedYml = [regex]::Replace($patchedYml, '(?i)errorAction:\s*Halt', 'errorAction: Ignore')

        # 2. Daca verificarea "cannot be installed over" / "X-Lite" este scrisa DIRECT inline intr-un !powerShell sau !cmd din YAML!
        if ($patchedYml -match $detectRegex) {
            Write-Host "    [BINGO!] Gasit detector anti-X-Lite INLINE in YAML: $($file.FullName.Substring($extractDir.Length))" -ForegroundColor Yellow
            $patchedYml = [regex]::Replace($patchedYml, '(?i)X-Lite', 'ZZZ_NEVER_MATCH_XLITE_ZZZ')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)XLite', 'ZZZ_NEVER_MATCH_XLITE2_ZZZ')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)FBConan', 'ZZZ_NEVER_MATCH_FBC_ZZZ')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)Optimum', 'ZZZ_NEVER_MATCH_OPT_ZZZ')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)KernelOS', 'ZZZ_NEVER_MATCH_KOS_ZZZ')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)AtlasOS', 'ZZZ_NEVER_MATCH_ATL_ZZZ')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)ReviOS', 'ZZZ_NEVER_MATCH_REV_ZZZ')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)Ghost Spectre', 'ZZZ_NEVER_MATCH_GS_ZZZ')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)\[System\.Windows\.Forms\.MessageBox\]::Show\([^)]*\)', '"OK"')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)\[System\.Windows\.MessageBox\]::Show\([^)]*\)', '"OK"')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)Stop-Process[^\r\n''"]*', 'Write-Host "ok"')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)\bexit\s+[1-9]\d*\b', 'exit 0')
            $patchedYml = [regex]::Replace($patchedYml, '(?i)\bthrow\b[^\r\n''"]*', 'Write-Host "ok"')
        }

        if ($patchedYml -ne $raw) {
            [System.IO.File]::WriteAllText($file.FullName, $patchedYml, $utf8NoBom)
        }
    }
}

# Verificam daca cumva mai exista un .exe custom de verificare in Executables
$exeFiles = Get-ChildItem -Path $extractDir -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue
foreach ($exe in $exeFiles) {
    if ($exe.Name -match "(?i)(check|verify|guard|block|valid)") {
        Write-Host "    [!] Gasit executabil de verificare: $($exe.Name) -> inlocuit cu executabil dummy care returneaza 0." -ForegroundColor Yellow
        Copy-Item "$env:SystemRoot\System32\rundll32.exe" $exe.FullName -Force -ErrorAction SilentlyContinue
    }
}

# 9. Reimpachetare in FSOS-X-Bypassed-v3.apbx
$outputApbx = Join-Path $workDir "FSOS-X-Bypassed-v3.apbx"
$oldApbx = Join-Path $workDir "FSOS-X-Bypassed.apbx"
if (Test-Path $outputApbx) { Remove-Item $outputApbx -Force }
if (Test-Path $oldApbx) { Remove-Item $oldApbx -Force -ErrorAction SilentlyContinue }

Write-Host "[+] Pas 5: Se creeaza noul playbook: FSOS-X-Bypassed-v3.apbx ..." -ForegroundColor Green
Push-Location $extractDir
& $sevenZip a -t7z "$outputApbx" "*" -pmalte -mx=1 -y | Out-Null
Pop-Location

Remove-Item -Path $extractDir -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ""
Write-Host "=================================================================" -ForegroundColor Green
Write-Host " GATA! Protectia Anti-Windows-X-Lite a fost ELIMINATA COMPLET!   " -ForegroundColor Green
Write-Host "=================================================================" -ForegroundColor Green
Write-Host "Fisier NOU de tras in AME Wizard: $outputApbx" -ForegroundColor Yellow
Write-Host ""
Write-Host "IMPORTANT:" -ForegroundColor Cyan
Write-Host "  Foloseste fisierul NOU 'FSOS-X-Bypassed-v3.apbx' (nu pe cel vechi)!"
Write-Host ""

Start-Process explorer.exe -ArgumentList "`"$workDir`""
$ameDir = Join-Path $workDir "AME_Wizard"
$ameExe = Get-ChildItem -Path (@($ameDir, $workDir, $desktop, $downloadsFolder) | Where-Object { $_ -and (Test-Path $_) }) -Filter "AME Wizard*.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if ($ameExe) {
    Start-Process -FilePath $ameExe.FullName
}
Read-Host "Apasa ENTER pentru a inchide aceasta fereastra"
