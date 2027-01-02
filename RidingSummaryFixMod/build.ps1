$ErrorActionPreference = 'Stop'

$projRoot = $PSScriptRoot
$gameDir = 'D:\寶可夢工作\game\.minecraft'
$verModsDir = Join-Path $gameDir 'versions\Lets go cobblemon master [6.1]\mods'
$loaderJar = Join-Path $gameDir 'libraries\net\fabricmc\fabric-loader\0.19.1\fabric-loader-0.19.1.jar'
$mixinJar = Join-Path $gameDir 'libraries\net\fabricmc\sponge-mixin\0.17.1+mixin.0.8.7\sponge-mixin-0.17.1+mixin.0.8.7.jar'
$asmJar = Join-Path $gameDir 'libraries\org\ow2\asm\asm\9.9\asm-9.9.jar'
$asmTreeJar = Join-Path $gameDir 'libraries\org\ow2\asm\asm-tree\9.9\asm-tree-9.9.jar'
$cobblemonJar = Join-Path $verModsDir '[宝可梦-本体]Cobblemon-fabric-1.8.4+1.21.1.jar'
$outJar = 'D:\寶可夢工作\05_成品區\cobblemon-riding-summary-fix.jar'

foreach ($req in @($loaderJar, $mixinJar, $asmJar, $asmTreeJar, $cobblemonJar)) {
    if (-not (Test-Path -LiteralPath $req)) { throw "Missing required file: $req" }
}

# Locate JDK 21+ javac.exe (check game java, JAVA_HOME, ~/.gradle/jdks, PATH)
$javacExe = $null
$jdkCandidates = @(
    (Join-Path $gameDir 'versions\Lets go cobblemon master [6.1]\java\bin\javac.exe')
)
if ($env:JAVA_HOME) { $jdkCandidates += (Join-Path $env:JAVA_HOME 'bin\javac.exe') }
$gradleJdks = Join-Path $env:USERPROFILE '.gradle\jdks'
if (Test-Path -LiteralPath $gradleJdks) {
    Get-ChildItem -LiteralPath $gradleJdks -Filter 'javac.exe' -Recurse -Depth 3 -ErrorAction SilentlyContinue | ForEach-Object {
        $jdkCandidates += $_.FullName
    }
}
$pathJavac = Get-Command javac.exe -ErrorAction SilentlyContinue
if ($pathJavac) { $jdkCandidates += $pathJavac.Source }

foreach ($cand in $jdkCandidates) {
    if (Test-Path -LiteralPath $cand) {
        $vStr = (& $cand -version 2>&1 | Out-String).Trim()
        if ($vStr -match 'javac\s+(\d+)' -and [int]$Matches[1] -ge 21) {
            $javacExe = $cand
            Write-Host "Using $vStr at $javacExe"
            break
        }
    }
}
if (-not $javacExe) { throw "Cannot find JDK 21+ javac.exe (required for Minecraft 1.21.1 / Cobblemon 1.8.4)." }

$work = Join-Path $env:TEMP ('cobblemon_riding_fix_build_' + [System.Guid]::NewGuid().ToString('N'))
$cpDir = Join-Path $work 'cp'
$stubClasses = Join-Path $work 'stub-classes'
$modClasses = Join-Path $work 'mod-classes'
$stageDir = Join-Path $work 'stage'
New-Item -ItemType Directory -Path $cpDir, $stubClasses, $modClasses, $stageDir -Force | Out-Null

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

