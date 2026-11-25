[CmdletBinding()]
param(
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion,
    [ValidateSet('MT', 'MD')]
    [string]$RuntimeLibrary = 'MT',
    [ValidateSet('C', 'Cpp', 'Arm64EC', 'Arm64ECRuntime', 'Tsvc')]
    [string]$SampleSet = 'C',
    # ARM64EC only: decide reuse for every identity read-only and refuse any identity
    # that is not reusable, instead of deleting and rebuilding a verified foundation.
    # Without CmdletBinding above, a dropped or mistyped switch is ignored silently and
    # the invocation falls back to an ordinary, destructive selection.
    [switch]$VerifyOnly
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
        [string]$CrtLibraryName,
        [string[]]$RequiredLibraries = @(),
        [string[]]$RequiredTools = @('bin/Hostx64/arm64/cl.exe')
    )

    $requiredComponents = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64, ' +
        'Microsoft.VisualStudio.Component.VC.Tools.ARM64 and Microsoft.VisualStudio.Component.VC.Tools.ARM64EC'
    if ($RequestedRoot) {
        if (-not (Test-Path -LiteralPath $RequestedRoot -PathType Container)) {
            throw "Visual Studio root not found: $RequestedRoot"
        }
        $visualStudioDirectories = @((Resolve-Path -LiteralPath $RequestedRoot).Path)
    } else {
        # Visual Studio 2026 or newer only. vswhere lists complete, non-prerelease instances, so it never
        # selects an earlier Visual Studio installation. The query stays inside this function because the
        # exception builders load it by name, and tests copy this script alone.
        $vswhere = if (${env:ProgramFiles(x86)}) {
            Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
        } else {
            '%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe'
        }
        if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
            throw "vswhere.exe was not found at $vswhere. Install Visual Studio Build Tools 2026 with $requiredComponents."
        }
        $installations = @(& $vswhere -products '*' -version '[18.0,)' -property installationPath)
        if ($LASTEXITCODE -ne 0) {
            throw "vswhere.exe failed with exit code $LASTEXITCODE."
        }
        $visualStudioDirectories = @($installations | Where-Object {
            $_ -and (Test-Path -LiteralPath (Join-Path $_ 'VC/Tools/MSVC') -PathType Container)
        })
    }

    if (-not $visualStudioDirectories) {
        throw "No Visual Studio 2026 installation with VC/Tools/MSVC was found. Install Visual Studio Build Tools 2026 with $requiredComponents."
    }

    $toolsets = foreach ($visualStudioDirectory in $visualStudioDirectories) {
        $msvcRoot = Join-Path $visualStudioDirectory 'VC/Tools/MSVC'
        foreach ($directory in Get-ChildItem -LiteralPath $msvcRoot -Directory -ErrorAction Stop) {
            $version = $null
            if (-not (Test-VersionDirectory -Name $directory.Name -ParsedVersion ([ref]$version))) {
                continue
            }

            $includePath = Join-Path $directory.FullName 'include'
            $libraryNames = if ($RequiredLibraries.Count) {
                $RequiredLibraries
            } elseif ($CrtLibraryName) {
                @($CrtLibraryName)
            } else {
                @()
            }
            $missingLibraries = @($libraryNames | Where-Object {
                -not (Test-Path -LiteralPath (Join-Path $directory.FullName "lib/arm64/$_") -PathType Leaf)
            })
            $missingTools = @($RequiredTools | Where-Object {
                -not (Test-Path -LiteralPath (Join-Path $directory.FullName $_) -PathType Leaf)
            })
            if (($missingTools.Count -eq 0) -and
                (Test-Path -LiteralPath $includePath -PathType Container) -and
                ($missingLibraries.Count -eq 0)) {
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
        [string]$RequestedVersion,
        [string[]]$RequiredUmArchitectures = @('arm64')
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
        $umLibByArchitecture = [ordered]@{}
        foreach ($architecture in $RequiredUmArchitectures) {
            $umLibByArchitecture[$architecture] = Join-Path $libRoot "$sdkVersion/um/$architecture"
        }
        $missingUmLibraries = @($umLibByArchitecture.Values | Where-Object {
            -not (Test-Path -LiteralPath $_ -PathType Container)
        })
        if ((Test-Path -LiteralPath $ucrtInclude -PathType Container) -and
            (Test-Path -LiteralPath $sharedInclude -PathType Container) -and
            (Test-Path -LiteralPath $umInclude -PathType Container) -and
            (Test-Path -LiteralPath $ucrtLib -PathType Container) -and
            ($missingUmLibraries.Count -eq 0) -and
            (Test-Path -LiteralPath $umLib -PathType Container)) {
            return [pscustomobject]@{
                Root = $sdkRoot
                Version = $sdkVersion
                UcrtInclude = $ucrtInclude
                SharedInclude = $sharedInclude
                UmInclude = $umInclude
                UcrtLib = $ucrtLib
                UmLib = $umLib
                UmLibByArchitecture = $umLibByArchitecture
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

function Get-FileSha256 {
    param([Parameter(Mandatory = $true)][string]$Path)

    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-NormalizedPath {
    param([Parameter(Mandatory = $true)][string]$Path)

    return [System.IO.Path]::GetFullPath($Path)
}

function Assert-Arm64ECKnownRecordFields {
    # One strict known-field contract for every fingerprint sub-record, so a new
    # runtime recipe cannot quietly accept a field the foundation would reject.
    param(
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Record,
        [Parameter(Mandatory = $true)][string[]]$AllowedFields,
        [Parameter(Mandatory = $true)][string]$RecordKind,
        [Parameter(Mandatory = $true)][string]$Context
    )

    foreach ($key in @($Record.Keys)) {
        if ($AllowedFields -notcontains $key) {
            throw "$Context fingerprint $RecordKind record has unknown field: $key"
        }
    }
}

function Get-Arm64ECValidatedFingerprint {
    # Shared envelope for every reuse fingerprint: exactly one JSON object, a known
    # generated-recipe version, every required field present and no unknown field.
    # `builder` (the whole script's own hash) stays a known but unused field.
    param(
        [Parameter(Mandatory = $true)][string]$Fingerprint,
        [Parameter(Mandatory = $true)][string[]]$RequiredFields,
        [Parameter(Mandatory = $true)][string]$Context
    )

    $parsed = $Fingerprint | ConvertFrom-Json -AsHashtable -Depth 16
    if ($null -eq $parsed -or -not ($parsed -is [System.Collections.IDictionary])) {
        throw "$Context fingerprint is not a JSON object."
    }

    $recipeSchema = 1
    if ($parsed.Contains('recipeSchema')) { $recipeSchema = $parsed['recipeSchema'] }
    if ($recipeSchema -ne 1) {
        throw "Unsupported $Context recipe schema: $recipeSchema"
    }

    foreach ($field in $RequiredFields) {
        if (-not $parsed.Contains($field)) {
            throw "$Context fingerprint is missing required field: $field"
        }
    }

    $allowedTopLevelFields = @($RequiredFields) + @('recipeSchema', 'builder')
    foreach ($key in @($parsed.Keys)) {
        if ($allowedTopLevelFields -notcontains $key) {
            throw "$Context fingerprint has unknown field: $key"
        }
    }

    return $parsed
}

function ConvertTo-Arm64ECToolRecords {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Records,
        [Parameter(Mandatory = $true)][string]$Context
    )

    return @($Records | ForEach-Object {
        Assert-Arm64ECKnownRecordFields -Record $_ -AllowedFields @('role', 'path', 'sha256') `
            -RecordKind 'tool' -Context $Context
        [ordered]@{ role = [string]$_['role']; path = [string]$_['path']; sha256 = [string]$_['sha256'] }
    } | Sort-Object -Property role)
}

function ConvertTo-Arm64ECCommandRecords {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Records,
        [Parameter(Mandatory = $true)][ValidateSet('compiler', 'linker')][string]$CommandField,
        [Parameter(Mandatory = $true)][string]$RecordKind,
        [Parameter(Mandatory = $true)][string]$Context
    )

    return @($Records | ForEach-Object {
        Assert-Arm64ECKnownRecordFields -Record $_ -AllowedFields @('name', $CommandField, 'arguments') `
            -RecordKind $RecordKind -Context $Context
        $record = [ordered]@{ name = [string]$_['name'] }
        $record[$CommandField] = [string]$_[$CommandField]
        $record['arguments'] = @($_['arguments'] | ForEach-Object { [string]$_ })
        $record
    })
}

function Test-Arm64ECRecordedArtifacts {
    # Shared artifact oracle: the planned set must be unique bare file names, the
    # record must describe exactly that set, and every file must still hash to the
    # recorded digest inside the identity directory.
    param(
        [object]$Existing,

        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$PlannedNames,

        [Parameter(Mandatory = $true)][string]$IdentityDirectory
    )

    if ($PlannedNames.Count -eq 0) { return $false }
    if (($PlannedNames | Sort-Object -Unique).Count -ne $PlannedNames.Count) { return $false }
    foreach ($name in $PlannedNames) {
        if ([string]::IsNullOrEmpty($name) -or ($name -ne [System.IO.Path]::GetFileName($name))) {
            return $false
        }
    }

    $recordedArtifacts = @($Existing.artifacts)
    if ($recordedArtifacts.Count -ne $PlannedNames.Count) { return $false }
    $recordedByName = @{}
    foreach ($record in $recordedArtifacts) {
        $file = [string]$record.file
        if ([string]::IsNullOrEmpty($file) -or ($file -ne [System.IO.Path]::GetFileName($file)) -or
            $recordedByName.ContainsKey($file)) {
            return $false
        }
        $recordedByName[$file] = [string]$record.sha256
    }

    $identityRoot = (Resolve-Path -LiteralPath $IdentityDirectory).Path
    foreach ($name in $PlannedNames) {
        if (-not $recordedByName.ContainsKey($name)) { return $false }
        $path = Join-Path $IdentityDirectory $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
        $resolvedPath = (Resolve-Path -LiteralPath $path).Path
        if (-not $resolvedPath.StartsWith($identityRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $false
        }
        if ((Get-FileSha256 -Path $resolvedPath) -ne $recordedByName[$name]) { return $false }
    }

    return $true
}

function Get-Arm64ECIdentityEntries {
    # Exact membership as a path set: every entry below the identity directory, as a
    # normalized path relative to it. A nested stray, a nested duplicate of a planned
    # name, a stray directory and a junction grafting an outside tree all stay
    # visible here, which comparing bare file names cannot do.
    param(
        [Parameter(Mandatory = $true)][string]$IdentityDirectory
    )

    $root = (Resolve-Path -LiteralPath $IdentityDirectory).Path.TrimEnd('\')
    return @(Get-ChildItem -LiteralPath $root -Force -Recurse |
        ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/').ToLowerInvariant() } |
        Sort-Object)
}

function Get-Arm64ECReuseKey {
    # Normalizes a build fingerprint into the recipe that actually determines
    # reuse: everything the compiler/linker actually consumed. `builder` (the
    # whole shared script's own hash) is deliberately excluded, so an
    # unrelated change to the script (or another runtime mode) cannot
    # invalidate an already-verified foundation identity.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Fingerprint
    )

    $requiredFields = @('sources', 'toolsetDirectory', 'toolsetVersion', 'windowsSdkVersion',
        'tools', 'abiSupportArchive', 'abiSupportArchiveSha256', 'abiSupportMembers',
        'artifacts', 'objects', 'modules')
    # `builder` (the whole script's own hash) is a known, allowed field but is
    # deliberately excluded from the recipe below (not required, not compared).
    $parsed = Get-Arm64ECValidatedFingerprint -Fingerprint $Fingerprint `
        -RequiredFields $requiredFields -Context 'ARM64EC reuse'

    $sources = [ordered]@{}
    foreach ($name in @($parsed['sources'].Keys | Sort-Object)) {
        $sources[$name] = [string]$parsed['sources'][$name]
    }

    $tools = ConvertTo-Arm64ECToolRecords -Records @($parsed['tools']) -Context 'ARM64EC reuse'
    $objects = ConvertTo-Arm64ECCommandRecords -Records @($parsed['objects']) `
        -CommandField 'compiler' -RecordKind 'object' -Context 'ARM64EC reuse'
    $modules = ConvertTo-Arm64ECCommandRecords -Records @($parsed['modules']) `
        -CommandField 'linker' -RecordKind 'module' -Context 'ARM64EC reuse'

    $recipe = [ordered]@{
        recipeSchema = 1
        sources = $sources
        toolsetDirectory = [string]$parsed['toolsetDirectory']
        toolsetVersion = [string]$parsed['toolsetVersion']
        windowsSdkVersion = [string]$parsed['windowsSdkVersion']
        tools = $tools
        abiSupportArchive = [string]$parsed['abiSupportArchive']
        abiSupportArchiveSha256 = [string]$parsed['abiSupportArchiveSha256']
        abiSupportMembers = @($parsed['abiSupportMembers'] | ForEach-Object { [string]$_ } | Sort-Object)
        artifacts = @($parsed['artifacts'] | ForEach-Object { [string]$_ } | Sort-Object)
        objects = $objects
        modules = $modules
    }

    return ($recipe | ConvertTo-Json -Depth 16 -Compress)
}

function Test-Arm64ECReusableBuild {
    # Fails closed: any malformed/missing input, unsupported recipe version,
    # recipe mismatch, or artifact-set/hash/path problem returns $false so an
    # ambiguous or tampered record can never be silently reused.
    param(
        [object]$Existing,

        [Parameter(Mandatory = $true)]
        [string]$Fingerprint,

        [Parameter(Mandatory = $true)]
        [string]$IdentityDirectory
    )

    try {
        if (-not $Existing) { return $false }
        $existingFingerprint = $Existing.fingerprint
        if (-not $existingFingerprint) { return $false }

        if ((Get-Arm64ECReuseKey -Fingerprint $existingFingerprint) -cne
            (Get-Arm64ECReuseKey -Fingerprint $Fingerprint)) {
            return $false
        }

        $planned = ($Fingerprint | ConvertFrom-Json -AsHashtable -Depth 16)['artifacts']
        return (Test-Arm64ECRecordedArtifacts -Existing $Existing `
            -PlannedNames @($planned | ForEach-Object { [string]$_ }) -IdentityDirectory $IdentityDirectory)
    } catch {
        return $false
    }
}

function Write-Arm64ECJsonIfChanged {
    # Never rewrites unchanged JSON, so a byte-identical index/manifest keeps
    # its original modification time across a reused build.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [object]$Value,

        [int]$Depth = 12
    )

    $content = ($Value | ConvertTo-Json -Depth $Depth) + [Environment]::NewLine
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $current = Get-Content -LiteralPath $Path -Raw -Encoding utf8
        if ($current -ceq $content) { return }
    }
    Set-Content -LiteralPath $Path -Value $content -NoNewline -Encoding utf8
}

function Get-Arm64ECHeaderFacts {
    param([Parameter(Mandatory = $true)][string]$ModulePath)

    # Read the producer's own header words so the verifier can compare them against an
    # independent parse of the loader-selected view.
    $bytes = [System.IO.File]::ReadAllBytes($ModulePath)
    $peOffset = [BitConverter]::ToInt32($bytes, 0x3c)
    if ($peOffset -le 0 -or ($peOffset + 0x78) -ge $bytes.Length -or
        $bytes[$peOffset] -ne 0x50 -or $bytes[$peOffset + 1] -ne 0x45) {
        throw "Not a PE image: $ModulePath"
    }
    $fileHeader = $peOffset + 4
    $optional = $fileHeader + 20
    if ([BitConverter]::ToUInt16($bytes, $optional) -ne 0x20b) {
        throw "Not a PE32+ image: $ModulePath"
    }

    return [ordered]@{
        machine = [int][BitConverter]::ToUInt16($bytes, $fileHeader)
        timeDateStamp = [int64][BitConverter]::ToUInt32($bytes, $fileHeader + 4)
        entryPoint = [int64][BitConverter]::ToUInt32($bytes, $optional + 0x10)
        sizeOfImage = [int64][BitConverter]::ToUInt32($bytes, $optional + 0x38)
        checkSum = [int64][BitConverter]::ToUInt32($bytes, $optional + 0x40)
    }
}

function Get-Arm64ECAbiSupportArchive {
    param(
        [Parameter(Mandatory = $true)][string]$ToolsetDirectory
    )

    # __chpe_metadata and __icall_helper_arm64ec are only carried by the toolset's
    # ARM64EC ABI support objects; no ARM64EC softintrin.lib is installed.
    $archive = Join-Path $ToolsetDirectory 'lib/arm64/libcmt.lib'
    if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) {
        throw "No ARM64EC ABI support archive defining __chpe_metadata was found at $archive"
    }

    $text = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($archive))
    foreach ($symbol in @('__chpe_metadata', '__icall_helper_arm64ec', 'arm64ec\chpev2_support.obj')) {
        if (-not $text.Contains($symbol)) {
            throw "ARM64EC ABI support archive does not carry ${symbol}: $archive"
        }
    }

    return $archive
}

