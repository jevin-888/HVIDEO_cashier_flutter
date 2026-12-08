param(
    [string]$FlutterPath = 'D:\dev\flutter\bin\flutter.bat'
)

$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath($PSScriptRoot)
$buildRoot = Join-Path $projectRoot 'build\windows\x64'
$releaseRoot = Join-Path $buildRoot 'runner\Release'

if (-not (Test-Path -LiteralPath $FlutterPath -PathType Leaf)) {
    throw "Flutter not found: $FlutterPath. Pass -FlutterPath with your SDK path."
}

$nugetPath = Join-Path $buildRoot 'nuget.exe'
if (-not (Test-Path -LiteralPath $nugetPath -PathType Leaf)) {
    throw "NuGet CLI is missing: $nugetPath. Place the verified domestic NuGet CLI there before building."
}
$expectedNugetHash = '852b71cc8c8c2d40d09ea49d321ff56fd2397b9d6ea9f96e532530307bbbafd3'
$actualNugetHash = (Get-FileHash -LiteralPath $nugetPath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualNugetHash -ne $expectedNugetHash) {
    throw "NuGet CLI SHA-256 mismatch: $nugetPath"
}
$env:PATH = "$buildRoot;$env:PATH"
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'

Push-Location -LiteralPath $projectRoot
try {
    & $FlutterPath build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "Release build failed (exit code $LASTEXITCODE)."
    }

    # Use the selected compiler's redistributable CRT, never DLLs from System32
    # or Debug_NonRedist. App-local x64 CRT permits deployment to clean PCs.
    $cmakeCache = Get-Content -LiteralPath (Join-Path $buildRoot 'CMakeCache.txt')
    $instanceLine = $cmakeCache | Where-Object { $_ -match '^CMAKE_GENERATOR_INSTANCE:INTERNAL=' } | Select-Object -First 1
    if (-not $instanceLine) { throw 'Cannot identify the Visual Studio instance used for this build.' }
    $visualStudioRoot = ($instanceLine -split '=', 2)[1]
    $redistVersion = (Get-Content -LiteralPath (Join-Path $visualStudioRoot 'VC\Auxiliary\Build\Microsoft.VCRedistVersion.default.txt') -Raw).Trim()
    $redistX64 = Join-Path $visualStudioRoot "VC\Redist\MSVC\$redistVersion\x64"
    $crtDirectories = @(Get-ChildItem -LiteralPath $redistX64 -Directory -Filter 'Microsoft.VC*.CRT')
    if ($crtDirectories.Count -ne 1) { throw "Expected one redistributable x64 CRT directory: $redistX64" }
    $crtFiles = @(Get-ChildItem -LiteralPath $crtDirectories[0].FullName -File -Filter '*.dll')
    if ($crtFiles.Count -eq 0) { throw 'No redistributable CRT DLLs found.' }
    foreach ($crt in $crtFiles) {
        $target = Join-Path $releaseRoot $crt.Name
        Copy-Item -LiteralPath $crt.FullName -Destination $target -Force
        if ((Get-FileHash -LiteralPath $crt.FullName).Hash -ne (Get-FileHash -LiteralPath $target).Hash) {
            throw "CRT copy mismatch: $($crt.Name)"
        }
    }
    Write-Host "Bundled Microsoft x64 CRT $redistVersion ($($crtFiles.Count) files)."

    # Preserve an existing installation's manual address during rebuilds.
    $iniPath = Join-Path $releaseRoot 'config.ini'
    if (-not (Test-Path -LiteralPath $iniPath)) {
        Copy-Item -LiteralPath (Join-Path $projectRoot 'config.ini') -Destination $iniPath
    }

    foreach ($required in @('hvideo_cashier.exe', 'flutter_windows.dll', 'webview_windows_plugin.dll', 'WebView2Loader.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll', 'data\app.so', 'data\icudtl.dat', 'speech\espeak-ng.exe', 'speech\espeak-ng-1.52.0-source.zip', 'speech\COPYING', 'speech\espeak-ng-data\phondata', 'speech\espeak-ng-data\cmn_dict', 'speech\espeak-ng-data\en_dict', 'speech\espeak-ng-data\id_dict', 'speech\espeak-ng-data\vi_dict', 'speech\espeak-ng-data\th_dict')) {
        if (-not (Test-Path -LiteralPath (Join-Path $releaseRoot $required) -PathType Leaf)) {
            throw "Release bundle is incomplete: $required"
        }
    }

    # Only remove generated Debug/Profile directories inside this project's build tree.
    $buildPrefix = $buildRoot.TrimEnd('\') + '\'
    $obsolete = @(Get-ChildItem -LiteralPath $buildRoot -Directory -Recurse |
        Where-Object { $_.Name -in @('Debug', 'Profile') } |
        Sort-Object { $_.FullName.Length } -Descending)
    foreach ($directory in $obsolete) {
        $target = [System.IO.Path]::GetFullPath($directory.FullName)
        if (-not $target.StartsWith($buildPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Cleanup path is outside the build tree: $target"
        }
        # Refuse junctions/symlinks so cleanup cannot follow a redirected path.
        $cursor = Get-Item -LiteralPath $target
        while ($null -ne $cursor -and $cursor.FullName.Length -ge $projectRoot.Length) {
            if ($cursor.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                throw "Cleanup path contains a link: $($cursor.FullName)"
            }
            $cursor = $cursor.Parent
        }
        $links = @(Get-ChildItem -LiteralPath $target -Force -Recurse |
            Where-Object { $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint })
        if ($links.Count -gt 0) {
            throw "Cleanup directory contains links: $target"
        }
        Remove-Item -LiteralPath $target -Recurse -Force
        Write-Host "Removed: $target"
    }

    $executables = @(Get-ChildItem -LiteralPath $projectRoot -Filter hvideo_cashier.exe -File -Recurse)
    if ($executables.Count -ne 1 -or $executables[0].FullName -ne (Join-Path $releaseRoot 'hvideo_cashier.exe')) {
        throw 'Unexpected cashier executable outside the canonical Release bundle. Inspect before distributing.'
    }

    # Package the complete runtime in the same canonical directory. Never zip a
    # previous archive into itself or create another unpacked application copy.
    $archivePath = Join-Path $releaseRoot 'HVideo-Cashier-Windows-x64.zip'
    $archiveTemp = $archivePath + '.tmp'
    $bundleFiles = @(Get-ChildItem -LiteralPath $releaseRoot -File -Recurse |
        Where-Object {
            $_.FullName -ne $archivePath -and $_.FullName -ne $archiveTemp -and
            ($_.Extension -ne '.zip' -or $_.DirectoryName -ne $releaseRoot) -and
            -not $_.FullName.StartsWith((Join-Path $releaseRoot 'logs') + '\', [System.StringComparison]::OrdinalIgnoreCase)
        })
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archiveStream = [System.IO.File]::Open($archiveTemp, [System.IO.FileMode]::Create)
    $archive = [System.IO.Compression.ZipArchive]::new($archiveStream, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $bundleFiles) {
            $entryName = $file.FullName.Substring($releaseRoot.Length + 1).Replace('\', '/')
            # Ship a blank template, never the local server address/config.
            $sourcePath = if ($file.FullName -eq $iniPath) { Join-Path $projectRoot 'config.ini' } else { $file.FullName }
            [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $sourcePath, $entryName, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
        }
    } finally {
        $archive.Dispose()
        $archiveStream.Dispose()
    }
    # Check every archived byte against the release files without unpacking a
    # second executable. A truncated or incomplete copy must fail the build.
    $archive = [System.IO.Compression.ZipFile]::OpenRead($archiveTemp)
    try {
        if ($archive.Entries.Count -ne $bundleFiles.Count) { throw 'Archive file count mismatch.' }
        foreach ($file in $bundleFiles) {
            $entryName = $file.FullName.Substring($releaseRoot.Length + 1).Replace('\', '/')
            $entry = $archive.GetEntry($entryName)
            $sourceFile = if ($file.FullName -eq $iniPath) { Get-Item -LiteralPath (Join-Path $projectRoot 'config.ini') } else { $file }
            if ($null -eq $entry -or $entry.Length -ne $sourceFile.Length) { throw "Archive entry missing or truncated: $entryName" }
            $entryStream = $entry.Open()
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try {
                $actual = [BitConverter]::ToString($sha.ComputeHash($entryStream)).Replace('-', '')
                if ($actual -ne (Get-FileHash -LiteralPath $sourceFile.FullName -Algorithm SHA256).Hash) {
                    throw "Archive checksum mismatch: $entryName"
                }
            } finally { $sha.Dispose(); $entryStream.Dispose() }
        }
    } finally { $archive.Dispose() }
    # Replace the verified ZIP atomically. Move-Item -Force can fail when the
    # destination already exists on Windows, leaving the old package in place.
    if ([System.IO.File]::Exists($archivePath)) {
        [System.IO.File]::Replace($archiveTemp, $archivePath, [NullString]::Value)
    } else {
        [System.IO.File]::Move($archiveTemp, $archivePath)
    }
    Write-Host "Verified complete archive ($($bundleFiles.Count) files): $archivePath"
    Write-Host "Release bundle: $releaseRoot"
} finally {
    Pop-Location
}