try {
    $cpLoader = Join-Path $cpDir 'fabric-loader.jar'
    $cpMixin = Join-Path $cpDir 'sponge-mixin.jar'
    $cpAsm = Join-Path $cpDir 'asm.jar'
    $cpAsmTree = Join-Path $cpDir 'asm-tree.jar'
    $cpCob = Join-Path $cpDir 'cobblemon.jar'

    Copy-Item -LiteralPath $loaderJar -Destination $cpLoader -Force
    Copy-Item -LiteralPath $mixinJar -Destination $cpMixin -Force
    Copy-Item -LiteralPath $asmJar -Destination $cpAsm -Force
    Copy-Item -LiteralPath $asmTreeJar -Destination $cpAsmTree -Force
    Copy-Item -LiteralPath $cobblemonJar -Destination $cpCob -Force

    $extraJars = @()
    $flkJar = Get-ChildItem -LiteralPath $verModsDir -Filter '*fabric-language-kotlin*.jar' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($flkJar) {
        $z = [System.IO.Compression.ZipFile]::OpenRead($flkJar.FullName)
        try {
            $ktEntry = $z.Entries | Where-Object { $_.FullName -like 'META-INF/jars/kotlin-stdlib-*.jar' -and $_.FullName -notlike '*jdk*' } | Select-Object -First 1
            if ($ktEntry) {
                $ktOut = Join-Path $cpDir 'kotlin-stdlib.jar'
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($ktEntry, $ktOut, $true)
                $extraJars += $ktOut
            }
        } finally {
            $z.Dispose()
        }
    }

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'

    # 1. Compile Intermediary stubs (compile-time only, NEVER packaged)
    $stubFiles = @(Get-ChildItem -LiteralPath (Join-Path $projRoot 'stubs') -Recurse -Filter '*.java' | ForEach-Object { $_.FullName })
    & $javacExe -proc:none --release 21 -encoding UTF-8 -d $stubClasses @stubFiles 2>&1 | Out-String | Write-Host
    if ($LASTEXITCODE -ne 0) { $ErrorActionPreference = $prevEap; throw "Failed to compile stubs (exit $LASTEXITCODE)" }

    # 2. Compile mod sources
    $cpList = @($stubClasses, $cpCob, $cpLoader, $cpMixin, $cpAsm, $cpAsmTree) + $extraJars
    $cp = $cpList -join ';'
    $srcFiles = @(Get-ChildItem -LiteralPath (Join-Path $projRoot 'src\main\java') -Recurse -Filter '*.java' | ForEach-Object { $_.FullName })
    & $javacExe -proc:none --release 21 -encoding UTF-8 -cp $cp -d $modClasses @srcFiles 2>&1 | Out-String | Write-Host
    $modExit = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($modExit -ne 0) { throw "Failed to compile RidingSummaryFixMod sources (exit $modExit)" }
    Write-Host "Compiled $($srcFiles.Count) source files OK."

    # 3. Stage ONLY com/ classes (NO net/minecraft stubs!), resources, and MANIFEST.MF
    Copy-Item -LiteralPath (Join-Path $modClasses 'com') -Destination (Join-Path $stageDir 'com') -Recurse -Force
    $resRoot = Join-Path $projRoot 'src\main\resources'
    Get-ChildItem -LiteralPath $resRoot -Force | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $stageDir $_.Name) -Recurse -Force
    }
    $metaInf = Join-Path $stageDir 'META-INF'
    New-Item -ItemType Directory -Path $metaInf -Force | Out-Null
    $manifestText = "Manifest-Version: 1.0`r`nFabric-Loom-Version: manual-intermediary`r`n`r`n"
    [System.IO.File]::WriteAllText((Join-Path $metaInf 'MANIFEST.MF'), $manifestText, [System.Text.Encoding]::ASCII)

    # 4. Pack JAR with strict forward-slash entry names
    $outParent = Split-Path -Parent $outJar
    if (-not (Test-Path -LiteralPath $outParent)) {
        New-Item -ItemType Directory -Path $outParent -Force | Out-Null
    }
    if (Test-Path -LiteralPath $outJar) {
        Remove-Item -LiteralPath $outJar -Force
    }

    $fs = [System.IO.File]::Open($outJar, [System.IO.FileMode]::Create)
    $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        $stageFull = (Get-Item -LiteralPath $stageDir).FullName.TrimEnd('\')
        $files = Get-ChildItem -LiteralPath $stageDir -Recurse -File | Sort-Object FullName
        foreach ($f in $files) {
            $rel = $f.FullName.Substring($stageFull.Length + 1).Replace('\', '/')
            $entry = $zip.CreateEntry($rel, [System.IO.Compression.CompressionLevel]::Optimal)
            $inStream = [System.IO.File]::OpenRead($f.FullName)
            $outStream = $entry.Open()
            try {
                $inStream.CopyTo($outStream)
            } finally {
                $outStream.Dispose()
                $inStream.Dispose()
            }
        }
    } finally {
        $zip.Dispose()
        $fs.Dispose()
    }

    # 5. Safety check: ensure zero net/minecraft stub classes leaked into JAR
    $checkZip = [System.IO.Compression.ZipFile]::OpenRead($outJar)
    try {
        $leaks = $checkZip.Entries | Where-Object { $_.FullName -like 'net/minecraft/*' }
        if ($leaks) { throw "Stub classes leaked into JAR: $($leaks.FullName -join ', ')" }
    } finally {
        $checkZip.Dispose()
    }

    $info = Get-Item -LiteralPath $outJar
    $sha = (Get-FileHash -LiteralPath $outJar -Algorithm SHA256).Hash.ToLower()
    Write-Host "BUILD OK: $($info.FullName)"
    Write-Host "Size: $($info.Length) bytes"
    Write-Host "SHA-256: $sha"
} finally {
    if (Test-Path -LiteralPath $work) {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}