function Get-Arm64ECMapSymbols {
    param([Parameter(Mandatory = $true)][string]$MapPath)

    $base = $null
    $records = @()
    foreach ($line in [System.IO.File]::ReadAllLines($MapPath)) {
        if ($null -eq $base -and $line -match 'Preferred load address is ([0-9A-Fa-f]{16})') {
            $base = [Convert]::ToUInt64($Matches[1], 16)
            continue
        }
        if ($line -notmatch '^\s*(?<section>[0-9A-Fa-f]{4}):[0-9A-Fa-f]{8}\s+(?<name>\S+)\s+(?<address>[0-9A-Fa-f]{16})(?<flags>(?:\s+[a-z])*)\s+(?<object>\S+)\s*$') {
            continue
        }
        if ($Matches['section'] -eq '0000') {
            continue
        }
        if ($null -eq $base) {
            throw "Link map has symbols before its preferred load address: $MapPath"
        }
        $address = [Convert]::ToUInt64($Matches['address'], 16)
        if ($address -lt $base) {
            continue
        }
        $records += [pscustomobject]@{
            Name = $Matches['name']
            Section = $Matches['section']
            Rva = [int]($address - $base)
            Object = $Matches['object']
        }
    }

    if (-not $records) {
        throw "Link map contains no symbols: $MapPath"
    }

    return $records
}

function Get-Arm64ECSymbolExtent {
    param(
        [Parameter(Mandatory = $true)][object[]]$Symbols,
        [Parameter(Mandatory = $true)][object]$Symbol,
        [object[]]$Ranges = @()
    )

    # The recorded end is the next map symbol in the same image section, clamped to the
    # owning hybrid code range, so the verifier can require the whole body to stay inside
    # one selected range instead of trusting a bare start address.
    $end = 0
    foreach ($candidate in $Symbols) {
        if ($candidate.Section -ne $Symbol.Section -or $candidate.Rva -le $Symbol.Rva) { continue }
        if ($end -eq 0 -or $candidate.Rva -lt $end) { $end = $candidate.Rva }
    }
    foreach ($range in $Ranges) {
        if ($Symbol.Rva -ge $range.Start -and $Symbol.Rva -le $range.End) {
            # dumpbin prints the last byte of a hybrid code range, not one past it.
            $limit = $range.End + 1
            if ($end -eq 0 -or $end -gt $limit) { $end = $limit }
        }
    }
    if ($end -le $Symbol.Rva) { $end = $Symbol.Rva + 4 }
    return $end
}

function Get-Arm64ECHybridRanges {
    param(
        [Parameter(Mandatory = $true)][string]$Dumpbin,
        [Parameter(Mandatory = $true)][string]$ModulePath
    )

    $ranges = @()
    foreach ($line in @(& $Dumpbin /nologo /loadconfig $ModulePath 2>&1)) {
        if ($line -match '^\s*(?<isa>arm64ec|arm64|x64)\s+[0-9A-Fa-f]{16}\s+-\s+[0-9A-Fa-f]{16}\s+\((?<start>[0-9A-Fa-f]+)\s+-\s+(?<end>[0-9A-Fa-f]+)\)\s*$') {
            $ranges += [pscustomobject]@{
                Isa = $Matches['isa']
                Start = [Convert]::ToInt32($Matches['start'], 16)
                End = [Convert]::ToInt32($Matches['end'], 16)
            }
        }
    }
    return $ranges
}

function Get-Arm64ECHybridMetadataVersion {
    param(
        [Parameter(Mandatory = $true)][string]$Dumpbin,
        [Parameter(Mandatory = $true)][string]$ModulePath
    )

    $lines = @(& $Dumpbin /nologo /loadconfig $ModulePath 2>&1)
    for ($index = 0; $index -lt $lines.Count; $index++) {
        if ($lines[$index] -match 'Section contains the following hybrid metadata') {
            for ($cursor = $index + 1; $cursor -lt [Math]::Min($index + 6, $lines.Count); $cursor++) {
                if ($lines[$cursor] -match '^\s*(\d+)\s+Version\s*$') {
                    return [int]$Matches[1]
                }
            }
        }
    }
    return 0
}

function Get-Arm64ECModuleFacts {
    param(
        [Parameter(Mandatory = $true)][string]$Dumpbin,
        [Parameter(Mandatory = $true)][string]$ModulePath
    )

    $machine = 0
    $imports = @()
    $importNames = [ordered]@{}
    $current = $null
    $inImports = $false
    foreach ($line in @(& $Dumpbin /nologo /headers /imports $ModulePath 2>&1)) {
        if (-not $machine -and $line -match '^\s*([0-9A-Fa-f]{4}) machine ') {
            $machine = [Convert]::ToInt32($Matches[1], 16)
        }
        # The import table is read inside its own reported section, so a name is
        # taken exactly as the image spells it instead of being filtered to the
        # shapes that happen to be undecorated, and the trailing section summary
        # can never be mistaken for imported names.
        if ($line -match '^\s*Section contains the following imports:\s*$') {
            $inImports = $true
            $current = $null
            continue
        }
        if ($inImports -and $line -match '^\s*Summary\s*$') {
            $inImports = $false
            $current = $null
            continue
        }
        if (-not $inImports) { continue }
        if ($line -match '^\s{4}(?<name>\S+\.dll)\s*$') {
            $current = $Matches['name'].ToLowerInvariant()
            $imports += $current
            if (-not $importNames.Contains($current)) { $importNames[$current] = @() }
            continue
        }
        if ($current -and $line -match '^\s+[0-9A-Fa-f]{1,8}\s+(?<symbol>\S+)\s*$') {
            $importNames[$current] += $Matches['symbol']
        }
    }
    if (-not $machine) {
        throw "Unable to read the machine type of $ModulePath"
    }
    foreach ($name in @($importNames.Keys)) {
        $importNames[$name] = @($importNames[$name] | Sort-Object -Unique)
    }

    return [pscustomobject]@{
        Machine = $machine
        Imports = @($imports | Sort-Object -Unique)
        ImportNames = $importNames
    }
}

function Get-Arm64ECImportSignature {
    # One comparable text for a module's whole import identity, so a record written
    # by an earlier fact extractor cannot pass as a description of the built image.
    param(
        [AllowNull()][object]$Imports,

        [AllowNull()][object]$ImportNames
    )

    $names = @{}
    if ($ImportNames -is [System.Collections.IDictionary]) {
        foreach ($key in @($ImportNames.Keys)) { $names[[string]$key] = @($ImportNames[$key]) }
    } elseif ($null -ne $ImportNames) {
        foreach ($property in $ImportNames.PSObject.Properties) { $names[[string]$property.Name] = @($property.Value) }
    }

    $parts = @('imports=' + ((@($Imports | ForEach-Object { [string]$_ }) | Sort-Object) -join ','))
    foreach ($key in @($names.Keys | Sort-Object)) {
        $parts += "$key=" + ((@($names[$key] | ForEach-Object { [string]$_ }) | Sort-Object) -join ',')
    }
    return ($parts -join ';')
}

function Get-Arm64ECSymbolIsa {
    param(
        [Parameter(Mandatory = $true)][object[]]$Ranges,
        [Parameter(Mandatory = $true)][int]$Rva,
        [Parameter(Mandatory = $true)][string]$Label
    )

    foreach ($range in $Ranges) {
        if ($Rva -ge $range.Start -and $Rva -le $range.End) {
            return $range.Isa
        }
    }
    throw "$Label at RVA $('{0:x}' -f $Rva) is outside the selected hybrid code ranges"
}

function Resolve-Arm64ECRequiredRoleSymbol {
    param(
        [Parameter(Mandatory = $true)][object[]]$Symbols,
        [Parameter(Mandatory = $true)][hashtable]$Requirement,
        [Parameter(Mandatory = $true)][string]$ObjectName,
        [Parameter(Mandatory = $true)][string]$ModuleName,
        [Parameter(Mandatory = $true)][object[]]$Ranges,
        [object[]]$HybridRanges = @()
    )

    $expectedObject = if ($Requirement.ContainsKey('Owner')) { $Requirement.Owner } else { "$ObjectName.obj" }
    $symbol = $Symbols | Where-Object {
        $_.Name -eq $Requirement.Symbol -and $_.Object -eq $expectedObject
    } | Select-Object -First 1
    if (-not $symbol) {
        throw "${ModuleName}: required symbol $($Requirement.Symbol) from $expectedObject is absent from the link map"
    }

    $isa = Get-Arm64ECSymbolIsa -Ranges $Ranges -Rva $symbol.Rva -Label "$ModuleName!$($symbol.Name)"
    if ($isa -ne $Requirement.Isa) {
        throw "${ModuleName}: $($Requirement.Symbol) from $expectedObject is $isa code, expected $($Requirement.Isa)"
    }

    return [pscustomobject]@{
        Symbol = $symbol
        Isa = $isa
        End = (Get-Arm64ECSymbolExtent -Symbols $Symbols -Symbol $symbol -Ranges $HybridRanges)
    }
}

function Get-Arm64ECRuntimeReuseKey {
    # The runtime recipe that actually determines reuse: the real sources, tools,
    # compiler include search list, linker library search list and exact argument
    # vectors. `builder` is excluded for the same reason as the foundation key.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Fingerprint
    )

    $requiredFields = @('id', 'sample', 'runtimeLibrary', 'optimization', 'cpuModel',
        'entryArchitecture', 'sources', 'toolsetDirectory', 'toolsetVersion', 'windowsSdkVersion',
        'tools', 'includeDirectories', 'libraryDirectories', 'artifacts', 'objects', 'modules')
    $parsed = Get-Arm64ECValidatedFingerprint -Fingerprint $Fingerprint `
        -RequiredFields $requiredFields -Context 'ARM64EC runtime reuse'

    $sources = [ordered]@{}
    foreach ($name in @($parsed['sources'].Keys | Sort-Object)) {
        $sources[$name] = [string]$parsed['sources'][$name]
    }

    $recipe = [ordered]@{
        recipeSchema = 1
        id = [string]$parsed['id']
        sample = [string]$parsed['sample']
        runtimeLibrary = [string]$parsed['runtimeLibrary']
        optimization = [string]$parsed['optimization']
        cpuModel = [string]$parsed['cpuModel']
        entryArchitecture = [string]$parsed['entryArchitecture']
        sources = $sources
        toolsetDirectory = [string]$parsed['toolsetDirectory']
        toolsetVersion = [string]$parsed['toolsetVersion']
        windowsSdkVersion = [string]$parsed['windowsSdkVersion']
        tools = (ConvertTo-Arm64ECToolRecords -Records @($parsed['tools']) -Context 'ARM64EC runtime reuse')
        includeDirectories = @($parsed['includeDirectories'] | ForEach-Object { [string]$_ })
        libraryDirectories = @($parsed['libraryDirectories'] | ForEach-Object { [string]$_ })
        artifacts = @($parsed['artifacts'] | ForEach-Object { [string]$_ } | Sort-Object)
        objects = (ConvertTo-Arm64ECCommandRecords -Records @($parsed['objects']) `
            -CommandField 'compiler' -RecordKind 'object' -Context 'ARM64EC runtime reuse')
        modules = (ConvertTo-Arm64ECCommandRecords -Records @($parsed['modules']) `
            -CommandField 'linker' -RecordKind 'module' -Context 'ARM64EC runtime reuse')
    }

    return ($recipe | ConvertTo-Json -Depth 16 -Compress)
}

function Test-Arm64ECRuntimeReusableBuild {
    # Fails closed like the foundation oracle, and additionally refuses a runtime
    # identity whose generated-metadata version, directory file set, recorded
    # library inputs or recorded module import identity no longer match what was
    # validated when it was produced.
    param(
        [object]$Existing,

        [Parameter(Mandatory = $true)]
        [string]$Fingerprint,

        [Parameter(Mandatory = $true)]
        [string]$IdentityDirectory,

        [Parameter(Mandatory = $true)]
        [string]$Dumpbin
    )

    try {
        if (-not $Existing) { return $false }
        if ([int]$Existing.schema -ne 1) { return $false }
        $existingFingerprint = $Existing.fingerprint
        if (-not $existingFingerprint) { return $false }

        if ((Get-Arm64ECRuntimeReuseKey -Fingerprint $existingFingerprint) -cne
            (Get-Arm64ECRuntimeReuseKey -Fingerprint $Fingerprint)) {
            return $false
        }

        $planned = ($Fingerprint | ConvertFrom-Json -AsHashtable -Depth 16)['artifacts']
        $plannedNames = @($planned | ForEach-Object { [string]$_ })
        if (-not (Test-Arm64ECRecordedArtifacts -Existing $Existing -PlannedNames $plannedNames `
            -IdentityDirectory $IdentityDirectory)) {
            return $false
        }

        $expectedFiles = @(@($plannedNames) + @('build.json') |
            ForEach-Object { $_.ToLowerInvariant() } | Sort-Object)
        $presentFiles = @(Get-Arm64ECIdentityEntries -IdentityDirectory $IdentityDirectory)
        if (($expectedFiles -join '|') -cne ($presentFiles -join '|')) { return $false }

        $recordedLibraries = @($Existing.toolchain.libraries)
        if ($recordedLibraries.Count -eq 0) { return $false }
        foreach ($library in $recordedLibraries) {
            $libraryPath = [string]$library.path
            if (-not (Test-Path -LiteralPath $libraryPath -PathType Leaf)) { return $false }
            if ((Get-FileSha256 -Path $libraryPath) -ne [string]$library.sha256) { return $false }
        }

        $recordedModule = @($Existing.modules)[0]
        $modulePath = Join-Path $IdentityDirectory ([string]$recordedModule.file)
        if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) { return $false }
        $facts = Get-Arm64ECModuleFacts -Dumpbin $Dumpbin -ModulePath $modulePath
        if ([int]$recordedModule.rawMachine -ne [int]$facts.Machine) { return $false }
        if ((Get-Arm64ECImportSignature -Imports $recordedModule.imports -ImportNames $recordedModule.importNames) -cne
            (Get-Arm64ECImportSignature -Imports $facts.Imports -ImportNames $facts.ImportNames)) {
            return $false
        }

        return $true
    } catch {
        return $false
    }
}

