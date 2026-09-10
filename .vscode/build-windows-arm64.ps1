param(
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion,
    [ValidateSet('MT', 'MD')]
    [string]$RuntimeLibrary = 'MT'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-VersionDirectory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [ref]$ParsedVersion
    )

    $candidate = $null
    if ([version]::TryParse($Name, [ref]$candidate)) {
        $ParsedVersion.Value = $candidate
        return $true
    }

    return $false
}

function Get-ValidatedToolsetDirectory {
    param(
        [string]$RequestedRoot,
        [string]$CrtLibraryName
    )

    if ($RequestedRoot) {
        if (-not (Test-Path -LiteralPath $RequestedRoot -PathType Container)) {
            throw "Visual Studio root not found: $RequestedRoot"
        }
        $visualStudioDirectories = @((Resolve-Path -LiteralPath $RequestedRoot).Path)
    } else {
        $baseRoot = Join-Path ${env:ProgramFiles} 'Microsoft Visual Studio'
        if (-not (Test-Path -LiteralPath $baseRoot -PathType Container)) {
            throw "Visual Studio installation root not found: $baseRoot"
        }

        $visualStudioDirectories = Get-ChildItem -LiteralPath $baseRoot -Directory -ErrorAction Stop |
            ForEach-Object {
                Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue
            } |
            Where-Object {
                Test-Path -LiteralPath (Join-Path $_.FullName 'VC/Tools/MSVC') -PathType Container
            } |
            Select-Object -ExpandProperty FullName
    }

    if (-not $visualStudioDirectories) {
        throw 'No Visual Studio installation with VC/Tools/MSVC was found.'
    }

    $toolsets = foreach ($visualStudioDirectory in $visualStudioDirectories) {
        $msvcRoot = Join-Path $visualStudioDirectory 'VC/Tools/MSVC'
        foreach ($directory in Get-ChildItem -LiteralPath $msvcRoot -Directory -ErrorAction Stop) {
            $version = $null
            if (-not (Test-VersionDirectory -Name $directory.Name -ParsedVersion ([ref]$version))) {
                continue
            }

            $compilerPath = Join-Path $directory.FullName 'bin/Hostx64/arm64/cl.exe'
            $runtimePath = Join-Path $directory.FullName "lib/arm64/$CrtLibraryName"
            $includePath = Join-Path $directory.FullName 'include'
            if ((Test-Path -LiteralPath $compilerPath -PathType Leaf) -and
                (Test-Path -LiteralPath $runtimePath -PathType Leaf) -and
                (Test-Path -LiteralPath $includePath -PathType Container)) {
                [pscustomobject]@{
                    Version = $version
                    Directory = $directory.FullName
                    VisualStudioDirectory = $visualStudioDirectory
                }
            }
        }
    }

    $selected = $toolsets | Sort-Object Version -Descending | Select-Object -First 1
    if (-not $selected) {
        if ($RequestedRoot) {
            throw "No ARM64 MSVC toolset with cl.exe and $CrtLibraryName was found under $(Join-Path $RequestedRoot 'VC/Tools/MSVC')"
        }

        throw "No ARM64 MSVC toolset with cl.exe and $CrtLibraryName was found in the installed Visual Studio roots."
    }

    return $selected
}

function Get-ValidatedWindowsSdk {
    param(
        [string]$RequestedVersion
    )

    $sdkRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10'
    if (-not (Test-Path -LiteralPath $sdkRoot -PathType Container)) {
        throw "Windows SDK root not found: $sdkRoot"
    }

    $includeRoot = Join-Path $sdkRoot 'Include'
    $libRoot = Join-Path $sdkRoot 'Lib'
    if (-not (Test-Path -LiteralPath $includeRoot -PathType Container)) {
        throw "Windows SDK include root not found: $includeRoot"
    }
    if (-not (Test-Path -LiteralPath $libRoot -PathType Container)) {
        throw "Windows SDK library root not found: $libRoot"
    }

    $versions = if ($RequestedVersion) {
        @($RequestedVersion)
    } else {
        Get-ChildItem -LiteralPath $includeRoot -Directory -ErrorAction Stop |
            ForEach-Object {
                $version = $null
                if (Test-VersionDirectory -Name $_.Name -ParsedVersion ([ref]$version)) {
                    [pscustomobject]@{
                        Name = $_.Name
                        Version = $version
                    }
                }
            } |
            Sort-Object Version -Descending |
            Select-Object -ExpandProperty Name
    }

    foreach ($sdkVersion in $versions) {
        $ucrtInclude = Join-Path $includeRoot "$sdkVersion/ucrt"
        $sharedInclude = Join-Path $includeRoot "$sdkVersion/shared"
        $umInclude = Join-Path $includeRoot "$sdkVersion/um"
        $ucrtLib = Join-Path $libRoot "$sdkVersion/ucrt/arm64"
        $umLib = Join-Path $libRoot "$sdkVersion/um/arm64"
        if ((Test-Path -LiteralPath $ucrtInclude -PathType Container) -and
            (Test-Path -LiteralPath $sharedInclude -PathType Container) -and
            (Test-Path -LiteralPath $umInclude -PathType Container) -and
            (Test-Path -LiteralPath $ucrtLib -PathType Container) -and
            (Test-Path -LiteralPath $umLib -PathType Container)) {
            return [pscustomobject]@{
                Root = $sdkRoot
                Version = $sdkVersion
                UcrtInclude = $ucrtInclude
                SharedInclude = $sharedInclude
                UmInclude = $umInclude
                UcrtLib = $ucrtLib
                UmLib = $umLib
            }
        }
    }

    if ($RequestedVersion) {
        throw "Windows SDK version $RequestedVersion is missing required ARM64 include or library directories under $sdkRoot"
    }

    throw "No Windows SDK with ARM64 UCRT and UM libraries was found under $sdkRoot"
}

