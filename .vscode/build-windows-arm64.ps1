[CmdletBinding()]
param(
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion,
    [ValidateSet('MT', 'MD')]
    [string]$RuntimeLibrary = 'MT',
    [ValidateSet('C', 'Cpp', 'Arm64EC')]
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

    $parsed = $Fingerprint | ConvertFrom-Json -AsHashtable -Depth 16
    if ($null -eq $parsed -or -not ($parsed -is [System.Collections.IDictionary])) {
        throw 'ARM64EC reuse fingerprint is not a JSON object.'
    }

    $recipeSchema = 1
    if ($parsed.Contains('recipeSchema')) { $recipeSchema = $parsed['recipeSchema'] }
    if ($recipeSchema -ne 1) {
        throw "Unsupported ARM64EC reuse recipe schema: $recipeSchema"
    }

    $requiredFields = @('sources', 'toolsetDirectory', 'toolsetVersion', 'windowsSdkVersion',
        'tools', 'abiSupportArchive', 'abiSupportArchiveSha256', 'abiSupportMembers',
        'artifacts', 'objects', 'modules')
    foreach ($field in $requiredFields) {
        if (-not $parsed.Contains($field)) {
            throw "ARM64EC reuse fingerprint is missing required field: $field"
        }
    }

    # `builder` (the whole script's own hash) is a known, allowed field but is
    # deliberately excluded from the recipe below (not required, not compared).
    $allowedTopLevelFields = @($requiredFields) + @('recipeSchema', 'builder')
    foreach ($key in @($parsed.Keys)) {
        if ($allowedTopLevelFields -notcontains $key) {
            throw "ARM64EC reuse fingerprint has unknown field: $key"
        }
    }

    $allowedToolFields = @('role', 'path', 'sha256')
    $allowedObjectFields = @('name', 'compiler', 'arguments')
    $allowedModuleFields = @('name', 'linker', 'arguments')

    function Assert-KnownRecordFields {
        param(
            [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Record,
            [Parameter(Mandatory = $true)][string[]]$AllowedFields,
            [Parameter(Mandatory = $true)][string]$RecordKind
        )
        foreach ($key in @($Record.Keys)) {
            if ($AllowedFields -notcontains $key) {
                throw "ARM64EC reuse fingerprint $RecordKind record has unknown field: $key"
            }
        }
    }

    $sources = [ordered]@{}
    foreach ($name in @($parsed['sources'].Keys | Sort-Object)) {
        $sources[$name] = [string]$parsed['sources'][$name]
    }

    $tools = @($parsed['tools'] | ForEach-Object {
        Assert-KnownRecordFields -Record $_ -AllowedFields $allowedToolFields -RecordKind 'tool'
        [ordered]@{ role = [string]$_['role']; path = [string]$_['path']; sha256 = [string]$_['sha256'] }
    } | Sort-Object -Property role)

    $objects = @($parsed['objects'] | ForEach-Object {
        Assert-KnownRecordFields -Record $_ -AllowedFields $allowedObjectFields -RecordKind 'object'
        [ordered]@{
            name = [string]$_['name']
            compiler = [string]$_['compiler']
            arguments = @($_['arguments'] | ForEach-Object { [string]$_ })
        }
    })

    $modules = @($parsed['modules'] | ForEach-Object {
        Assert-KnownRecordFields -Record $_ -AllowedFields $allowedModuleFields -RecordKind 'module'
        [ordered]@{
            name = [string]$_['name']
            linker = [string]$_['linker']
            arguments = @($_['arguments'] | ForEach-Object { [string]$_ })
        }
    })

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
        $plannedNames = @($planned | ForEach-Object { [string]$_ })
        if ($plannedNames.Count -eq 0) { return $false }
        if (($plannedNames | Sort-Object -Unique).Count -ne $plannedNames.Count) { return $false }
        foreach ($name in $plannedNames) {
            if ([string]::IsNullOrEmpty($name) -or ($name -ne [System.IO.Path]::GetFileName($name))) {
                return $false
            }
        }

        $recordedArtifacts = @($Existing.artifacts)
        if ($recordedArtifacts.Count -ne $plannedNames.Count) { return $false }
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
        foreach ($name in $plannedNames) {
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
    foreach ($line in @(& $Dumpbin /nologo /headers /imports $ModulePath 2>&1)) {
        if (-not $machine -and $line -match '^\s*([0-9A-Fa-f]{4}) machine ') {
            $machine = [Convert]::ToInt32($Matches[1], 16)
        }
        if ($line -match '^\s{4}(?<name>[A-Za-z0-9_.\-]+\.dll)\s*$') {
            $current = $Matches['name'].ToLowerInvariant()
            $imports += $current
            if (-not $importNames.Contains($current)) { $importNames[$current] = @() }
            continue
        }
        if ($current -and $line -match '^\s+[0-9A-Fa-f]{1,8}\s+(?<symbol>[A-Za-z_][A-Za-z0-9_@?$]*)\s*$') {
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

# Guard: Cpp mode rejects a single RuntimeLibrary override
$workspaceRoot = Split-Path -Parent $PSScriptRoot
if ($SampleSet -eq 'Cpp' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Cpp builds both MT and MD; RuntimeLibrary applies only to the C sample.'
}
if ($SampleSet -eq 'Arm64EC' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Arm64EC foundation uses no CRT; RuntimeLibrary applies only to the C sample.'
}
if ($VerifyOnly -and $SampleSet -ne 'Arm64EC') {
    throw 'VerifyOnly applies only to the ARM64EC foundation.'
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