function Invoke-Arm64ECCapturedTool {
    # Starts a toolchain process with an exact argument vector and drains both
    # redirected streams concurrently under a finite wall bound, so a /VERBOSE:LIB
    # stream is actually captured instead of being lost to shell quoting, an
    # unread pipe, a tool that never exits, or a tool that never stops writing.
    #
    # Bounds are real, not advisory. The default 60000 ms applies per tool
    # invocation; the runtime branch issues two (compile, link) per identity for
    # six identities, so even an all-bounds-hit build stays under the 900 s test
    # bound. The capture limit is enforced while streaming, so an unbounded writer
    # is stopped after at most one further 16384-character block instead of being
    # materialised in full first. Exceeding either bound kills the whole process
    # tree and fails the build; nothing is silently truncated.
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,

        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Arguments,

        [Parameter(Mandatory = $true)][string]$WorkingDirectory,

        [ValidateRange(1, 900000)][int]$TimeoutMilliseconds = 60000,

        [ValidateRange(4096, 67108864)][int]$MaximumCharacters = 4194304
    )

    $blockSize = 16384
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $FilePath
    foreach ($argument in $Arguments) { [void]$startInfo.ArgumentList.Add($argument) }
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    $deadline = [datetime]::UtcNow.AddMilliseconds($TimeoutMilliseconds)
    try {
        if (-not $process.Start()) {
            throw "Unable to start $FilePath"
        }
        # A toolchain run is never interactive: hand it immediate end of input so it
        # cannot consume the wall bound waiting on an inherited console read.
        $process.StandardInput.Close()

        $outputBuilder = [System.Text.StringBuilder]::new()
        $errorBuilder = [System.Text.StringBuilder]::new()
        $outputBuffer = [char[]]::new($blockSize)
        $errorBuffer = [char[]]::new($blockSize)
        $outputRead = $process.StandardOutput.ReadAsync($outputBuffer, 0, $blockSize)
        $errorRead = $process.StandardError.ReadAsync($errorBuffer, 0, $blockSize)
        $outputOpen = $true
        $errorOpen = $true

        while ($outputOpen -or $errorOpen) {
            $remaining = [int][math]::Ceiling(($deadline - [datetime]::UtcNow).TotalMilliseconds)
            if ($remaining -le 0) {
                throw "$FilePath did not finish within $TimeoutMilliseconds ms; its process tree was terminated."
            }
            $pending = [System.Collections.Generic.List[System.Threading.Tasks.Task]]::new()
            if ($outputOpen) { $pending.Add($outputRead) }
            if ($errorOpen) { $pending.Add($errorRead) }
            if ([System.Threading.Tasks.Task]::WaitAny($pending.ToArray(), $remaining) -lt 0) {
                throw "$FilePath did not finish within $TimeoutMilliseconds ms; its process tree was terminated."
            }
            if ($outputOpen -and $outputRead.IsCompleted) {
                $count = $outputRead.GetAwaiter().GetResult()
                if ($count -le 0) {
                    $outputOpen = $false
                } else {
                    [void]$outputBuilder.Append($outputBuffer, 0, $count)
                    $outputRead = $process.StandardOutput.ReadAsync($outputBuffer, 0, $blockSize)
                }
            }
            if ($errorOpen -and $errorRead.IsCompleted) {
                $count = $errorRead.GetAwaiter().GetResult()
                if ($count -le 0) {
                    $errorOpen = $false
                } else {
                    [void]$errorBuilder.Append($errorBuffer, 0, $count)
                    $errorRead = $process.StandardError.ReadAsync($errorBuffer, 0, $blockSize)
                }
            }
            if (($outputBuilder.Length + $errorBuilder.Length) -gt $MaximumCharacters) {
                throw "$FilePath produced more than $MaximumCharacters characters of captured output; its process tree was terminated."
            }
        }

        $remaining = [int][math]::Ceiling(($deadline - [datetime]::UtcNow).TotalMilliseconds)
        if ($remaining -le 0 -or -not $process.WaitForExit($remaining)) {
            throw "$FilePath closed its streams but did not exit within $TimeoutMilliseconds ms; its process tree was terminated."
        }

        return [pscustomobject]@{
            FilePath = $FilePath
            Arguments = @($Arguments)
            ExitCode = $process.ExitCode
            StandardOutput = $outputBuilder.ToString()
            StandardError = $errorBuilder.ToString()
            TimeoutMilliseconds = $TimeoutMilliseconds
            MaximumCharacters = $MaximumCharacters
        }
    } finally {
        # Every exit path leaves no live descendant behind, including the bound
        # failures above and any unexpected error while draining.
        try {
            if (-not $process.HasExited) {
                $process.Kill($true)
                [void]$process.WaitForExit(15000)
            }
        } catch {
        }
        $process.Dispose()
    }
}

function ConvertTo-Arm64ECBoundedLogLines {
    # Keeps the actual captured stream in the record and refuses an unexpectedly
    # large one, instead of silently truncating recorded provenance.
    param(
        [string]$Text,

        [Parameter(Mandatory = $true)][string]$Label,

        [int]$MaximumLines = 4000
    )

    if ([string]::IsNullOrEmpty($Text)) { return @() }
    $lines = @((($Text -replace "`r`n", "`n").TrimEnd("`n")) -split "`n")
    if ($lines.Count -gt $MaximumLines) {
        throw "${Label}: captured $($lines.Count) lines, more than the recorded maximum of $MaximumLines"
    }
    return $lines
}

function Get-Arm64ECRuntimeSearchedLibraries {
    # Actual, ordered library provenance taken from the linker's own /VERBOSE:LIB
    # stream. There is no expected-list fallback: an absent section, an unparsable
    # entry, or a named library that is not on disk fails the build.
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$LinkOutput,

        [Parameter(Mandatory = $true)][string]$ModuleName
    )

    $lines = @($LinkOutput -split "`r`n|`n|`r")
    if (-not @($lines | Where-Object { $_ -match '^\s*Searching libraries\s*$' })) {
        throw "${ModuleName}: the linker produced no /VERBOSE:LIB 'Searching libraries' section"
    }

    $paths = @()
    $seen = @{}
    foreach ($line in $lines) {
        if ($line -notmatch '^\s+Searching (?<path>\S.*\.lib):\s*$') { continue }
        $candidate = $Matches['path']
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            throw "${ModuleName}: /VERBOSE:LIB named a library that is not on disk: $candidate"
        }
        $path = Get-NormalizedPath -Path $candidate
        $key = $path.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $paths += $path
    }

    if ($paths.Count -eq 0) {
        throw "${ModuleName}: /VERBOSE:LIB reported no searched libraries"
    }

    return $paths
}

function Get-Arm64ECMapOwnerParts {
    param([Parameter(Mandatory = $true)][string]$MapOwner)

    if ($MapOwner -match '^(?<archive>[^:]+):(?<member>.+)$') {
        return [pscustomobject]@{ Archive = $Matches['archive'].ToLowerInvariant(); Member = $Matches['member'] }
    }

    return [pscustomobject]@{ Archive = ''; Member = $MapOwner }
}

function Get-Arm64ECRuntimeLibraryProvenance {
    # Binds the observed search order to the members this link map says were
    # actually selected. An owner the linker never searched is a provenance
    # error, so the recorded member list can never come from another build.
    # Linker pseudo-owners are reported, never silently dropped.
    param(
        [Parameter(Mandatory = $true)][string[]]$SearchPaths,

        [Parameter(Mandatory = $true)][object[]]$Symbols,

        [Parameter(Mandatory = $true)][string]$ModuleName,

        [Parameter(Mandatory = $true)][string]$ObjectName
    )

    $knownLinkerOwners = @('<linker-defined>', '<common>', '<absolute>')
    $archives = @{}
    foreach ($path in $SearchPaths) {
        $archives[([System.IO.Path]::GetFileNameWithoutExtension($path)).ToLowerInvariant()] = $path
    }

    $selected = @{}
    $linkerOwners = @{}
    foreach ($symbol in $Symbols) {
        if ([string]::IsNullOrEmpty($symbol.Object)) { continue }
        if ($symbol.Object -match '^<.+>$') {
            if ($knownLinkerOwners -notcontains $symbol.Object) {
                throw "${ModuleName}: link map symbol $($symbol.Name) has unknown linker owner $($symbol.Object)"
            }
            $linkerOwners[$symbol.Object] = $true
            continue
        }
        $parts = Get-Arm64ECMapOwnerParts -MapOwner $symbol.Object
        if (-not $parts.Archive) {
            if ($parts.Member -ne $ObjectName) {
                throw "${ModuleName}: link map symbol $($symbol.Name) has unexpected owner $($symbol.Object)"
            }
            continue
        }
        if (-not $archives.ContainsKey($parts.Archive)) {
            throw "${ModuleName}: link map owner $($symbol.Object) was never searched by this link"
        }
        if (-not $selected.ContainsKey($parts.Archive)) { $selected[$parts.Archive] = @{} }
        $selected[$parts.Archive][$parts.Member] = $true
    }

    $records = @()
    foreach ($path in $SearchPaths) {
        $archive = ([System.IO.Path]::GetFileNameWithoutExtension($path)).ToLowerInvariant()
        $members = @()
        if ($selected.ContainsKey($archive)) { $members = @($selected[$archive].Keys | Sort-Object) }
        $records += [ordered]@{
            name = [System.IO.Path]::GetFileName($path)
            path = $path
            sha256 = Get-FileSha256 -Path $path
            selectedMembers = $members
        }
    }

    return [pscustomobject]@{
        Libraries = $records
        LinkerOwners = @($linkerOwners.Keys | Sort-Object)
    }
}

function Resolve-Arm64ECRuntimeRoleSymbol {
    # Resolves one required role to exactly one map symbol owned by the exact
    # archive member or object the recipe names. An absent, foreign or ambiguous
    # owner fails; the first same-named symbol is never silently taken.
    param(
        [Parameter(Mandatory = $true)][object[]]$Symbols,

        [Parameter(Mandatory = $true)][hashtable]$Requirement,

        [Parameter(Mandatory = $true)][string]$ModuleName,

        [Parameter(Mandatory = $true)][object[]]$Ranges
    )

    $named = @($Symbols | Where-Object { $_.Name -ceq $Requirement.Symbol })
    if ($named.Count -eq 0) {
        throw "${ModuleName}: required $($Requirement.Role) symbol $($Requirement.Symbol) is absent from the link map"
    }

    $owned = @($named | Where-Object { $_.Object -eq $Requirement.Owner })
    if ($owned.Count -eq 0) {
        $observed = @($named | ForEach-Object { $_.Object } | Sort-Object -Unique) -join ', '
        throw "${ModuleName}: required $($Requirement.Role) symbol $($Requirement.Symbol) is owned by $observed, expected $($Requirement.Owner)"
    }
    if ($owned.Count -gt 1) {
        throw "${ModuleName}: required $($Requirement.Role) symbol $($Requirement.Symbol) is ambiguous in $($Requirement.Owner)"
    }

    $symbol = $owned[0]
    $isa = Get-Arm64ECSymbolIsa -Ranges $Ranges -Rva $symbol.Rva -Label "$ModuleName!$($symbol.Name)"
    if ($isa -ne $Requirement.Isa) {
        throw "${ModuleName}: $($Requirement.Symbol) is $isa code, expected $($Requirement.Isa)"
    }

    return [ordered]@{
        module = $ModuleName
        symbol = $symbol.Name
        owner = $symbol.Object
        role = $Requirement.Role
        kind = $Requirement.Kind
        rva = $symbol.Rva
        end = (Get-Arm64ECSymbolExtent -Symbols $Symbols -Symbol $symbol -Ranges $Ranges)
        isa = $isa
    }
}

function Resolve-Arm64ECRuntimeEntryRole {
    # The compiler's normal startup entry is an x64 fast-forward sequence, so the
    # entry role records the range the entry address really lives in instead of
    # asserting the program target's ISA at the first instruction.
    param(
        [Parameter(Mandatory = $true)][object[]]$Symbols,

        [Parameter(Mandatory = $true)][int]$EntryPoint,

        [Parameter(Mandatory = $true)][string]$ModuleName,

        [Parameter(Mandatory = $true)][object[]]$Ranges
    )

    $matched = @($Symbols | Where-Object { $_.Rva -eq $EntryPoint })
    if ($matched.Count -ne 1) {
        throw "${ModuleName}: the link map names $($matched.Count) symbols at entry RVA $('{0:x}' -f $EntryPoint), expected exactly one"
    }

    $symbol = $matched[0]
    return [ordered]@{
        module = $ModuleName
        symbol = $symbol.Name
        owner = $symbol.Object
        role = 'entry'
        kind = 'fast-forward-entry'
        rva = $EntryPoint
        end = (Get-Arm64ECSymbolExtent -Symbols $Symbols -Symbol $symbol -Ranges $Ranges)
        isa = (Get-Arm64ECSymbolIsa -Ranges $Ranges -Rva $EntryPoint -Label "$ModuleName!entry")
    }
}

function Get-Arm64ECRuntimeSelectedKind {
    # Never infers the selected view from the compiler target: a final ARM64EC PE
    # must carry the x64 machine word, CHPE version 2 metadata and a real arm64ec
    # range. A native AA64 image is rejected by name.
    param(
        [Parameter(Mandatory = $true)][string]$ModuleName,

        [Parameter(Mandatory = $true)][int]$Machine,

        [Parameter(Mandatory = $true)][int]$ChpeVersion,

        [Parameter(Mandatory = $true)][object[]]$Ranges
    )

    if ($Machine -eq 0xAA64) {
        throw "${ModuleName}: linked a native ARM64 (AA64) image, not a final ARM64EC image"
    }
    if ($Machine -ne 0x8664) {
        throw "${ModuleName}: ARM64EC runtime module reports machine $('{0:x}' -f $Machine)"
    }
    if ($ChpeVersion -lt 2) {
        throw "${ModuleName}: ARM64EC runtime module has no CHPE version 2 metadata"
    }
    if (-not @($Ranges | Where-Object { $_.Isa -eq 'arm64ec' })) {
        throw "${ModuleName}: ARM64EC runtime module has no arm64ec code range"
    }

    return 'arm64ec'
}