function Assert-Directory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Required directory not found: $Path"
    }
}

function Assert-File {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required file not found: $Path"
    }
}

$workspaceRoot = Split-Path -Parent $PSScriptRoot
$sourceFile = Join-Path $workspaceRoot 'Qiling/examples/src/windows/hello.c'
$crtLibraryName = @{ MT = 'libcmt.lib'; MD = 'msvcrt.lib' }[$RuntimeLibrary]
$outputLeaf = if ($RuntimeLibrary -eq 'MD') { 'arm64_windows_md' } else { 'arm64_windows' }
$outputDirectory = Join-Path $workspaceRoot "build/guests/$outputLeaf"

$toolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot -CrtLibraryName $crtLibraryName
$visualStudioDirectory = $toolset.VisualStudioDirectory
$toolsetDirectory = $toolset.Directory
$sdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion
$sdkDirectory = $sdk.Root
$sdkVersion = $sdk.Version
$compiler = Join-Path $toolsetDirectory 'bin/Hostx64/arm64/cl.exe'
$toolsetInclude = Join-Path $toolsetDirectory 'include'
$toolsetLib = Join-Path $toolsetDirectory 'lib/arm64'

Assert-File -Path $sourceFile
Assert-Directory -Path $toolsetInclude
Assert-Directory -Path $sdk.UcrtInclude
Assert-Directory -Path $sdk.SharedInclude
Assert-Directory -Path $sdk.UmInclude
Assert-Directory -Path $toolsetLib
Assert-Directory -Path $sdk.UcrtLib
Assert-Directory -Path $sdk.UmLib
Assert-File -Path $compiler
Assert-File -Path (Join-Path $toolsetLib $crtLibraryName)

New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null

$objectFile = Join-Path $outputDirectory 'hello.obj'
$compilerPdb = Join-Path $outputDirectory 'hello-compiler.pdb'
$executable = Join-Path $outputDirectory 'hello.exe'
$mapFile = Join-Path $outputDirectory 'hello.map'
$programPdb = Join-Path $outputDirectory 'hello.pdb'
$manifestFile = Join-Path $outputDirectory 'build.json'

$compilerArguments = @(
    '/nologo', '/TC', '/W4', "/$RuntimeLibrary", '/Od', '/Ob0', '/GL-', '/Zi',
    "/I$toolsetInclude",
    "/I$($sdk.UcrtInclude)",
    "/I$($sdk.SharedInclude)",
    "/I$($sdk.UmInclude)",
    "/Fo$objectFile",
    "/Fd$compilerPdb",
    "/Fe$executable",
    $sourceFile
)

if ($RuntimeLibrary -eq 'MD') {
    $compilerArguments += '/arch:armv8.0'
}

$compilerArguments += @(
    '/link', '/MACHINE:ARM64', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO',
    '/DEBUG:FULL', '/OPT:NOICF', "/MAP:$mapFile",
    "/PDB:$programPdb",
    "/LIBPATH:$toolsetLib",
    "/LIBPATH:$($sdk.UcrtLib)",
    "/LIBPATH:$($sdk.UmLib)"
)

$originalPath = $env:PATH
try {
    $env:PATH = "$(Split-Path -Parent $compiler);$originalPath"
    & $compiler @compilerArguments
    if ($LASTEXITCODE -ne 0) {
        throw "Building the ARM64 /$RuntimeLibrary sample failed."
    }
} finally {
    $env:PATH = $originalPath
}

Assert-File -Path $executable
Assert-File -Path $mapFile
Assert-File -Path $objectFile
Assert-File -Path $compilerPdb
Assert-File -Path $programPdb

$manifest = [ordered]@{
    runtimeLibrary = $RuntimeLibrary
    source = [ordered]@{
        path = $sourceFile
        sha256 = (Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash
    }
    compiler = [ordered]@{
        path = $compiler
        toolsetVersion = $toolset.Version.ToString()
        toolsetDirectory = $toolsetDirectory
        arguments = $compilerArguments
    }
    windowsSdk = [ordered]@{
        root = $sdkDirectory
        version = $sdkVersion
    }
    outputs = [ordered]@{
        executable = $executable
        executableSha256 = (Get-FileHash -LiteralPath $executable -Algorithm SHA256).Hash
        map = $mapFile
        object = $objectFile
        compilerPdb = $compilerPdb
        programPdb = $programPdb
    }
}

$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestFile -Encoding utf8