function Test-TsvcReusableBuild {
    param(
        [object]$Existing,

        [Parameter(Mandatory = $true)][string]$Fingerprint,

        [Parameter(Mandatory = $true)][string]$IdentityDirectory
    )

    try {
        if (-not $Existing -or [int]$Existing.schema -ne 1) { return $false }
        $binding = [string]$Existing.fingerprint | ConvertFrom-Json -AsHashtable -Depth 24
        if ($null -eq $binding -or @($binding.Keys).Count -ne 2 -or
            -not $binding.Contains('recipe') -or -not $binding.Contains('libraries')) {
            return $false
        }
        if ([string]$binding['recipe'] -cne $Fingerprint) { return $false }
        $recipe = $Fingerprint | ConvertFrom-Json -AsHashtable -Depth 24

        foreach ($field in @(
            'id', 'architecture', 'runtimeLibrary', 'floatingPoint', 'sizeMode', 'cpuModel')) {
            if ([string]$Existing.$field -cne [string]$recipe[$field]) { return $false }
        }
        if ([string]$Existing.outputDirectory -cne $IdentityDirectory) { return $false }
        if ((@($Existing.inputs) | ConvertTo-Json -Depth 16 -Compress) -cne
            (@($recipe['inputs']) | ConvertTo-Json -Depth 16 -Compress)) {
            return $false
        }
        if ([string]$Existing.toolchain.toolsetDirectory -cne [string]$recipe['toolsetDirectory'] -or
            [string]$Existing.toolchain.toolsetVersion -cne [string]$recipe['toolsetVersion'] -or
            [string]$Existing.toolchain.windowsSdkRoot -cne [string]$recipe['windowsSdkRoot'] -or
            [string]$Existing.toolchain.windowsSdkVersion -cne [string]$recipe['windowsSdkVersion']) {
            return $false
        }
        if ((@($Existing.toolchain.tools) | ConvertTo-Json -Depth 16 -Compress) -cne
            (@($recipe['tools']) | ConvertTo-Json -Depth 16 -Compress) -or
            (@($Existing.toolchain.includeDirectories) | ConvertTo-Json -Compress) -cne
            (@($recipe['includeDirectories']) | ConvertTo-Json -Compress) -or
            (@($Existing.toolchain.libraryDirectories) | ConvertTo-Json -Compress) -cne
            (@($recipe['libraryDirectories']) | ConvertTo-Json -Compress) -or
            (@($Existing.objects) | ConvertTo-Json -Depth 16 -Compress) -cne
            (@($recipe['objects']) | ConvertTo-Json -Depth 16 -Compress)) {
            return $false
        }
        $expectedModule = [ordered]@{
            file = 'tsvc.exe'
            linker = [string]$recipe['module']['linker']
            arguments = @($recipe['module']['arguments'])
        }
        if (($Existing.module | ConvertTo-Json -Depth 16 -Compress) -cne
            ($expectedModule | ConvertTo-Json -Depth 16 -Compress)) {
            return $false
        }

        $plannedArtifacts = @('tsvc.exe', 'tsvc.map', 'tsvc.pdb')
        if (-not (Test-Arm64ECRecordedArtifacts -Existing $Existing -PlannedNames $plannedArtifacts `
            -IdentityDirectory $IdentityDirectory)) {
            return $false
        }
        $expectedEntries = @('build.json', 'tsvc.exe', 'tsvc.map', 'tsvc.pdb')
        if ((@($expectedEntries | Sort-Object) -join '|') -cne
            (@(Get-Arm64ECIdentityEntries -IdentityDirectory $IdentityDirectory) -join '|')) {
            return $false
        }

        $libraries = @($Existing.toolchain.libraries)
        if ($libraries.Count -eq 0) { return $false }
        if (($libraries | ConvertTo-Json -Depth 16 -Compress) -cne
            (@($binding['libraries']) | ConvertTo-Json -Depth 16 -Compress)) {
            return $false
        }
        foreach ($library in $libraries) {
            $path = [string]$library.path
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
            if ((Get-FileSha256 -Path $path) -cne [string]$library.sha256) { return $false }
        }

        $artifacts = @{}
        foreach ($artifact in @($Existing.artifacts)) {
            $artifacts[[string]$artifact.file] = [string]$artifact.sha256
        }
        foreach ($output in @(
            @{ Field = 'executable'; Name = 'tsvc.exe' },
            @{ Field = 'map'; Name = 'tsvc.map' },
            @{ Field = 'pdb'; Name = 'tsvc.pdb' }
        )) {
            $record = $Existing.outputs.($output.Field)
            if ([string]$record.path -cne (Join-Path $IdentityDirectory $output.Name) -or
                [string]$record.sha256 -cne $artifacts[$output.Name]) {
                return $false
            }
        }
        return $true
    } catch {
        return $false
    }
}

function Test-TsvcIndex {
    param(
        [Parameter(Mandatory = $true)][string]$Path,

        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Expected
    )

    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
        $actual = Get-Content -LiteralPath $Path -Raw -Encoding utf8 |
            ConvertFrom-Json -AsHashtable -Depth 16
        if ($null -eq $actual -or -not ($actual -is [System.Collections.IDictionary])) {
            return $false
        }
        return (($actual | ConvertTo-Json -Depth 16 -Compress) -ceq
            ($Expected | ConvertTo-Json -Depth 16 -Compress))
    } catch {
        return $false
    }
}

# Guard: Cpp mode rejects a single RuntimeLibrary override
$workspaceRoot = Split-Path -Parent $PSScriptRoot
if ($SampleSet -eq 'Cpp' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Cpp builds both MT and MD; RuntimeLibrary applies only to the C sample.'
}
if ($SampleSet -eq 'Arm64EC' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Arm64EC foundation uses no CRT; RuntimeLibrary applies only to the C sample.'
}
if ($SampleSet -eq 'Arm64ECRuntime' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Arm64ECRuntime builds both MT and MD; RuntimeLibrary applies only to the C sample.'
}
if ($SampleSet -eq 'Tsvc' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Tsvc builds both MT and MD; RuntimeLibrary applies only to the C sample.'
}
if ($VerifyOnly -and $SampleSet -notin @('Arm64EC', 'Tsvc')) {
    throw 'VerifyOnly applies only to the ARM64EC foundation or TSVC matrix.'
}

if ($SampleSet -eq 'Tsvc') {
    $tsvcDescriptorHelper = Get-NormalizedPath -Path (
        Join-Path $PSScriptRoot 'tsvc-build-descriptors.ps1')
    Assert-File -Path $tsvcDescriptorHelper
    . $tsvcDescriptorHelper

    $tsvcRoot = Get-NormalizedPath -Path (Join-Path $workspaceRoot 'build/guests/tsvc')
    $tsvcSourceDirectory = Get-NormalizedPath -Path (Join-Path $workspaceRoot 'TSVC')
    $tsvcConfig = Get-NormalizedPath -Path (
        Join-Path $workspaceRoot 'Qiling/examples/src/windows/tsvc/tsvc_size_min.h')
    $tsvcSourceNames = @('tsc.c', 'dummy.c', 'tsvc_platform.h')
    foreach ($name in $tsvcSourceNames) {
        Assert-File -Path (Join-Path $tsvcSourceDirectory $name)
    }
    Assert-File -Path $tsvcConfig

    # Validate the complete cross- and host-toolchain before touching build/guests/tsvc.
    $tsvcToolsetLibraries = @(
        'libcmt.lib', 'msvcrt.lib', 'libvcruntime.lib', 'vcruntime.lib', 'oldnames.lib')
    $tsvcToolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot `
        -CrtLibraryName 'libcmt.lib' -RequiredLibraries $tsvcToolsetLibraries `
        -RequiredTools @(
            'bin/Hostx64/arm64/cl.exe', 'bin/Hostx64/arm64/link.exe',
            'bin/Hostx64/x64/cl.exe', 'bin/Hostx64/x64/link.exe'
        )
    $tsvcToolsetDirectory = Get-NormalizedPath -Path $tsvcToolset.Directory
    $tsvcSdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion `
        -RequiredUmArchitectures @('arm64', 'x64')
    $tsvcSdkRoot = Get-NormalizedPath -Path $tsvcSdk.Root
    $tsvcToolsetInclude = Get-NormalizedPath -Path (Join-Path $tsvcToolsetDirectory 'include')
    $tsvcSdkIncludes = @(
        (Get-NormalizedPath -Path $tsvcSdk.UcrtInclude),
        (Get-NormalizedPath -Path $tsvcSdk.SharedInclude),
        (Get-NormalizedPath -Path $tsvcSdk.UmInclude)
    )
    $tsvcToolPaths = [ordered]@{
        arm64Compiler = Get-NormalizedPath -Path (
            Join-Path $tsvcToolsetDirectory 'bin/Hostx64/arm64/cl.exe')
        arm64Linker = Get-NormalizedPath -Path (
            Join-Path $tsvcToolsetDirectory 'bin/Hostx64/arm64/link.exe')
        x64Compiler = Get-NormalizedPath -Path (
            Join-Path $tsvcToolsetDirectory 'bin/Hostx64/x64/cl.exe')
        x64Linker = Get-NormalizedPath -Path (
            Join-Path $tsvcToolsetDirectory 'bin/Hostx64/x64/link.exe')
    }
    foreach ($path in $tsvcToolPaths.Values) { Assert-File -Path $path }
    foreach ($path in @($tsvcToolsetInclude) + $tsvcSdkIncludes) { Assert-Directory -Path $path }

    $tsvcLibraryDirectories = [ordered]@{}
    foreach ($architecture in @('arm64', 'x64')) {
        $directories = @(
            (Get-NormalizedPath -Path (Join-Path $tsvcToolsetDirectory "lib/$architecture")),
            (Get-NormalizedPath -Path (
                Join-Path $tsvcSdkRoot "Lib/$($tsvcSdk.Version)/ucrt/$architecture")),
            (Get-NormalizedPath -Path (
                Join-Path $tsvcSdkRoot "Lib/$($tsvcSdk.Version)/um/$architecture"))
        )
        foreach ($path in $directories) { Assert-Directory -Path $path }
        foreach ($library in $tsvcToolsetLibraries) {
            Assert-File -Path (Join-Path $directories[0] $library)
        }
        foreach ($library in @('libucrt.lib', 'ucrt.lib')) {
            Assert-File -Path (Join-Path $directories[1] $library)
        }
        Assert-File -Path (Join-Path $directories[2] 'kernel32.lib')
        $tsvcLibraryDirectories[$architecture] = $directories
    }
    $tsvcArm64ECSupplementalLibraryDirectory = Get-NormalizedPath -Path (
        Join-Path $tsvcToolsetDirectory 'lib/arm64ec')
    Assert-Directory -Path $tsvcArm64ECSupplementalLibraryDirectory
    Assert-File -Path (
        Join-Path $tsvcArm64ECSupplementalLibraryDirectory 'chkstk_arm64ec.obj')
    $tsvcLibraryDirectories['arm64ec'] = @(
        $tsvcArm64ECSupplementalLibraryDirectory
    ) + @($tsvcLibraryDirectories['arm64'])

    $tsvcInputRecords = @()
    foreach ($name in $tsvcSourceNames) {
        $path = Get-NormalizedPath -Path (Join-Path $tsvcSourceDirectory $name)
        $tsvcInputRecords += [ordered]@{
            name = $name
            path = $path
            sha256 = Get-FileSha256 -Path $path
            consumed = $true
        }
    }
    $tsvcInputRecords += [ordered]@{
        name = 'tsvc_size_min.h'
        path = $tsvcConfig
        sha256 = Get-FileSha256 -Path $tsvcConfig
        consumed = $true
    }

    $tsvcBuilds = @(Get-TsvcBuildDescriptors)
    $tsvcExpectedIndex = [ordered]@{
        schema = 1
        sampleSet = 'tsvc'
        cpuModel = 'ARM64_A72'
        samples = @($tsvcBuilds | ForEach-Object {
            [ordered]@{
                id = $_.Id
                architecture = $_.Architecture
                runtimeLibrary = $_.RuntimeLibrary
                floatingPoint = $_.FloatingPoint
                sizeMode = $_.SizeMode
                cpuModel = $_.CpuModel
                manifest = "$($_.Id)/build.json"
            }
        })
    }

    $tsvcEnvironmentNames = @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH', 'PATH')
    $tsvcPreviousEnvironment = @{}
    foreach ($name in $tsvcEnvironmentNames) {
        $tsvcPreviousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }

    $tsvcSamples = @()
    $tsvcVerifyFailures = @()
    try {
        foreach ($name in @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH')) {
            [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        }
        $env:PATH = "$(Split-Path -Parent $tsvcToolPaths.arm64Compiler);" +
            "$(Split-Path -Parent $tsvcToolPaths.x64Compiler);$($tsvcPreviousEnvironment['PATH'])"

        foreach ($build in $tsvcBuilds) {
            $targetArchitecture = $build.Architecture
            $compiler = if ($build.Architecture -eq 'x64') {
                $tsvcToolPaths.x64Compiler
            } else {
                $tsvcToolPaths.arm64Compiler
            }
            $linker = if ($build.Architecture -eq 'x64') {
                $tsvcToolPaths.x64Linker
            } else {
                $tsvcToolPaths.arm64Linker
            }
            $machine = @{
                arm64 = 'ARM64'
                arm64ec = 'ARM64EC'
                x64 = 'X64'
            }[$build.Architecture]
            $identityDirectory = Get-NormalizedPath -Path (Join-Path $tsvcRoot $build.Id)
            $workDirectory = Get-NormalizedPath -Path (
                Join-Path $tsvcRoot ".work/$($build.Id.Replace('/', '-'))")
            $manifestFile = Join-Path $identityDirectory 'build.json'
            $executable = Join-Path $identityDirectory 'tsvc.exe'
            $mapFile = Join-Path $identityDirectory 'tsvc.map'
            $programPdb = Join-Path $identityDirectory 'tsvc.pdb'

            $commonCompilerArguments = @(
                '/nologo', '/W4', '/O2', '/GL-', '/Zi', '/TC', '/std:c17', '/Brepro',
                "/fp:$($build.FloatingPoint)", "/$($build.RuntimeLibrary)",
                "/pathmap:$workspaceRoot=."
            )
            if ($build.Architecture -eq 'arm64ec') {
                $commonCompilerArguments += @('/arm64EC', '/arch:armv8.0')
            } elseif ($build.Architecture -eq 'arm64') {
                $commonCompilerArguments += '/arch:armv8.0'
            }
            foreach ($directory in @($tsvcSourceDirectory, $tsvcToolsetInclude) + $tsvcSdkIncludes) {
                $commonCompilerArguments += "/I$directory"
            }
            if ($build.SizeMode -eq 'reduced') {
                $commonCompilerArguments += "/DTSVC_CONFIG=`"$tsvcConfig`""
            }

            $plannedObjects = @()
            foreach ($sourceName in @('tsc.c', 'dummy.c')) {
                $baseName = [System.IO.Path]::GetFileNameWithoutExtension($sourceName)
                $sourcePath = Get-NormalizedPath -Path (Join-Path $tsvcSourceDirectory $sourceName)
                $objectPath = Join-Path $workDirectory "$baseName.obj"
                $compilerPdb = Join-Path $workDirectory "$baseName.pdb"
                $arguments = @($commonCompilerArguments) + @(
                    "/Fo$objectPath", "/Fd$compilerPdb", '/c', $sourcePath)
                $plannedObjects += [pscustomobject]@{
                    Name = $baseName
                    Source = $sourceName
                    Path = $objectPath
                    CompilerPdb = $compilerPdb
                    Arguments = $arguments
                }
            }

            $linkArguments = @(
                '/nologo', "/MACHINE:$machine", '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO',
                '/DEBUG:FULL', '/OPT:NOICF', '/Brepro', '/PDBALTPATH:%_PDB%', '/VERBOSE:LIB',
                "/MAP:$mapFile", "/PDB:$programPdb", "/OUT:$executable"
            )
            $linkArguments += @($plannedObjects | ForEach-Object { $_.Path })
            foreach ($directory in @($tsvcLibraryDirectories[$targetArchitecture])) {
                $linkArguments += "/LIBPATH:$directory"
            }

            $toolRecords = @(
                [ordered]@{ role = 'compiler'; path = $compiler; sha256 = Get-FileSha256 -Path $compiler },
                [ordered]@{ role = 'linker'; path = $linker; sha256 = Get-FileSha256 -Path $linker }
            )
            $fingerprintInputs = @($tsvcInputRecords | ForEach-Object {
                [ordered]@{
                    name = $_.name
                    path = $_.path
                    sha256 = $_.sha256
                    consumed = $(if ($_.name -eq 'tsvc_size_min.h') {
                        $build.SizeMode -eq 'reduced'
                    } else { $true })
                }
            })
            $fingerprint = [ordered]@{
                schema = 1
                builder = [ordered]@{
                    path = Get-NormalizedPath -Path $PSCommandPath
                    sha256 = Get-FileSha256 -Path $PSCommandPath
                }
                descriptorHelper = [ordered]@{
                    path = $tsvcDescriptorHelper
                    sha256 = Get-FileSha256 -Path $tsvcDescriptorHelper
                }
                id = $build.Id
                architecture = $build.Architecture
                runtimeLibrary = $build.RuntimeLibrary
                floatingPoint = $build.FloatingPoint
                sizeMode = $build.SizeMode
                cpuModel = $build.CpuModel
                inputs = $fingerprintInputs
                toolsetDirectory = $tsvcToolsetDirectory
                toolsetVersion = $tsvcToolset.Version.ToString()
                windowsSdkRoot = $tsvcSdkRoot
                windowsSdkVersion = $tsvcSdk.Version
                tools = $toolRecords
                includeDirectories = @($tsvcSourceDirectory, $tsvcToolsetInclude) + $tsvcSdkIncludes
                libraryDirectories = @($tsvcLibraryDirectories[$targetArchitecture])
                artifacts = @('tsvc.exe', 'tsvc.map', 'tsvc.pdb')
                objects = @($plannedObjects | ForEach-Object {
                    [ordered]@{
                        name = $_.Name
                        source = $_.Source
                        compiler = $compiler
                        arguments = $_.Arguments
                    }
                })
                module = [ordered]@{ linker = $linker; arguments = $linkArguments }
            }
            $fingerprintText = $fingerprint | ConvertTo-Json -Depth 16 -Compress

            $existing = $null
            if (Test-Path -LiteralPath $manifestFile -PathType Leaf) {
                try {
                    $existing = Get-Content -LiteralPath $manifestFile -Raw -Encoding utf8 |
                        ConvertFrom-Json
                } catch {
                    $existing = $null
                }
            }
            $reusable = Test-TsvcReusableBuild -Existing $existing -Fingerprint $fingerprintText `
                -IdentityDirectory $identityDirectory

            if ($VerifyOnly) {
                if ($reusable) {
                    Write-Host "Reusing verified TSVC identity $($build.Id)"
                } else {
                    Write-Host "TSVC identity is not reusable: $($build.Id)"
                    $tsvcVerifyFailures += $build.Id
                }
                continue
            }

            if ($reusable) {
                Write-Host "Reusing verified TSVC identity $($build.Id)"
                $tsvcSamples += $build
                continue
            }

            if (Test-Path -LiteralPath $identityDirectory -PathType Container) {
                Remove-Item -LiteralPath $identityDirectory -Recurse -Force
            }
            if (Test-Path -LiteralPath $workDirectory -PathType Container) {
                Remove-Item -LiteralPath $workDirectory -Recurse -Force
            }
            New-Item -ItemType Directory -Path $identityDirectory -Force | Out-Null
            New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null

            try {
                $objectRecords = @()
                foreach ($object in $plannedObjects) {
                    $compileResult = Invoke-Arm64ECCapturedTool -FilePath $compiler `
                        -Arguments $object.Arguments -WorkingDirectory $workDirectory
                    if ($compileResult.ExitCode -ne 0) {
                        throw "Compiling TSVC $($object.Source) for '$($build.Id)' failed with exit code $($compileResult.ExitCode).$([Environment]::NewLine)$($compileResult.StandardOutput)$($compileResult.StandardError)"
                    }
                    Assert-File -Path $object.Path
                    $objectRecords += [ordered]@{
                        name = $object.Name
                        source = $object.Source
                        compiler = $compiler
                        arguments = $object.Arguments
                    }
                }

                $linkResult = Invoke-Arm64ECCapturedTool -FilePath $linker `
                    -Arguments $linkArguments -WorkingDirectory $workDirectory
                if ($linkResult.ExitCode -ne 0) {
                    throw "Linking TSVC '$($build.Id)' failed with exit code $($linkResult.ExitCode).$([Environment]::NewLine)$($linkResult.StandardOutput)$($linkResult.StandardError)"
                }
                foreach ($path in @($executable, $mapFile, $programPdb)) { Assert-File -Path $path }
                $searchedLibraries = Get-Arm64ECRuntimeSearchedLibraries `
                    -LinkOutput ($linkResult.StandardOutput + $linkResult.StandardError) `
                    -ModuleName $build.Id
                $libraryRecords = @($searchedLibraries | ForEach-Object {
                    [ordered]@{ path = $_; sha256 = Get-FileSha256 -Path $_ }
                })
                $artifactRecords = @(
                    [ordered]@{ file = 'tsvc.exe'; sha256 = Get-FileSha256 -Path $executable },
                    [ordered]@{ file = 'tsvc.map'; sha256 = Get-FileSha256 -Path $mapFile },
                    [ordered]@{ file = 'tsvc.pdb'; sha256 = Get-FileSha256 -Path $programPdb }
                )
                $boundFingerprint = [ordered]@{
                    recipe = $fingerprintText
                    libraries = $libraryRecords
                } | ConvertTo-Json -Depth 16 -Compress
                $manifest = [ordered]@{
                    schema = 1
                    id = $build.Id
                    architecture = $build.Architecture
                    runtimeLibrary = $build.RuntimeLibrary
                    floatingPoint = $build.FloatingPoint
                    sizeMode = $build.SizeMode
                    cpuModel = $build.CpuModel
                    outputDirectory = $identityDirectory
                    inputs = $fingerprintInputs
                    toolchain = [ordered]@{
                        toolsetDirectory = $tsvcToolsetDirectory
                        toolsetVersion = $tsvcToolset.Version.ToString()
                        windowsSdkRoot = $tsvcSdkRoot
                        windowsSdkVersion = $tsvcSdk.Version
                        tools = $toolRecords
                        includeDirectories = @($tsvcSourceDirectory, $tsvcToolsetInclude) +
                            $tsvcSdkIncludes
                        libraryDirectories = @($tsvcLibraryDirectories[$targetArchitecture])
                        libraries = $libraryRecords
                    }
                    objects = $objectRecords
                    module = [ordered]@{
                        file = 'tsvc.exe'
                        linker = $linker
                        arguments = $linkArguments
                    }
                    artifacts = $artifactRecords
                    outputs = [ordered]@{
                        executable = [ordered]@{
                            path = $executable
                            sha256 = Get-FileSha256 -Path $executable
                        }
                        map = [ordered]@{
                            path = $mapFile
                            sha256 = Get-FileSha256 -Path $mapFile
                        }
                        pdb = [ordered]@{
                            path = $programPdb
                            sha256 = Get-FileSha256 -Path $programPdb
                        }
                    }
                    fingerprint = $boundFingerprint
                }
                Write-Arm64ECJsonIfChanged -Path $manifestFile -Value $manifest -Depth 16
                $presentEntries = @(Get-Arm64ECIdentityEntries -IdentityDirectory $identityDirectory)
                $expectedEntries = @('build.json', 'tsvc.exe', 'tsvc.map', 'tsvc.pdb')
                if ((@($expectedEntries | Sort-Object) -join '|') -cne ($presentEntries -join '|')) {
                    throw "$($build.Id): generated an unexpected identity entry: $($presentEntries -join ', ')"
                }
            } finally {
                if (Test-Path -LiteralPath $workDirectory -PathType Container) {
                    Remove-Item -LiteralPath $workDirectory -Recurse -Force
                }
            }
            $tsvcSamples += $build
        }
    } finally {
        foreach ($name in $tsvcEnvironmentNames) {
            [Environment]::SetEnvironmentVariable($name, $tsvcPreviousEnvironment[$name], 'Process')
        }
        $workRoot = Join-Path $tsvcRoot '.work'
        if (-not $VerifyOnly -and (Test-Path -LiteralPath $workRoot -PathType Container) -and
            -not (Get-ChildItem -LiteralPath $workRoot -Force)) {
            Remove-Item -LiteralPath $workRoot -Force
        }
    }

    if ($VerifyOnly) {
        $tsvcIndexPath = Join-Path $tsvcRoot 'samples.json'
        if (-not (Test-TsvcIndex -Path $tsvcIndexPath -Expected $tsvcExpectedIndex)) {
            $tsvcVerifyFailures += 'samples.json'
        }
        if ($tsvcVerifyFailures.Count -gt 0) {
            throw "TSVC verification refused reuse for: $($tsvcVerifyFailures -join ', ')"
        }
        Write-Host 'Verified TSVC matrix reuse; no output was written.'
        exit 0
    }

    New-Item -ItemType Directory -Path $tsvcRoot -Force | Out-Null
    Write-Arm64ECJsonIfChanged -Path (Join-Path $tsvcRoot 'samples.json') `
        -Value $tsvcExpectedIndex -Depth 8
    exit 0
}

if ($SampleSet -eq 'Arm64ECRuntime') {
    $runtimeRoot = Get-NormalizedPath -Path (Join-Path $workspaceRoot 'build/guests/arm64ec_windows_runtime')
    $windowsSourceDirectory = Get-NormalizedPath -Path (Join-Path $workspaceRoot 'Qiling/examples/src/windows')
    $cppSourceDirectory = Get-NormalizedPath -Path (Join-Path $windowsSourceDirectory 'except')
    $cppEventHeader = Get-NormalizedPath -Path (Join-Path $cppSourceDirectory 'CppTestEvents.h')
    $runtimeSources = @(
        [pscustomobject]@{ Name = 'c-hello'; IsCpp = $false
            Source = (Get-NormalizedPath -Path (Join-Path $windowsSourceDirectory 'hello.c')) },
        [pscustomobject]@{ Name = 'cpp-hello'; IsCpp = $true
            Source = (Get-NormalizedPath -Path (Join-Path $cppSourceDirectory 'CppHelloWorld.cpp')) },
        [pscustomobject]@{ Name = 'cpp-types'; IsCpp = $true
            Source = (Get-NormalizedPath -Path (Join-Path $cppSourceDirectory 'TestCppTypes.cpp')) }
    )
    foreach ($runtimeSource in $runtimeSources) { Assert-File -Path $runtimeSource.Source }
    Assert-File -Path $cppEventHeader

    $runtimeToolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot `
        -CrtLibraryName 'libcmt.lib' -RequiredLibraries @(
            'libcmt.lib', 'msvcrt.lib', 'libcpmt.lib', 'msvcprt.lib',
            'libvcruntime.lib', 'vcruntime.lib', 'oldnames.lib'
        ) -RequiredTools @(
            'bin/Hostx64/arm64/cl.exe', 'bin/Hostx64/arm64/link.exe',
            'bin/Hostx64/x64/lib.exe', 'bin/Hostx64/x64/dumpbin.exe'
        )
    $runtimeToolsetDirectory = Get-NormalizedPath -Path $runtimeToolset.Directory
    $runtimeSdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion
    $runtimeToolsetInclude = Get-NormalizedPath -Path (Join-Path $runtimeToolsetDirectory 'include')
    $runtimeToolsetLib = Get-NormalizedPath -Path (Join-Path $runtimeToolsetDirectory 'lib/arm64')
    $runtimeUcrtLib = Get-NormalizedPath -Path $runtimeSdk.UcrtLib
    $runtimeUmLib = Get-NormalizedPath -Path $runtimeSdk.UmLib
    Assert-Directory -Path $runtimeToolsetInclude
    Assert-Directory -Path $runtimeToolsetLib
    Assert-Directory -Path $runtimeUcrtLib
    Assert-Directory -Path $runtimeUmLib

    # lib.exe is part of the recorded inventory even though these single-module
    # executables need no generated import library.
    $runtimeToolPaths = [ordered]@{
        arm64Compiler = 'bin/Hostx64/arm64/cl.exe'
        arm64Linker = 'bin/Hostx64/arm64/link.exe'
        librarian = 'bin/Hostx64/x64/lib.exe'
        dumpbin = 'bin/Hostx64/x64/dumpbin.exe'
    }
    $runtimeTools = [ordered]@{}
    $runtimeToolRecords = @()
    foreach ($role in $runtimeToolPaths.Keys) {
        $toolPath = Get-NormalizedPath -Path (Join-Path $runtimeToolsetDirectory $runtimeToolPaths[$role])
        Assert-File -Path $toolPath
        $runtimeTools[$role] = $toolPath
        $runtimeToolRecords += [ordered]@{ role = $role; path = $toolPath; sha256 = Get-FileSha256 -Path $toolPath }
    }

    # The ambient INCLUDE/LIB/LIBPATH variables are cleared below, so these two
    # lists are the compiler's and the linker's complete recorded search order.
    $runtimeIncludeDirectories = @(
        $windowsSourceDirectory,
        $cppSourceDirectory,
        $runtimeToolsetInclude,
        (Get-NormalizedPath -Path $runtimeSdk.UcrtInclude),
        (Get-NormalizedPath -Path $runtimeSdk.SharedInclude),
        (Get-NormalizedPath -Path $runtimeSdk.UmInclude)
    )
    $runtimeIncludeArguments = @($runtimeIncludeDirectories | ForEach-Object { "/I$_" })
    $runtimeLibraryDirectories = @($runtimeToolsetLib, $runtimeUcrtLib, $runtimeUmLib)

    # Required role bodies per identity. The static identities name the archive
    # member that must own the body, so a similarly named import thunk cannot
    # satisfy a /MT CRT, C++ or RTTI requirement.
    $runtimeRoleTable = @{
        'c-hello' = @{
            MT = @(
                @{ Symbol = '#mainCRTStartup'; Role = 'startup'; Owner = 'LIBCMT:exe_main.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#main'; Role = 'main'; Owner = 'sample.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#printf'; Role = 'c-formatted-output'; Owner = 'sample.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#exit'; Role = 'normal-exit'; Owner = 'libucrt:exit.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#malloc'; Role = 'crt-heap'; Owner = 'libucrt:malloc.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#memset'; Role = 'crt-memory'; Owner = 'libvcruntime:memset.obj'; Isa = 'arm64ec'; Kind = 'body' }
            )
            MD = @(
                @{ Symbol = '#mainCRTStartup'; Role = 'startup'; Owner = 'MSVCRT:exe_main.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#main'; Role = 'main'; Owner = 'sample.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#printf'; Role = 'c-formatted-output'; Owner = 'sample.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#exit'; Role = 'normal-exit'; Owner = 'ucrt:api-ms-win-crt-runtime-l1-1-0.dll'; Isa = 'arm64ec'; Kind = 'import-thunk' }
            )
        }
        'cpp-hello' = @{
            MT = @(
                @{ Symbol = '#mainCRTStartup'; Role = 'startup'; Owner = 'LIBCMT:exe_main.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#main'; Role = 'main'; Owner = 'sample.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#exit'; Role = 'normal-exit'; Owner = 'libucrt:exit.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#malloc'; Role = 'crt-heap'; Owner = 'libucrt:malloc.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#memset'; Role = 'crt-memory'; Owner = 'libvcruntime:memset.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '??0_Init_cout@std@@$$hQEAA@XZ'; Role = 'cpp-stream-init'; Owner = 'libcpmt:cout.obj'; Isa = 'arm64ec'; Kind = 'body' }
            )
            MD = @(
                @{ Symbol = '#mainCRTStartup'; Role = 'startup'; Owner = 'MSVCRT:exe_main.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#main'; Role = 'main'; Owner = 'sample.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#exit'; Role = 'normal-exit'; Owner = 'ucrt:api-ms-win-crt-runtime-l1-1-0.dll'; Isa = 'arm64ec'; Kind = 'import-thunk' },
                @{ Symbol = '?uncaught_exception@std@@$$hYA_NXZ'; Role = 'cpp-stream-support'; Owner = 'msvcprt:MSVCP140.dll'; Isa = 'arm64ec'; Kind = 'import-thunk' }
            )
        }
        'cpp-types' = @{
            MT = @(
                @{ Symbol = '#mainCRTStartup'; Role = 'startup'; Owner = 'LIBCMT:exe_main.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#main'; Role = 'main'; Owner = 'sample.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#exit'; Role = 'normal-exit'; Owner = 'libucrt:exit.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#malloc'; Role = 'crt-heap'; Owner = 'libucrt:malloc.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#memset'; Role = 'crt-memory'; Owner = 'libvcruntime:memset.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '??0_Init_cout@std@@$$hQEAA@XZ'; Role = 'cpp-stream-init'; Owner = 'libcpmt:cout.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#__RTtypeid'; Role = 'cpp-rtti-typeid'; Owner = 'libvcruntime:rtti.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#__RTDynamicCast'; Role = 'cpp-rtti-dynamic-cast'; Owner = 'libvcruntime:rtti.obj'; Isa = 'arm64ec'; Kind = 'body' }
            )
            MD = @(
                @{ Symbol = '#mainCRTStartup'; Role = 'startup'; Owner = 'MSVCRT:exe_main.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#main'; Role = 'main'; Owner = 'sample.obj'; Isa = 'arm64ec'; Kind = 'body' },
                @{ Symbol = '#exit'; Role = 'normal-exit'; Owner = 'ucrt:api-ms-win-crt-runtime-l1-1-0.dll'; Isa = 'arm64ec'; Kind = 'import-thunk' },
                @{ Symbol = '?uncaught_exception@std@@$$hYA_NXZ'; Role = 'cpp-stream-support'; Owner = 'msvcprt:MSVCP140.dll'; Isa = 'arm64ec'; Kind = 'import-thunk' },
                @{ Symbol = '#__RTDynamicCast'; Role = 'cpp-rtti-dynamic-cast'; Owner = 'vcruntime:VCRUNTIME140.dll'; Isa = 'arm64ec'; Kind = 'import-thunk' }
            )
        }
    }
    $runtimeCppDataSymbols = @('ql_cpp_event_count', 'ql_cpp_events', 'ql_cpp_failures')

    $runtimeBuilds = @()
    foreach ($runtimeSource in $runtimeSources) {
        foreach ($linkage in @('MT', 'MD')) {
            $inputPaths = @($runtimeSource.Source)
            if ($runtimeSource.IsCpp) { $inputPaths += $cppEventHeader }
            $runtimeBuilds += [pscustomobject]@{
                Id = "$linkage/$($runtimeSource.Name)"
                Sample = $runtimeSource.Name
                RuntimeLibrary = $linkage
                SourceFile = $runtimeSource.Source
                IsCpp = $runtimeSource.IsCpp
                Inputs = $inputPaths
                OutputDirectory = (Get-NormalizedPath -Path (Join-Path $runtimeRoot "$linkage/$($runtimeSource.Name)"))
            }
        }
    }

    $runtimeEnvironmentNames = @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH', 'PATH')
    $runtimePreviousEnvironment = @{}
    foreach ($name in $runtimeEnvironmentNames) {
        $runtimePreviousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }

    $runtimeSamples = @()
    try {
        foreach ($name in @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH')) {
            [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        }
        $env:PATH = "$(Split-Path -Parent $runtimeTools['arm64Compiler']);$(Split-Path -Parent $runtimeTools['dumpbin']);$($runtimePreviousEnvironment['PATH'])"

        foreach ($build in $runtimeBuilds) {
            $identityDirectory = $build.OutputDirectory
            $manifestFile = Join-Path $identityDirectory 'build.json'
            $objectFile = Join-Path $identityDirectory 'sample.obj'
            $compilerPdb = Join-Path $identityDirectory 'sample-compiler.pdb'
            $executable = Join-Path $identityDirectory 'sample.exe'
            $mapFile = Join-Path $identityDirectory 'sample.map'
            $programPdb = Join-Path $identityDirectory 'sample.pdb'

            # Normal CRT startup and normal default-library selection: no /ENTRY,
            # no /NODEFAULTLIB, no /GS- and no custom load-config object.
            $compilerArguments = @('/nologo', '/W4', "/$($build.RuntimeLibrary)", '/GL-', '/Zi',
                '/arm64EC', '/arch:armv8.0', '/Od', '/Ob0')
            if ($build.IsCpp) {
                $compilerArguments += @('/TP', '/EHsc', '/GR', '/DQL_CPP_ACCEPTANCE=1')
            } else {
                $compilerArguments += '/TC'
            }
            $compilerArguments += $runtimeIncludeArguments
            $compilerArguments += @("/Fo$objectFile", "/Fd$compilerPdb", '/c', $build.SourceFile)

            $moduleArguments = @('/nologo', '/MACHINE:ARM64EC', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO',
                '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB',
                "/MAP:$mapFile", "/PDB:$programPdb", "/OUT:$executable")
            $moduleArguments += $objectFile
            foreach ($directory in $runtimeLibraryDirectories) { $moduleArguments += "/LIBPATH:$directory" }

            $plannedArtifacts = @('sample.obj', 'sample-compiler.pdb', 'sample.exe', 'sample.map', 'sample.pdb')
            $sourceHashes = [ordered]@{}
            foreach ($inputPath in $build.Inputs) {
                $sourceHashes[[System.IO.Path]::GetFileName($inputPath)] = Get-FileSha256 -Path $inputPath
            }
            $fingerprint = [ordered]@{
                recipeSchema = 1
                builder = Get-FileSha256 -Path $PSCommandPath
                id = $build.Id
                sample = $build.Sample
                runtimeLibrary = $build.RuntimeLibrary
                optimization = 'Od'
                cpuModel = 'ARM64_A72'
                entryArchitecture = 'arm64ec'
                sources = $sourceHashes
                toolsetDirectory = $runtimeToolsetDirectory
                toolsetVersion = $runtimeToolset.Version.ToString()
                windowsSdkVersion = $runtimeSdk.Version
                tools = $runtimeToolRecords
                includeDirectories = $runtimeIncludeDirectories
                libraryDirectories = $runtimeLibraryDirectories
                artifacts = $plannedArtifacts
                objects = @([ordered]@{
                    name = 'sample'; compiler = $runtimeTools['arm64Compiler']; arguments = $compilerArguments })
                modules = @([ordered]@{
                    name = 'sample.exe'; linker = $runtimeTools['arm64Linker']; arguments = $moduleArguments })
            }
            $fingerprintText = $fingerprint | ConvertTo-Json -Depth 12 -Compress

            $existing = $null
            if (Test-Path -LiteralPath $manifestFile -PathType Leaf) {
                try {
                    $existing = Get-Content -LiteralPath $manifestFile -Raw -Encoding utf8 | ConvertFrom-Json
                } catch {
                    $existing = $null
                }
            }
            if (Test-Arm64ECRuntimeReusableBuild -Existing $existing `
                -Fingerprint $fingerprintText -IdentityDirectory $identityDirectory `
                -Dumpbin $runtimeTools['dumpbin']) {
                Write-Host "Reusing verified ARM64EC runtime identity $($build.Id)"
                $runtimeSamples += [pscustomobject]@{ Id = $build.Id }
                continue
            }

            if (Test-Path -LiteralPath $identityDirectory -PathType Container) {
                Remove-Item -LiteralPath $identityDirectory -Recurse -Force
            }
            New-Item -ItemType Directory -Path $identityDirectory -Force | Out-Null

            $compileResult = Invoke-Arm64ECCapturedTool -FilePath $runtimeTools['arm64Compiler'] `
                -Arguments $compilerArguments -WorkingDirectory $identityDirectory
            if ($compileResult.ExitCode -ne 0) {
                throw "Compiling the ARM64EC runtime sample '$($build.Id)' failed with exit code $($compileResult.ExitCode).$([Environment]::NewLine)$($compileResult.StandardOutput)$($compileResult.StandardError)"
            }
            Assert-File -Path $objectFile
            Assert-File -Path $compilerPdb

            $linkResult = Invoke-Arm64ECCapturedTool -FilePath $runtimeTools['arm64Linker'] `
                -Arguments $moduleArguments -WorkingDirectory $identityDirectory
            if ($linkResult.ExitCode -ne 0) {
                throw "Linking the ARM64EC runtime sample '$($build.Id)' failed with exit code $($linkResult.ExitCode).$([Environment]::NewLine)$($linkResult.StandardOutput)$($linkResult.StandardError)"
            }
            foreach ($path in @($executable, $mapFile, $programPdb)) { Assert-File -Path $path }

            # No generated entry is ignored: anything the toolchain produced whose
            # path relative to the identity directory the artifact set does not name
            # fails this identity.
            $generatedEntries = @(Get-Arm64ECIdentityEntries -IdentityDirectory $identityDirectory)
            $plannedEntries = @($plannedArtifacts | ForEach-Object { $_.ToLowerInvariant() })
            $unrecordedFiles = @($generatedEntries | Where-Object { $plannedEntries -notcontains $_ })
            if ($unrecordedFiles.Count -gt 0) {
                throw "$($build.Id): the toolchain generated unrecorded output: $($unrecordedFiles -join ', ')"
            }

            $searchedLibraries = Get-Arm64ECRuntimeSearchedLibraries -LinkOutput $linkResult.StandardOutput `
                -ModuleName $build.Id

            $facts = Get-Arm64ECModuleFacts -Dumpbin $runtimeTools['dumpbin'] -ModulePath $executable
            $hybridRanges = Get-Arm64ECHybridRanges -Dumpbin $runtimeTools['dumpbin'] -ModulePath $executable
            $chpeVersion = Get-Arm64ECHybridMetadataVersion -Dumpbin $runtimeTools['dumpbin'] -ModulePath $executable
            $header = Get-Arm64ECHeaderFacts -ModulePath $executable
            $selectedKind = Get-Arm64ECRuntimeSelectedKind -ModuleName $build.Id -Machine $facts.Machine `
                -ChpeVersion $chpeVersion -Ranges $hybridRanges
            if ($header.machine -ne $facts.Machine) {
                throw "$($build.Id): the PE header machine word disagrees with the dumpbin machine"
            }

            if ($build.RuntimeLibrary -eq 'MT') {
                foreach ($import in $facts.Imports) {
                    if ($import -match '^(ucrtbase|vcruntime|msvcp|msvcr|api-ms-win-crt-)') {
                        throw "$($build.Id): a static runtime identity must not import $import"
                    }
                }
            } elseif (-not @($facts.Imports | Where-Object { $_ -match '^(api-ms-win-crt-|ucrtbase)' })) {
                throw "$($build.Id): a dynamic runtime identity must import the UCRT"
            }

            $symbols = Get-Arm64ECMapSymbols -MapPath $mapFile
            $libraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $searchedLibraries -Symbols $symbols `
                -ModuleName $build.Id -ObjectName 'sample.obj'

            $roleRecords = @(Resolve-Arm64ECRuntimeEntryRole -Symbols $symbols -EntryPoint ([int]$header.entryPoint) `
                -ModuleName 'sample.exe' -Ranges $hybridRanges)
            foreach ($requirement in @($runtimeRoleTable[$build.Sample][$build.RuntimeLibrary])) {
                $roleRecords += Resolve-Arm64ECRuntimeRoleSymbol -Symbols $symbols -Requirement $requirement `
                    -ModuleName 'sample.exe' -Ranges $hybridRanges
            }

            $dataRvas = [ordered]@{}
            if ($build.IsCpp) {
                $moduleData = [ordered]@{}
                foreach ($dataSymbol in $runtimeCppDataSymbols) {
                    $matchedData = @($symbols | Where-Object { $_.Name -ceq $dataSymbol -and $_.Object -eq 'sample.obj' })
                    if ($matchedData.Count -ne 1) {
                        throw "$($build.Id): expected exactly one sample.obj definition of $dataSymbol, found $($matchedData.Count)"
                    }
                    $dataSymbolRecord = $matchedData[0]
                    foreach ($range in $hybridRanges) {
                        if ($dataSymbolRecord.Rva -ge $range.Start -and $dataSymbolRecord.Rva -le $range.End) {
                            throw "$($build.Id): data symbol $dataSymbol lies inside the $($range.Isa) code range"
                        }
                    }
                    $moduleData[$dataSymbol] = $dataSymbolRecord.Rva
                }
                $dataRvas['sample.exe'] = $moduleData
            }

            $artifactRecords = @()
            foreach ($name in $plannedArtifacts) {
                $artifactPath = Join-Path $identityDirectory $name
                Assert-File -Path $artifactPath
                $artifactRecords += [ordered]@{ file = $name; sha256 = Get-FileSha256 -Path $artifactPath }
            }

            $manifest = [ordered]@{
                schema = 1
                id = $build.Id
                sample = $build.Sample
                runtimeLibrary = $build.RuntimeLibrary
                optimization = 'Od'
                cpuModel = 'ARM64_A72'
                entryArchitecture = 'arm64ec'
                outputDirectory = $identityDirectory
                inputs = @($build.Inputs | ForEach-Object {
                    [ordered]@{ path = $_; sha256 = Get-FileSha256 -Path $_ } })
                toolchain = [ordered]@{
                    toolsetDirectory = $runtimeToolsetDirectory
                    toolsetVersion = $runtimeToolset.Version.ToString()
                    tools = $runtimeToolRecords
                    windowsSdkRoot = (Get-NormalizedPath -Path $runtimeSdk.Root)
                    windowsSdkVersion = $runtimeSdk.Version
                    includeDirectories = $runtimeIncludeDirectories
                    libraryDirectories = $runtimeLibraryDirectories
                    librarySearchOrder = $searchedLibraries
                    libraries = $libraryProvenance.Libraries
                    linkerOwners = $libraryProvenance.LinkerOwners
                    compileLog = [ordered]@{
                        exitCode = $compileResult.ExitCode
                        standardOutput = (ConvertTo-Arm64ECBoundedLogLines -Text $compileResult.StandardOutput `
                            -Label "$($build.Id) compiler stdout")
                        standardError = (ConvertTo-Arm64ECBoundedLogLines -Text $compileResult.StandardError `
                            -Label "$($build.Id) compiler stderr")
                    }
                    linkLog = [ordered]@{
                        exitCode = $linkResult.ExitCode
                        standardOutput = (ConvertTo-Arm64ECBoundedLogLines -Text $linkResult.StandardOutput `
                            -Label "$($build.Id) linker stdout")
                        standardError = (ConvertTo-Arm64ECBoundedLogLines -Text $linkResult.StandardError `
                            -Label "$($build.Id) linker stderr")
                    }
                }
                objects = @([ordered]@{
                    name = 'sample'
                    source = [System.IO.Path]::GetFileName($build.SourceFile)
                    target = 'arm64ec'
                    language = $(if ($build.IsCpp) { 'C++' } else { 'C' })
                    defines = @(if ($build.IsCpp) { 'QL_CPP_ACCEPTANCE=1' })
                    compiler = $runtimeTools['arm64Compiler']
                    arguments = $compilerArguments
                    file = 'sample.obj'
                    sha256 = Get-FileSha256 -Path $objectFile
                    pdb = 'sample-compiler.pdb'
                    pdbSha256 = Get-FileSha256 -Path $compilerPdb
                })
                modules = @([ordered]@{
                    name = 'sample.exe'
                    kind = 'exe'
                    target = 'arm64ec'
                    file = 'sample.exe'
                    sha256 = Get-FileSha256 -Path $executable
                    map = 'sample.map'
                    mapSha256 = Get-FileSha256 -Path $mapFile
                    pdb = 'sample.pdb'
                    pdbSha256 = Get-FileSha256 -Path $programPdb
                    objects = @('sample')
                    exports = @()
                    rawMachine = $facts.Machine
                    header = $header
                    selectedKind = $selectedKind
                    chpeVersion = $chpeVersion
                    codeRanges = @($hybridRanges | ForEach-Object {
                        [ordered]@{ isa = $_.Isa; start = $_.Start; end = $_.End } })
                    imports = $facts.Imports
                    importNames = $facts.ImportNames
                    linker = $runtimeTools['arm64Linker']
                    arguments = $moduleArguments
                    compilerCommands = @([ordered]@{
                        object = 'sample'; compiler = $runtimeTools['arm64Compiler']; arguments = $compilerArguments })
                })
                artifacts = $artifactRecords
                roles = $roleRecords
                data_rvas = $dataRvas
                outputs = [ordered]@{
                    executable = $executable
                    executableSha256 = Get-FileSha256 -Path $executable
                    map = $mapFile
                    mapSha256 = Get-FileSha256 -Path $mapFile
                    object = $objectFile
                    objectSha256 = Get-FileSha256 -Path $objectFile
                    compilerPdb = $compilerPdb
                    compilerPdbSha256 = Get-FileSha256 -Path $compilerPdb
                    programPdb = $programPdb
                    programPdbSha256 = Get-FileSha256 -Path $programPdb
                }
                fingerprint = $fingerprintText
            }
            Write-Arm64ECJsonIfChanged -Path $manifestFile -Value $manifest -Depth 16
            $runtimeSamples += [pscustomobject]@{ Id = $build.Id }
        }
    } finally {
        foreach ($name in $runtimeEnvironmentNames) {
            [Environment]::SetEnvironmentVariable($name, $runtimePreviousEnvironment[$name], 'Process')
        }
    }

    $runtimeIndex = [ordered]@{
        schema = 1
        architecture = 'arm64ec'
        sampleSet = 'arm64ec-runtime'
        cpuModel = 'ARM64_A72'
        samples = @($runtimeSamples | ForEach-Object {
            [ordered]@{
                id = $_.Id
                manifest = "$($_.Id)/build.json"
            }
        })
    }
    New-Item -ItemType Directory -Path $runtimeRoot -Force | Out-Null
    Write-Arm64ECJsonIfChanged -Path (Join-Path $runtimeRoot 'samples.json') -Value $runtimeIndex -Depth 6
    exit 0
}

if ($SampleSet -eq 'Arm64EC') {
    $ecRoot = Get-NormalizedPath -Path (Join-Path $workspaceRoot 'build/guests/arm64ec_windows')
    $ecSourceDirectory = Get-NormalizedPath -Path (Join-Path $workspaceRoot 'Qiling/examples/src/windows/arm64ec')
    $ecSourceNames = @('fixture.h', 'fixture.c', 'entry.c', 'adjustor_shared.h', 'adjustor.cpp', 'adjustor_x64.cpp')
    foreach ($name in $ecSourceNames) {
        Assert-File -Path (Join-Path $ecSourceDirectory $name)
    }

    $ecToolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot -RequiredTools @(
        'bin/Hostx64/arm64/cl.exe', 'bin/Hostx64/arm64/link.exe',
        'bin/Hostx64/x64/cl.exe', 'bin/Hostx64/x64/link.exe', 'bin/Hostx64/x64/lib.exe', 'bin/Hostx64/x64/dumpbin.exe')
    $ecToolsetDirectory = Get-NormalizedPath -Path $ecToolset.Directory
    $ecSdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion -RequiredUmArchitectures @('x64')
    $ecToolsetInclude = Get-NormalizedPath -Path (Join-Path $ecToolsetDirectory 'include')
    Assert-Directory -Path $ecToolsetInclude
    $ecUmLib = Get-NormalizedPath -Path $ecSdk.UmLibByArchitecture['x64']
    Assert-Directory -Path $ecUmLib

    $ecToolPaths = [ordered]@{
        arm64Compiler = 'bin/Hostx64/arm64/cl.exe'
        arm64Linker = 'bin/Hostx64/arm64/link.exe'
        x64Compiler = 'bin/Hostx64/x64/cl.exe'
        x64Linker = 'bin/Hostx64/x64/link.exe'
        librarian = 'bin/Hostx64/x64/lib.exe'
        dumpbin = 'bin/Hostx64/x64/dumpbin.exe'
    }
    $ecTools = [ordered]@{}
    $ecToolRecords = @()
    foreach ($role in $ecToolPaths.Keys) {
        $toolPath = Get-NormalizedPath -Path (Join-Path $ecToolsetDirectory $ecToolPaths[$role])
        Assert-File -Path $toolPath
        $ecTools[$role] = $toolPath
        $ecToolRecords += [ordered]@{ role = $role; path = $toolPath; sha256 = Get-FileSha256 -Path $toolPath }
    }

    $ecCompilers = @{ arm64ec = $ecTools['arm64Compiler']; x64 = $ecTools['x64Compiler'] }
    $ecLinkers = @{ arm64ec = $ecTools['arm64Linker']; x64 = $ecTools['x64Linker'] }
    $ecDumpbin = $ecTools['dumpbin']
    $ecLibrarian = $ecTools['librarian']
    $ecAbiSupportArchive = Get-NormalizedPath -Path (Get-Arm64ECAbiSupportArchive -ToolsetDirectory $ecToolsetDirectory)
    $ecAbiSupportArchiveHash = Get-FileSha256 -Path $ecAbiSupportArchive
    # Exactly the members the current five modules pull; unused slack is not carried.
    $ecAbiSupportMembers = @('adjthunk_helper.obj', 'chkstk_arm64ec.obj', 'chpev2_support.obj',
        'guard_check_arm64ec.obj', 'icall_helper_arm64ec.obj')

    $ecIncludeDirectories = @(
        $ecSourceDirectory,
        $ecToolsetInclude,
        (Get-NormalizedPath -Path $ecSdk.UcrtInclude),
        (Get-NormalizedPath -Path $ecSdk.SharedInclude),
        (Get-NormalizedPath -Path $ecSdk.UmInclude)
    )
    $ecIncludeArguments = @($ecIncludeDirectories | ForEach-Object { "/I$_" })

    $ecObjectTemplates = @{
        'entry-ec' = @{ Source = 'entry.c'; Target = 'arm64ec'; Language = 'C'; Defines = @() }
        'entry-ec-dll' = @{ Source = 'entry.c'; Target = 'arm64ec'; Language = 'C'; Defines = @('QL_BUILD_DLL=1') }
        'entry-x64' = @{ Source = 'entry.c'; Target = 'x64'; Language = 'C'; Defines = @() }
        'entry-x64-dll' = @{ Source = 'entry.c'; Target = 'x64'; Language = 'C'; Defines = @('QL_BUILD_DLL=1') }
        'fixture-ec' = @{ Source = 'fixture.c'; Target = 'arm64ec'; Language = 'C'
            Defines = @('QL_SIDE=1', 'QL_GET_FUNCTIONS=ec_get_functions', 'QL_EXERCISE_PEER=ec_exercise_peer') }
        'fixture-x64' = @{ Source = 'fixture.c'; Target = 'x64'; Language = 'C'
            Defines = @('QL_SIDE=2', 'QL_GET_FUNCTIONS=x64_get_functions', 'QL_EXERCISE_PEER=x64_exercise_peer') }
        'adjustor-ec' = @{ Source = 'adjustor.cpp'; Target = 'arm64ec'; Language = 'C++'; Defines = @() }
        'adjustor-ec-external' = @{ Source = 'adjustor.cpp'; Target = 'arm64ec'; Language = 'C++'; Defines = @('QL_ADJUSTOR_EXTERNAL_VALUE=1') }
        'adjustor-x64' = @{ Source = 'adjustor_x64.cpp'; Target = 'x64'; Language = 'C++'; Defines = @() }
    }

    $ecIdentities = @(
        [pscustomobject]@{
            Id = 'mixed-image'
            EntryArchitecture = 'arm64ec'
            Modules = @(
                [pscustomobject]@{ Name = 'fixture.exe'; Target = 'arm64ec'; Kind = 'exe'
                    Objects = @('entry-ec', 'fixture-ec', 'fixture-x64', 'adjustor-ec-external', 'adjustor-x64'); Peer = $null; Exports = @() }
            )
        },
        [pscustomobject]@{
            Id = 'ec-exe-x64-dll'
            EntryArchitecture = 'arm64ec'
            Modules = @(
                [pscustomobject]@{ Name = 'x64peer.dll'; Target = 'x64'; Kind = 'dll'
                    Objects = @('entry-x64-dll', 'fixture-x64'); Peer = $null
                    Exports = @('x64_get_functions', 'x64_exercise_peer') },
                [pscustomobject]@{ Name = 'fixture.exe'; Target = 'arm64ec'; Kind = 'exe'
                    Objects = @('entry-ec', 'fixture-ec', 'adjustor-ec'); Peer = 'x64peer'; Exports = @() }
            )
        },
        [pscustomobject]@{
            Id = 'x64-exe-ec-dll'
            EntryArchitecture = 'x64'
            Modules = @(
                [pscustomobject]@{ Name = 'ecpeer.dll'; Target = 'arm64ec'; Kind = 'dll'
                    Objects = @('entry-ec-dll', 'fixture-ec', 'adjustor-ec'); Peer = $null
                    Exports = @('ec_get_functions', 'ec_exercise_peer', 'ec_get_adjustor') },
                [pscustomobject]@{ Name = 'fixture.exe'; Target = 'x64'; Kind = 'exe'
                    Objects = @('entry-x64', 'fixture-x64'); Peer = 'ecpeer'; Exports = @() }
            )
        }
    )

    $ecRequiredRoles = @{
        'fixture-ec' = @(
            @{ Symbol = '#integer_call$hp_target'; Role = 'computation-integer'; Isa = 'arm64ec' },
            @{ Symbol = '#floating_call'; Role = 'computation-floating'; Isa = 'arm64ec' },
            @{ Symbol = '#aggregate_call'; Role = 'computation-aggregate'; Isa = 'arm64ec' },
            @{ Symbol = '#variadic_call'; Role = 'computation-variadic'; Isa = 'arm64ec' },
            @{ Symbol = '#bounce'; Role = 'bounce'; Isa = 'arm64ec' },
            @{ Symbol = '#ec_get_functions'; Role = 'getter'; Isa = 'arm64ec' },
            @{ Symbol = '#ec_exercise_peer'; Role = 'exercise'; Isa = 'arm64ec' }
        )
        'fixture-x64' = @(
            @{ Symbol = 'integer_call'; Role = 'computation-integer'; Isa = 'x64' },
            @{ Symbol = 'floating_call'; Role = 'computation-floating'; Isa = 'x64' },
            @{ Symbol = 'aggregate_call'; Role = 'computation-aggregate'; Isa = 'x64' },
            @{ Symbol = 'variadic_call'; Role = 'computation-variadic'; Isa = 'x64' },
            @{ Symbol = 'bounce'; Role = 'bounce'; Isa = 'x64' },
            @{ Symbol = 'x64_get_functions'; Role = 'getter'; Isa = 'x64' },
            @{ Symbol = 'x64_exercise_peer'; Role = 'exercise'; Isa = 'x64' }
        )
        'adjustor-ec' = @(
            @{ Symbol = '#ec_get_adjustor'; Role = 'adjustor-getter'; Isa = 'arm64ec' },
            @{ Symbol = '?value@Both@@$$hUEAA_K_K@Z'; Role = 'adjustor-body'; Isa = 'arm64ec' },
            @{ Symbol = '?value@Both@@$$hWBA@EAA_K_K@Z'; Role = 'adjustor-thunk'; Isa = 'arm64ec' },
            @{ Symbol = '?value$entry_thunk@Both@@$$hWBA@EAA_K_K@Z'; Role = 'adjustor-thunk-entry-thunk'; Isa = 'arm64ec' },
            @{ Symbol = '__adjthunk_helper'; Role = 'adjustor-helper'; Isa = 'arm64ec'; Owner = 'libcmt:adjthunk_helper.obj' }
        )
        'adjustor-ec-external' = @(
            @{ Symbol = '#ec_get_adjustor'; Role = 'adjustor-getter'; Isa = 'arm64ec' },
            @{ Symbol = '?value@Both@@$$hWBA@EAA_K_K@Z'; Role = 'adjustor-thunk'; Isa = 'arm64ec' },
            @{ Symbol = '?value$entry_thunk@Both@@$$hWBA@EAA_K_K@Z'; Role = 'adjustor-thunk-entry-thunk'; Isa = 'arm64ec' },
            @{ Symbol = '__adjthunk_helper'; Role = 'adjustor-helper'; Isa = 'arm64ec'; Owner = 'libcmt:adjthunk_helper.obj' }
        )
        'adjustor-x64' = @(
            @{ Symbol = '?value@Both@@UEAA_K_K@Z'; Role = 'adjustor-body-x64'; Isa = 'x64' }
        )
    }

    $ecDataSymbols = @('ql_fixture_state', 'ql_fixture_layout', 'ql_fixture_attaches',
        '??_7Both@@6BLeft@@@', '??_7Both@@6BRight@@@')

    $ecSourceHashes = [ordered]@{}
    foreach ($name in $ecSourceNames) {
        $ecSourceHashes[$name] = Get-FileSha256 -Path (Join-Path $ecSourceDirectory $name)
    }

    $ecEnvironmentNames = @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH', 'PATH')
    $ecPreviousEnvironment = @{}
    foreach ($name in $ecEnvironmentNames) {
        $ecPreviousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }

    $ecSamples = @()
    $ecVerifyFailures = @()
    try {
        foreach ($name in @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH')) {
            [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        }
        $env:PATH = "$(Split-Path -Parent $ecCompilers['arm64ec']);$(Split-Path -Parent $ecCompilers['x64']);$($ecPreviousEnvironment['PATH'])"

        foreach ($identity in $ecIdentities) {
            $identityDirectory = Get-NormalizedPath -Path (Join-Path $ecRoot $identity.Id)
            $manifestFile = Join-Path $identityDirectory 'build.json'

            $plannedObjects = [ordered]@{}
            foreach ($module in $identity.Modules) {
                foreach ($objectName in $module.Objects) {
                    if ($plannedObjects.Contains($objectName)) { continue }
                    $template = $ecObjectTemplates[$objectName]
                    if (-not $template) { throw "Unknown ARM64EC object descriptor: $objectName" }
                    $sourceFile = Join-Path $ecSourceDirectory $template.Source
                    $objectFile = Join-Path $identityDirectory "$objectName.obj"
                    $objectPdb = Join-Path $identityDirectory "$objectName.pdb"
                    $arguments = @('/nologo', '/W4', '/GS-', '/GL-', '/Od', '/Ob0', '/Zi', '/c')
                    if ($template.Language -eq 'C++') {
                        $arguments += @('/TP', '/GR-', '/EHs-c-')
                    } else {
                        $arguments += @('/TC', '/std:c11')
                    }
                    if ($template.Target -eq 'arm64ec') {
                        $arguments += @('/arm64EC', '/arch:armv8.0')
                    }
                    foreach ($define in $template.Defines) { $arguments += "/D$define" }
                    $arguments += $ecIncludeArguments
                    $arguments += @("/Fo$objectFile", "/Fd$objectPdb", $sourceFile)
                    $plannedObjects[$objectName] = [pscustomobject]@{
                        Name = $objectName
                        Source = $template.Source
                        Target = $template.Target
                        Language = $template.Language
                        Defines = @($template.Defines)
                        Compiler = $ecCompilers[$template.Target]
                        Arguments = @($arguments)
                        Path = $objectFile
                        Pdb = $objectPdb
                    }
                }
            }

            $plannedModules = @()
            foreach ($module in $identity.Modules) {
                $modulePath = Join-Path $identityDirectory $module.Name
                $baseName = [System.IO.Path]::GetFileNameWithoutExtension($module.Name)
                $mapPath = Join-Path $identityDirectory "$baseName.map"
                $pdbPath = Join-Path $identityDirectory "$baseName.pdb"
                $implibPath = Join-Path $identityDirectory "$baseName.lib"
                $definitionPath = Join-Path $identityDirectory "$baseName.def"
                $x64ImplibPath = Join-Path $identityDirectory "$baseName.x64.lib"
                $arguments = @('/nologo', '/NODEFAULTLIB', '/INCREMENTAL:NO', '/OPT:NOICF',
                    '/DEBUG:FULL', "/MAP:$mapPath", '/SUBSYSTEM:CONSOLE', "/PDB:$pdbPath")
                if ($module.Target -eq 'arm64ec') {
                    $arguments += @('/MACHINE:ARM64EC', '/INCLUDE:_load_config_used')
                } else {
                    $arguments += '/MACHINE:X64'
                }
                if ($module.Kind -eq 'dll') {
                    $arguments += @('/DLL', '/ENTRY:FixtureDllMain', "/IMPLIB:$implibPath")
                } else {
                    $arguments += '/ENTRY:FixtureEntry'
                }
                foreach ($export in $module.Exports) { $arguments += "/EXPORT:$export" }
                $arguments += @("/LIBPATH:$ecUmLib", "/OUT:$modulePath")
                foreach ($objectName in $module.Objects) { $arguments += $plannedObjects[$objectName].Path }
                if ($module.Peer) {
                    $peerModule = $identity.Modules | Where-Object { $_.Name -like "$($module.Peer).*" } | Select-Object -First 1
                    if (-not $peerModule) { throw "Unknown ARM64EC peer module: $($module.Peer)" }
                    $peerSuffix = if ($peerModule.Target -eq 'arm64ec' -and $module.Target -eq 'x64') { '.x64.lib' } else { '.lib' }
                    $arguments += (Join-Path $identityDirectory "$($module.Peer)$peerSuffix")
                }
                # ntdll first: kernel32 only forwards RtlCompareMemory, and the fixture
                # deliberately proves a direct ntdll import.
                $arguments += @('ntdll.lib', 'kernel32.lib')
                if ($module.Target -eq 'arm64ec') { $arguments += $ecAbiSupportArchive }
                $plannedModules += [pscustomobject]@{
                    Name = $module.Name
                    Kind = $module.Kind
                    Target = $module.Target
                    Objects = @($module.Objects)
                    Exports = @($module.Exports)
                    Peer = $module.Peer
                    Path = $modulePath
                    Map = $mapPath
                    Pdb = $pdbPath
                    ImportLibrary = $implibPath
                    ExportFile = Join-Path $identityDirectory "$baseName.exp"
                    NativeExportFile = if ($module.Target -eq 'arm64ec') { Join-Path $identityDirectory "$baseName.a64n.exp" } else { $null }
                    Definition = if ($module.Kind -eq 'dll' -and $module.Target -eq 'arm64ec') { $definitionPath } else { $null }
                    X64ImportLibrary = if ($module.Kind -eq 'dll' -and $module.Target -eq 'arm64ec') { $x64ImplibPath } else { $null }
                    X64ExportFile = if ($module.Kind -eq 'dll' -and $module.Target -eq 'arm64ec') { Join-Path $identityDirectory "$baseName.x64.exp" } else { $null }
                    Linker = $ecLinkers[$module.Target]
                    Arguments = @($arguments)
                }
            }

            # Every generated file gets an identity, so a tampered map, PDB, object or
            # generated import library can never be reused or accepted.
            $plannedArtifacts = @()
            foreach ($object in $plannedObjects.Values) {
                $plannedArtifacts += $object.Path
                $plannedArtifacts += $object.Pdb
            }
            foreach ($module in $plannedModules) {
                $plannedArtifacts += @($module.Path, $module.Map, $module.Pdb, $module.ImportLibrary, $module.ExportFile)
                foreach ($extra in @($module.NativeExportFile, $module.Definition, $module.X64ImportLibrary, $module.X64ExportFile)) {
                    if ($extra) { $plannedArtifacts += $extra }
                }
            }

            $fingerprint = [ordered]@{
                builder = Get-FileSha256 -Path $PSCommandPath
                sources = $ecSourceHashes
                toolsetDirectory = $ecToolsetDirectory
                toolsetVersion = $ecToolset.Version.ToString()
                windowsSdkVersion = $ecSdk.Version
                tools = $ecToolRecords
                abiSupportArchive = $ecAbiSupportArchive
                abiSupportArchiveSha256 = $ecAbiSupportArchiveHash
                abiSupportMembers = $ecAbiSupportMembers
                artifacts = @($plannedArtifacts | ForEach-Object { [System.IO.Path]::GetFileName($_) })
                objects = @($plannedObjects.Values | ForEach-Object {
                    [ordered]@{ name = $_.Name; compiler = $_.Compiler; arguments = $_.Arguments } })
                modules = @($plannedModules | ForEach-Object {
                    [ordered]@{ name = $_.Name; linker = $_.Linker; arguments = $_.Arguments } })
            }
            $fingerprintText = $fingerprint | ConvertTo-Json -Depth 8 -Compress

            $existing = $null
            if (Test-Path -LiteralPath $manifestFile -PathType Leaf) {
                try {
                    $existing = Get-Content -LiteralPath $manifestFile -Raw -Encoding utf8 | ConvertFrom-Json
                } catch {
                    $existing = $null
                }
            }
            $reusable = Test-Arm64ECReusableBuild -Existing $existing `
                -Fingerprint $fingerprintText -IdentityDirectory $identityDirectory

            if ($VerifyOnly) {
                # Same planned recipe and same live oracle as an ordinary selection, but the
                # decision terminates here: nothing is created, deleted, compiled or written.
                if ($reusable) {
                    Write-Host "Reusing verified ARM64EC identity $($identity.Id)"
                } else {
                    Write-Host "ARM64EC identity is not reusable: $($identity.Id)"
                    $ecVerifyFailures += $identity.Id
                }
                continue
            }

            if ($reusable) {
                Write-Host "Reusing verified ARM64EC identity $($identity.Id)"
                $ecSamples += [pscustomobject]@{ Id = $identity.Id; EntryArchitecture = $identity.EntryArchitecture }
                continue
            }

            if (Test-Path -LiteralPath $identityDirectory -PathType Container) {
                Remove-Item -LiteralPath $identityDirectory -Recurse -Force
            }
            New-Item -ItemType Directory -Path $identityDirectory -Force | Out-Null

            foreach ($object in $plannedObjects.Values) {
                & $object.Compiler @($object.Arguments)
                if ($LASTEXITCODE -ne 0) {
                    throw "Compiling the ARM64EC fixture object '$($object.Name)' for '$($identity.Id)' failed."
                }
                Assert-File -Path $object.Path
            }

            foreach ($module in $plannedModules) {
                & $module.Linker @($module.Arguments)
                if ($LASTEXITCODE -ne 0) {
                    throw "Linking the ARM64EC fixture module '$($module.Name)' for '$($identity.Id)' failed."
                }
                Assert-File -Path $module.Path
                Assert-File -Path $module.Map
                Assert-File -Path $module.Pdb
                if ($module.Kind -eq 'dll' -and $module.Target -eq 'arm64ec') {
                    # An ARM64EC import library is not consumable by a plain x64 link.
                    $definition = @("LIBRARY $($module.Name)", 'EXPORTS') + @($module.Exports | ForEach-Object { "    $_" })
                    Set-Content -LiteralPath $module.Definition -Value $definition -Encoding ascii
                    & $ecLibrarian '/nologo' '/MACHINE:X64' "/DEF:$($module.Definition)" "/OUT:$($module.X64ImportLibrary)"
                    if ($LASTEXITCODE -ne 0) {
                        throw "Creating the x64 import library for '$($module.Name)' failed."
                    }
                    Assert-File -Path $module.X64ImportLibrary
                }
            }

            $objectRecords = @()
            foreach ($object in $plannedObjects.Values) {
                $objectRecords += [ordered]@{
                    name = $object.Name
                    source = $object.Source
                    target = $object.Target
                    language = $object.Language
                    defines = $object.Defines
                    compiler = $object.Compiler
                    arguments = $object.Arguments
                    file = [System.IO.Path]::GetFileName($object.Path)
                    sha256 = Get-FileSha256 -Path $object.Path
                    pdb = [System.IO.Path]::GetFileName($object.Pdb)
                    pdbSha256 = Get-FileSha256 -Path $object.Pdb
                }
            }

            $artifactRecords = @()
            foreach ($artifact in $plannedArtifacts) {
                Assert-File -Path $artifact
                $artifactRecords += [ordered]@{
                    file = [System.IO.Path]::GetFileName($artifact)
                    sha256 = Get-FileSha256 -Path $artifact
                }
            }

            $moduleRecords = @()
            $roleRecords = @()
            $dataRvas = [ordered]@{}
            foreach ($module in $plannedModules) {
                $facts = Get-Arm64ECModuleFacts -Dumpbin $ecDumpbin -ModulePath $module.Path
                $hybridRanges = Get-Arm64ECHybridRanges -Dumpbin $ecDumpbin -ModulePath $module.Path
                $ranges = $hybridRanges
                $chpeVersion = Get-Arm64ECHybridMetadataVersion -Dumpbin $ecDumpbin -ModulePath $module.Path
                if ($module.Target -eq 'arm64ec') {
                    if ($facts.Machine -ne 0x8664) {
                        throw "$($module.Name): ARM64EC module reports machine $('{0:x}' -f $facts.Machine)"
                    }
                    if ($chpeVersion -lt 2) {
                        throw "$($module.Name): ARM64EC module has no CHPE version 2 metadata"
                    }
                    if (-not ($ranges | Where-Object { $_.Isa -eq 'arm64ec' })) {
                        throw "$($module.Name): ARM64EC module has no arm64ec code range"
                    }
                } else {
                    if ($facts.Machine -ne 0x8664) {
                        throw "$($module.Name): x64 module reports machine $('{0:x}' -f $facts.Machine)"
                    }
                    if ($chpeVersion -ne 0) {
                        throw "$($module.Name): x64 module unexpectedly carries CHPE metadata"
                    }
                    $ranges = @([pscustomobject]@{ Isa = 'x64'; Start = 0; End = [int]::MaxValue })
                }
                foreach ($import in $facts.Imports) {
                    if ($import -match '^(ucrtbase|vcruntime|msvcp|msvcr|api-ms-win-crt-)') {
                        throw "$($module.Name): unexpected C runtime import $import"
                    }
                }

                $symbols = Get-Arm64ECMapSymbols -MapPath $module.Map
                $byName = @{}
                foreach ($symbol in $symbols) {
                    if (-not $byName.ContainsKey($symbol.Name)) { $byName[$symbol.Name] = $symbol }
                }
                $claimed = @{}
                foreach ($objectName in $module.Objects) {
                    foreach ($requirement in @($ecRequiredRoles[$objectName])) {
                        if (-not $requirement) { continue }
                        $resolved = Resolve-Arm64ECRequiredRoleSymbol -Symbols $symbols -Requirement $requirement `
                            -ObjectName $objectName -ModuleName $module.Name -Ranges $ranges -HybridRanges $hybridRanges
                        $symbol = $resolved.Symbol
                        $isa = $resolved.Isa
                        $roleRecords += [ordered]@{
                            module = $module.Name; symbol = $symbol.Name; rva = $symbol.Rva
                            end = $resolved.End
                            isa = $isa; role = $requirement.Role
                        }
                        $claimed["$($symbol.Name)`0$($symbol.Object)"] = $true
                    }
                }

                foreach ($symbol in $symbols) {
                    if ($symbol.Name -like '$unwind$*' -or $symbol.Name -like '$pdata$*') { continue }
                    if ($claimed.ContainsKey("$($symbol.Name)`0$($symbol.Object)")) { continue }
                    $role = $null
                    if ($symbol.Name -like '$ientry_thunk$*') { $role = 'entry-thunk' }
                    elseif ($symbol.Name -like '$iexit_thunk$*' -or $symbol.Name -like '*$exit_thunk') { $role = 'exit-thunk' }
                    elseif ($symbol.Name -like 'EXP+*') { $role = 'fast-forward-export' }
                    if (-not $role) { continue }
                    $roleRecords += [ordered]@{
                        module = $module.Name; symbol = $symbol.Name; rva = $symbol.Rva
                        end = (Get-Arm64ECSymbolExtent -Symbols $symbols -Symbol $symbol -Ranges $hybridRanges)
                        isa = (Get-Arm64ECSymbolIsa -Ranges $ranges -Rva $symbol.Rva -Label "$($module.Name)!$($symbol.Name)")
                        role = $role
                    }
                }

                $moduleData = [ordered]@{}
                foreach ($dataSymbol in $ecDataSymbols) {
                    $symbol = $byName[$dataSymbol]
                    if (-not $symbol) { continue }
                    foreach ($range in $hybridRanges) {
                        if ($symbol.Rva -ge $range.Start -and $symbol.Rva -le $range.End) {
                            throw "$($module.Name): data symbol $dataSymbol lies inside the $($range.Isa) code range"
                        }
                    }
                    $moduleData[$dataSymbol] = $symbol.Rva
                }
                if ($moduleData.Count) { $dataRvas[$module.Name] = $moduleData }

                $supportMembers = @($symbols | Where-Object { $_.Object -like 'libcmt:*' } |
                    ForEach-Object { $_.Object.Substring(7) } | Sort-Object -Unique)
                foreach ($member in $supportMembers) {
                    if ($ecAbiSupportMembers -notcontains $member) {
                        throw "$($module.Name): unexpected toolset archive member $member"
                    }
                }

                $moduleRecords += [ordered]@{
                    name = $module.Name
                    kind = $module.Kind
                    target = $module.Target
                    file = $module.Name
                    sha256 = Get-FileSha256 -Path $module.Path
                    map = [System.IO.Path]::GetFileName($module.Map)
                    mapSha256 = Get-FileSha256 -Path $module.Map
                    pdb = [System.IO.Path]::GetFileName($module.Pdb)
                    pdbSha256 = Get-FileSha256 -Path $module.Pdb
                    importLibrary = [System.IO.Path]::GetFileName($module.ImportLibrary)
                    importLibrarySha256 = Get-FileSha256 -Path $module.ImportLibrary
                    moduleDefinition = if ($module.Definition) { [System.IO.Path]::GetFileName($module.Definition) } else { $null }
                    x64ImportLibrary = if ($module.X64ImportLibrary) { [System.IO.Path]::GetFileName($module.X64ImportLibrary) } else { $null }
                    objects = $module.Objects
                    exports = $module.Exports
                    rawMachine = $facts.Machine
                    header = Get-Arm64ECHeaderFacts -ModulePath $module.Path
                    selectedKind = if ($module.Target -eq 'arm64ec') { 'arm64ec' } else { 'x64' }
                    chpeVersion = $chpeVersion
                    imports = $facts.Imports
                    importNames = $facts.ImportNames
                    abiSupportMembers = $supportMembers
                    linker = $module.Linker
                    linkerArguments = $module.Arguments
                    compilerCommands = @($module.Objects | ForEach-Object {
                        [ordered]@{
                            object = $_
                            compiler = $plannedObjects[$_].Compiler
                            arguments = $plannedObjects[$_].Arguments
                        }
                    })
                }
            }

            $manifest = [ordered]@{
                id = $identity.Id
                entryArchitecture = $identity.EntryArchitecture
                runtime = 'none'
                cpuModel = 'ARM64_A72'
                outputDirectory = $identityDirectory
                sourceDirectory = $ecSourceDirectory
                inputs = @($ecSourceNames | ForEach-Object {
                    [ordered]@{ path = (Join-Path $ecSourceDirectory $_); sha256 = $ecSourceHashes[$_] } })
                toolchain = [ordered]@{
                    toolsetDirectory = $ecToolsetDirectory
                    toolsetVersion = $ecToolset.Version.ToString()
                    tools = $ecToolRecords
                    windowsSdkRoot = (Get-NormalizedPath -Path $ecSdk.Root)
                    windowsSdkVersion = $ecSdk.Version
                    includeDirectories = $ecIncludeDirectories
                    importLibraryDirectory = $ecUmLib
                    sourceDirectory = $ecSourceDirectory
                    abiSupportArchive = $ecAbiSupportArchive
                    abiSupportArchiveSha256 = $ecAbiSupportArchiveHash
                }
                objects = $objectRecords
                artifacts = $artifactRecords
                modules = $moduleRecords
                roles = $roleRecords
                data_rvas = $dataRvas
                fingerprint = $fingerprintText
            }
            $manifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $manifestFile -Encoding utf8
            $ecSamples += [pscustomobject]@{ Id = $identity.Id; EntryArchitecture = $identity.EntryArchitecture }
        }
    } finally {
        foreach ($name in $ecEnvironmentNames) {
            [Environment]::SetEnvironmentVariable($name, $ecPreviousEnvironment[$name], 'Process')
        }
    }

    if ($VerifyOnly) {
        # Refuse only after every identity has been decided, so the report is complete.
        if ($ecVerifyFailures.Count -gt 0) {
            throw "ARM64EC verification refused reuse for: $($ecVerifyFailures -join ', ')"
        }
        Write-Host 'Verified ARM64EC foundation reuse; no output was written.'
        exit 0
    }

    $ecIndex = [ordered]@{
        schema = 1
        architecture = 'arm64ec'
        runtime = 'none'
        cpuModel = 'ARM64_A72'
        samples = @($ecSamples | ForEach-Object {
            [ordered]@{
                id = $_.Id
                entryArchitecture = $_.EntryArchitecture
                manifest = "$($_.Id)/build.json"
            }
        })
    }
    New-Item -ItemType Directory -Path $ecRoot -Force | Out-Null
    Write-Arm64ECJsonIfChanged -Path (Join-Path $ecRoot 'samples.json') -Value $ecIndex -Depth 6
    exit 0
}

# Build descriptor setup
$cppRoot = Join-Path $workspaceRoot 'build/guests/arm64_windows_cpp'
$builds = if ($SampleSet -eq 'Cpp') {
    $items = @()
    foreach ($linkage in @('MT','MD')) {
        foreach ($sample in @(
            @{ Name = 'hello'; BaseName = 'CppHelloWorld'; Optimization = 'Od' },
            @{ Name = 'types'; BaseName = 'TestCppTypes'; Optimization = 'Od' },
            @{ Name = 'exceptions-od'; BaseName = 'TestCppEx'; Optimization = 'Od' },
            @{ Name = 'exceptions-o2'; BaseName = 'TestCppEx'; Optimization = 'O2' }
        )) {
            $items += [pscustomobject]@{
                Id = "$linkage/$($sample.Name)"
                Sample = $sample.Name
                BaseName = $sample.BaseName
                Optimization = $sample.Optimization
                RuntimeLibrary = $linkage
                SourceFile = Join-Path $workspaceRoot "Qiling/examples/src/windows/except/$($sample.BaseName).cpp"
                OutputDirectory = Join-Path $cppRoot "$linkage/$($sample.Name)"
                IsCpp = $true
            }
        }
    }
    $items
} else {
    $outputLeaf = if ($RuntimeLibrary -eq 'MD') { 'arm64_windows_md' } else { 'arm64_windows' }
    @([pscustomobject]@{
        Id = 'hello'
        Sample = 'hello'
        BaseName = 'hello'
        Optimization = 'Od'
        RuntimeLibrary = $RuntimeLibrary
        SourceFile = Join-Path $workspaceRoot 'Qiling/examples/src/windows/hello.c'
        OutputDirectory = Join-Path $workspaceRoot "build/guests/$outputLeaf"
        IsCpp = $false
    })
}

$crtLibraryName = $null
$requiredLibsArr = @()
if ($SampleSet -eq 'Cpp') {
    $requiredLibsArr = @('libcmt.lib','msvcrt.lib','libcpmt.lib','msvcprt.lib')
    $crtLibraryName = $requiredLibsArr[0]
} else {
    $single = @{ MT = 'libcmt.lib'; MD = 'msvcrt.lib' }[$RuntimeLibrary]
    $crtLibraryName = $single
    $requiredLibsArr = @($single)
}

$toolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot -CrtLibraryName $crtLibraryName -RequiredLibraries $requiredLibsArr
$visualStudioDirectory = $toolset.VisualStudioDirectory
$toolsetDirectory = $toolset.Directory
$sdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion
$sdkDirectory = $sdk.Root
$sdkVersion = $sdk.Version
$compiler = Join-Path $toolsetDirectory 'bin/Hostx64/arm64/cl.exe'
$toolsetInclude = Join-Path $toolsetDirectory 'include'
$toolsetLib = Join-Path $toolsetDirectory 'lib/arm64'

Assert-Directory -Path $toolsetInclude
Assert-Directory -Path $sdk.UcrtInclude
Assert-Directory -Path $sdk.SharedInclude
Assert-Directory -Path $sdk.UmInclude
Assert-Directory -Path $toolsetLib
Assert-Directory -Path $sdk.UcrtLib
Assert-Directory -Path $sdk.UmLib
Assert-File -Path $compiler

foreach ($build in $builds) {
    Assert-File -Path $build.SourceFile
    New-Item -ItemType Directory -Path $build.OutputDirectory -Force | Out-Null

    $objectFile = Join-Path $build.OutputDirectory ($build.BaseName + '.obj')
    $compilerPdb = Join-Path $build.OutputDirectory ($build.BaseName + '-compiler.pdb')
    $executable = Join-Path $build.OutputDirectory ($build.BaseName + '.exe')
    $mapFile = Join-Path $build.OutputDirectory ($build.BaseName + '.map')
    $programPdb = Join-Path $build.OutputDirectory ($build.BaseName + '.pdb')
    $manifestFile = Join-Path $build.OutputDirectory 'build.json'

    $compilerArguments = @('/nologo', '/W4', "/$($build.RuntimeLibrary)", '/GL-', '/Zi')
    if ($build.IsCpp) {
        $compilerArguments += @('/TP', '/EHsc', '/GR', '/arch:armv8.0', "/$($build.Optimization)", '/DQL_CPP_ACCEPTANCE=1')
        if ($build.Optimization -eq 'Od') { $compilerArguments += '/Ob0' }
    } else {
        $compilerArguments += @('/TC', '/Od', '/Ob0')
        if ($build.RuntimeLibrary -eq 'MD') { $compilerArguments += '/arch:armv8.0' }
    }

    $compilerArguments += @(
        "/I$toolsetInclude",
        "/I$($sdk.UcrtInclude)",
        "/I$($sdk.SharedInclude)",
        "/I$($sdk.UmInclude)",
        "/Fo$objectFile",
        "/Fd$compilerPdb",
        "/Fe$executable",
        $build.SourceFile
    )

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
            throw "Building the ARM64 /$($build.RuntimeLibrary) sample '$($build.Id)' failed."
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
        runtimeLibrary = $build.RuntimeLibrary
        source = [ordered]@{
            path = $build.SourceFile
            sha256 = (Get-FileHash -LiteralPath $build.SourceFile -Algorithm SHA256).Hash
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

    if ($build.IsCpp) {
        $manifest.id = $build.Id
        $manifest.sample = $build.Sample
        $manifest.optimization = $build.Optimization
        $manifest.language = 'C++'
        $inputPaths = @($build.SourceFile)
        $eventHeader = Join-Path (Split-Path -Parent $build.SourceFile) 'CppTestEvents.h'
        if (Test-Path -LiteralPath $eventHeader -PathType Leaf) { $inputPaths += $eventHeader }
        $manifest.inputs = @($inputPaths | ForEach-Object {
            [ordered]@{ path = $_; sha256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash }
        })
        $manifest.outputs.mapSha256 = (Get-FileHash -LiteralPath $mapFile -Algorithm SHA256).Hash
    }

    $manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestFile -Encoding utf8
}

if ($SampleSet -eq 'Cpp') {
    $index = [ordered]@{
        schema = 1
        architecture = 'arm64'
        samples = @($builds | ForEach-Object {
            [ordered]@{
                id = $_.Id
                sample = $_.Sample
                runtimeLibrary = $_.RuntimeLibrary
                optimization = $_.Optimization
                manifest = "$($_.Id)/build.json"
            }
        })
    }
    New-Item -ItemType Directory -Path $cppRoot -Force | Out-Null
    $index | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $cppRoot 'samples.json') -Encoding utf8
}