[CmdletBinding()]
param(
    [string]$BuildRoot = (Join-Path $PSScriptRoot '..\build\guests\tsvc'),
    [string]$OutputPath = (Join-Path $PSScriptRoot '..\Qiling\tests\manifests\tsvc-hardware-golden.json'),
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion,
    [string]$WriteBuildReceipt,
    [string]$BuildReceipt,
    [string]$BuildReceiptSha256,
    [switch]$LibraryOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$script:TsvcVariants = @(
    'arm64-mt-precise',
    'arm64-mt-fast',
    'arm64-md-precise',
    'arm64-md-fast',
    'arm64ec-mt-precise',
    'arm64ec-mt-fast',
    'arm64ec-md-precise',
    'arm64ec-md-fast'
)
$script:TsvcDescriptorHelper = [IO.Path]::GetFullPath(
    (Join-Path $PSScriptRoot 'tsvc-build-descriptors.ps1'))
if (-not (Test-Path -LiteralPath $script:TsvcDescriptorHelper -PathType Leaf)) {
    throw "TSVC build descriptor helper is unavailable: $script:TsvcDescriptorHelper"
}
. $script:TsvcDescriptorHelper

function Assert-ExactKeys {
    param(
        [Collections.IDictionary]$Value,
        [string[]]$Expected,
        [string]$Label
    )
    $actual = @($Value.Keys | ForEach-Object { [string]$_ })
    $missing = @($Expected | Where-Object { $_ -cnotin $actual })
    $unknown = @($actual | Where-Object { $_ -cnotin $Expected })
    if ($missing.Count -or $unknown.Count) {
        throw "Invalid ${Label}: missing [$($missing -join ', ')]; unknown [$($unknown -join ', ')]."
    }
}

function Assert-Sha256 {
    param([object]$Value, [string]$Label)
    if ($Value -isnot [string] -or $Value -cnotmatch '^[0-9a-f]{64}$') {
        throw "$Label must be a lowercase SHA-256 digest."
    }
}

function Assert-NonEmptyText {
    param([object]$Value, [string]$Label)
    if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value)) {
        throw "$Label must be non-empty text."
    }
}

function Get-TsvcFileSha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Initialize-TsvcPathIdentityNative {
    if ($null -ne ('Arm64EmuTsvcPathIdentityNative' -as [type])) {
        return
    }
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class Arm64EmuTsvcPathIdentityNative
{
    [StructLayout(LayoutKind.Sequential)]
    private struct FileTime
    {
        public uint Low;
        public uint High;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ByHandleFileInformation
    {
        public uint FileAttributes;
        public FileTime CreationTime;
        public FileTime LastAccessTime;
        public FileTime LastWriteTime;
        public uint VolumeSerialNumber;
        public uint FileSizeHigh;
        public uint FileSizeLow;
        public uint NumberOfLinks;
        public uint FileIndexHigh;
        public uint FileIndexLow;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(
        string path,
        uint desiredAccess,
        uint shareMode,
        IntPtr securityAttributes,
        uint creationDisposition,
        uint flagsAndAttributes,
        IntPtr templateFile);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint GetFinalPathNameByHandleW(
        SafeFileHandle handle,
        StringBuilder path,
        uint pathLength,
        uint flags);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandle(
        SafeFileHandle handle,
        out ByHandleFileInformation information);

    public static string[] Resolve(string path)
    {
        const uint ShareReadWriteDelete = 0x7;
        const uint OpenExisting = 3;
        const uint FileFlagBackupSemantics = 0x02000000;
        const uint VolumeNameGuid = 0x1;
        using (SafeFileHandle handle = CreateFileW(
            path,
            0,
            ShareReadWriteDelete,
            IntPtr.Zero,
            OpenExisting,
            FileFlagBackupSemantics,
            IntPtr.Zero))
        {
            if (handle.IsInvalid)
                throw new Win32Exception(Marshal.GetLastWin32Error());

            StringBuilder buffer = new StringBuilder(1024);
            uint length = GetFinalPathNameByHandleW(
                handle, buffer, (uint)buffer.Capacity, VolumeNameGuid);
            if (length == 0)
                throw new Win32Exception(Marshal.GetLastWin32Error());
            if (length >= buffer.Capacity)
            {
                buffer = new StringBuilder((int)length + 1);
                length = GetFinalPathNameByHandleW(
                    handle, buffer, (uint)buffer.Capacity, VolumeNameGuid);
                if (length == 0)
                    throw new Win32Exception(Marshal.GetLastWin32Error());
            }

            ByHandleFileInformation information;
            if (!GetFileInformationByHandle(handle, out information))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            ulong fileIndex =
                ((ulong)information.FileIndexHigh << 32) |
                information.FileIndexLow;
            string fileId =
                information.VolumeSerialNumber.ToString("x8") + ":" +
                fileIndex.ToString("x16");
            return new string[] { buffer.ToString(), fileId };
        }
    }
}
'@
}

function Get-TsvcFilesystemIdentity {
    param([string]$Path, [switch]$AllowMissing)
    $fullPath = [IO.Path]::GetFullPath($Path)
    if ([IO.File]::Exists($fullPath) -or [IO.Directory]::Exists($fullPath)) {
        Initialize-TsvcPathIdentityNative
        $resolved = [Arm64EmuTsvcPathIdentityNative]::Resolve($fullPath)
        return [pscustomobject]@{
            exists = $true
            canonical_path = [string]$resolved[0]
            file_id = [string]$resolved[1]
        }
    }
    if (-not $AllowMissing) {
        throw "TSVC filesystem identity path is unavailable: $fullPath"
    }

    $components = [Collections.Generic.List[string]]::new()
    $ancestor = $fullPath
    while (-not [IO.Directory]::Exists($ancestor)) {
        if ([IO.File]::Exists($ancestor)) {
            throw "TSVC receipt destination ancestor is not a directory: $ancestor"
        }
        try {
            $attributes = [IO.File]::GetAttributes($ancestor)
            if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "TSVC receipt destination has an unresolved reparse ancestor: $ancestor"
            }
        } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
        }
        $trimmed = $ancestor.TrimEnd('\', '/')
        $leaf = [IO.Path]::GetFileName($trimmed)
        $parent = [IO.Path]::GetDirectoryName($trimmed)
        if ([string]::IsNullOrEmpty($leaf) -or
            [string]::IsNullOrEmpty($parent) -or $parent -ceq $ancestor) {
            throw "TSVC receipt destination has no resolvable ancestor: $fullPath"
        }
        $components.Insert(0, $leaf)
        $ancestor = $parent
    }

    $ancestorIdentity = Get-TsvcFilesystemIdentity -Path $ancestor
    $canonicalPath = [string]$ancestorIdentity.canonical_path
    foreach ($component in $components) {
        $canonicalPath = [IO.Path]::Combine($canonicalPath, $component)
    }
    return [pscustomobject]@{
        exists = $false
        canonical_path = $canonicalPath
        file_id = $null
    }
}

function Resolve-TsvcReceiptPathIdentity {
    param(
        [string]$Path,
        [switch]$AllowMissing,
        [scriptblock]$IdentityResolver
    )
    $identity = if ($null -eq $IdentityResolver) {
        Get-TsvcFilesystemIdentity -Path $Path -AllowMissing:$AllowMissing
    } else {
        & $IdentityResolver -Path $Path -AllowMissing:$AllowMissing
    }
    if ($null -eq $identity -or
        [string]::IsNullOrWhiteSpace([string]$identity.canonical_path) -or
        ($identity.exists -and
            [string]::IsNullOrWhiteSpace([string]$identity.file_id))) {
        throw "Invalid TSVC filesystem identity for path: $Path"
    }
    return $identity
}

function Assert-TsvcFileHash {
    param([string]$Path, [object]$ExpectedSha256, [string]$Label)
    Assert-Sha256 $ExpectedSha256 "$Label digest"
    $actual = Get-TsvcFileSha256 $Path
    if ($actual -cne $ExpectedSha256) {
        throw "$Label mismatch: expected $ExpectedSha256, got $actual ($Path)."
    }
}

function ConvertTo-TsvcHardwareGoldenDocument {
    [CmdletBinding()]
    param([Parameter(Mandatory)][Collections.IDictionary]$ReceiptDocument)

    Assert-ExactKeys $ReceiptDocument @('schema', 'host', 'variants') 'TSVC hardware receipt'
    if ($ReceiptDocument.schema -isnot [int] -and $ReceiptDocument.schema -isnot [long]) {
        throw 'TSVC hardware receipt schema must be integer 1.'
    }
    if ([int64]$ReceiptDocument.schema -ne 1) {
        throw "Unsupported TSVC hardware receipt schema: $($ReceiptDocument.schema)."
    }
    if ($ReceiptDocument.host -isnot [Collections.IDictionary]) {
        throw 'TSVC hardware receipt host must be an object.'
    }
    Assert-ExactKeys $ReceiptDocument.host @('architecture', 'cpu', 'windows_build', 'ucrt') 'TSVC hardware host'
    if ($ReceiptDocument.host.architecture -cne 'ARM64') {
        throw "TSVC hardware host architecture must be ARM64, got '$($ReceiptDocument.host.architecture)'."
    }
    Assert-NonEmptyText $ReceiptDocument.host.cpu 'TSVC hardware host CPU'
    Assert-NonEmptyText $ReceiptDocument.host.windows_build 'TSVC hardware Windows build'
    if ($ReceiptDocument.host.ucrt -isnot [Collections.IDictionary]) {
        throw 'TSVC hardware host UCRT must be an object.'
    }
    Assert-ExactKeys $ReceiptDocument.host.ucrt @('name', 'version', 'sha256') 'TSVC hardware host UCRT'
    if ($ReceiptDocument.host.ucrt.name -cne 'ucrtbase.dll') {
        throw 'TSVC hardware host UCRT name must be ucrtbase.dll.'
    }
    Assert-NonEmptyText $ReceiptDocument.host.ucrt.version 'TSVC hardware host UCRT version'
    Assert-Sha256 $ReceiptDocument.host.ucrt.sha256 'TSVC hardware host UCRT hash'

    if ($ReceiptDocument.variants -isnot [Collections.IDictionary]) {
        throw 'TSVC hardware receipt variants must be an object.'
    }
    $actualVariants = @($ReceiptDocument.variants.Keys | ForEach-Object { [string]$_ })
    $missingVariants = @($script:TsvcVariants | Where-Object { $_ -cnotin $actualVariants })
    $unknownVariants = @($actualVariants | Where-Object { $_ -cnotin $script:TsvcVariants })
    if ($missingVariants.Count -or $unknownVariants.Count) {
        throw "Invalid TSVC hardware variants: missing [$($missingVariants -join ', ')]; unknown [$($unknownVariants -join ', ')]."
    }

    $variants = [ordered]@{}
    foreach ($variant in $script:TsvcVariants) {
        $record = $ReceiptDocument.variants[$variant]
        if ($record -isnot [Collections.IDictionary]) {
            throw "TSVC hardware variant $variant must be an object."
        }
        Assert-ExactKeys $record @('executable_sha256', 'vc_runtime', 'runs') "TSVC hardware variant $variant"
        Assert-Sha256 $record.executable_sha256 "TSVC hardware variant $variant executable hash"
        $runtime = @($record.vc_runtime)
        if ($variant -like '*-mt-*' -and $runtime.Count -ne 0) {
            throw "TSVC hardware variant $variant is /MT and must not record a VC runtime."
        }
        if ($variant -like '*-md-*' -and $runtime.Count -eq 0) {
            throw "TSVC hardware variant $variant is /MD and requires app-local VC runtime records."
        }
        $runtimeNames = @()
        foreach ($item in $runtime) {
            if ($item -isnot [Collections.IDictionary]) {
                throw "TSVC hardware variant $variant VC runtime entry must be an object."
            }
            Assert-ExactKeys $item @('name', 'version', 'sha256') "TSVC hardware variant $variant VC runtime"
            Assert-NonEmptyText $item.name "TSVC hardware variant $variant VC runtime name"
            Assert-NonEmptyText $item.version "TSVC hardware variant $variant VC runtime version"
            Assert-Sha256 $item.sha256 "TSVC hardware variant $variant VC runtime hash"
            if ($variant -like '*-md-*' -and $item.name -cnotmatch '^vcruntime.*\.dll$') {
                throw "TSVC hardware variant $variant has a non-vcruntime app-local DLL: $($item.name)."
            }
            $runtimeNames += [string]$item.name
        }
        if (@($runtimeNames | Sort-Object -Unique).Count -ne $runtimeNames.Count) {
            throw "TSVC hardware variant $variant repeats a VC runtime DLL."
        }
        if (($runtimeNames -join "`n") -cne (@($runtimeNames | Sort-Object) -join "`n")) {
            throw "TSVC hardware variant $variant VC runtime records must be sorted."
        }

        $runs = @($record.runs)
        if ($runs.Count -ne 3) {
            throw "TSVC hardware variant $variant must contain exactly three runs."
        }
        $normalized = @()
        foreach ($run in $runs) {
            if ($run -isnot [Collections.IDictionary]) {
                throw "TSVC hardware variant $variant run must be an object."
            }
            Assert-ExactKeys $run @('raw_stdout_base64', 'normalized_stdout_base64') "TSVC hardware variant $variant run"
            foreach ($field in @('raw_stdout_base64', 'normalized_stdout_base64')) {
                try {
                    $bytes = [Convert]::FromBase64String([string]$run[$field])
                } catch {
                    throw "TSVC hardware variant $variant $field is not base64."
                }
                if ($bytes.Length -eq 0 -or [Convert]::ToBase64String($bytes) -cne [string]$run[$field]) {
                    throw "TSVC hardware variant $variant $field is not non-empty canonical base64."
                }
            }
            $normalized += [string]$run.normalized_stdout_base64
        }
        if (@($normalized | Sort-Object -Unique).Count -ne 1) {
            throw "TSVC hardware variant $variant normalized runs disagree."
        }
        $variants[$variant] = [ordered]@{
            executable_sha256 = [string]$record.executable_sha256
            vc_runtime = @($runtime)
            runs = @($runs)
        }
    }
    return [ordered]@{
        schema = 1
        host = [ordered]@{
            architecture = 'ARM64'
            cpu = [string]$ReceiptDocument.host.cpu
            windows_build = [string]$ReceiptDocument.host.windows_build
            ucrt = [ordered]@{
                name = 'ucrtbase.dll'
                version = [string]$ReceiptDocument.host.ucrt.version
                sha256 = [string]$ReceiptDocument.host.ucrt.sha256
            }
        }
        variants = $variants
    }
}

function Get-FileIdentity {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Name)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required runtime is unavailable: $Path"
    }
    $item = Get-Item -LiteralPath $Path
    $version = $item.VersionInfo.FileVersionRaw
    if ($null -eq $version -or $version -eq [version]'0.0.0.0') {
        throw "Required runtime has no file version: $Path"
    }
    return [ordered]@{
        name = $Name
        version = $version.ToString()
        sha256 = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}

function ConvertTo-NormalizedTsvcOutput {
    param([Parameter(Mandatory)][byte[]]$Output)
    $encoding = [Text.Encoding]::GetEncoding(
        20127,
        [Text.EncoderFallback]::ExceptionFallback,
        [Text.DecoderFallback]::ExceptionFallback
    )
    try {
        $text = $encoding.GetString($Output)
    } catch {
        throw 'TSVC native stdout is not ASCII.'
    }
    $pattern = '(?m)^(\S+[ \t]+)[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?([ \t]+\S+)(\r?)$'
    $normalized = [Text.RegularExpressions.Regex]::Replace($text, $pattern, '$1<time>$2$3')
    return $encoding.GetBytes($normalized)
}

function Invoke-NativeTsvcRun {
    param([Parameter(Mandatory)][string]$Executable, [Parameter(Mandatory)][string]$WorkingDirectory)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Executable
    $start.WorkingDirectory = $WorkingDirectory
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    $stdout = [IO.MemoryStream]::new()
    $stderr = [IO.MemoryStream]::new()
    try {
        if (-not $process.Start()) {
            throw "Failed to start native TSVC executable: $Executable"
        }
        $stdoutTask = $process.StandardOutput.BaseStream.CopyToAsync($stdout)
        $stderrTask = $process.StandardError.BaseStream.CopyToAsync($stderr)
        $process.WaitForExit()
        [Threading.Tasks.Task]::WaitAll(@($stdoutTask, $stderrTask))
        if ($process.ExitCode -ne 0) {
            throw "Native TSVC executable exited with $($process.ExitCode): $Executable"
        }
        if ($stderr.Length -ne 0) {
            throw "Native TSVC executable wrote stderr: $Executable"
        }
        $raw = $stdout.ToArray()
        if ($raw.Length -eq 0) {
            throw "Native TSVC executable wrote no stdout: $Executable"
        }
        $normalized = ConvertTo-NormalizedTsvcOutput -Output $raw
        return [ordered]@{
            raw_stdout_base64 = [Convert]::ToBase64String($raw)
            normalized_stdout_base64 = [Convert]::ToBase64String($normalized)
        }
    } finally {
        $process.Dispose()
        $stdout.Dispose()
        $stderr.Dispose()
    }
}

function Read-JsonHashtable {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Label,
        [object]$ExpectedSha256
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Label is unavailable: $Path"
    }
    $bytes = [IO.File]::ReadAllBytes((Get-Item -LiteralPath $Path).FullName)
    if ($PSBoundParameters.ContainsKey('ExpectedSha256')) {
        Assert-Sha256 $ExpectedSha256 "$Label hash"
        $actual = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
        if ($actual -cne $ExpectedSha256) {
            throw "$Label hash mismatch: expected $ExpectedSha256, got $actual ($Path)."
        }
    }
    try {
        $value = [Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xfeff) |
            ConvertFrom-Json -AsHashtable
    } catch {
        throw "Invalid $Label at ${Path}: $($_.Exception.Message)"
    }
    if ($value -isnot [Collections.IDictionary]) {
        throw "$Label must be a JSON object: $Path"
    }
    return $value
}

function Assert-TsvcNativeArm64Host {
    param([bool]$HostIsWindows, [string]$Architecture)
    if (-not $HostIsWindows -or $Architecture -cne 'Arm64') {
        throw 'Collect/TSVC hardware goldens requires a native Windows ARM64 host.'
    }
}

function Get-CanonicalJson {
    param([object]$Value)
    return $Value | ConvertTo-Json -Depth 20 -Compress
}

function New-TsvcTrustedAnchors {
    param(
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][string]$ToolsetDirectory,
        [Parameter(Mandatory = $true)][string]$ToolsetVersion,
        [Parameter(Mandatory = $true)][string]$WindowsSdkRoot,
        [Parameter(Mandatory = $true)][string]$WindowsSdkVersion
    )

    $workspace = [IO.Path]::GetFullPath($WorkspaceRoot)
    $toolset = [IO.Path]::GetFullPath($ToolsetDirectory)
    $sdk = [IO.Path]::GetFullPath($WindowsSdkRoot)
    $sourceDirectory = [IO.Path]::GetFullPath((Join-Path $workspace 'TSVC'))
    $configPath = [IO.Path]::GetFullPath(
        (Join-Path $workspace 'Qiling\examples\src\windows\tsvc\tsvc_size_min.h'))
    $builderPath = [IO.Path]::GetFullPath(
        (Join-Path $workspace '.vscode\build-windows-arm64.ps1'))
    $descriptorPath = [IO.Path]::GetFullPath(
        (Join-Path $workspace '.vscode\tsvc-build-descriptors.ps1'))
    $requiredFiles = @(
        (Join-Path $sourceDirectory 'tsc.c'),
        (Join-Path $sourceDirectory 'dummy.c'),
        (Join-Path $sourceDirectory 'tsvc_platform.h'),
        $configPath,
        $builderPath,
        $descriptorPath
    )
    foreach ($path in $requiredFiles) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Trusted Task 2 file is unavailable: $path"
        }
    }

    $inputs = @(
        [ordered]@{ name = 'tsc.c'; path = $requiredFiles[0] },
        [ordered]@{ name = 'dummy.c'; path = $requiredFiles[1] },
        [ordered]@{ name = 'tsvc_platform.h'; path = $requiredFiles[2] },
        [ordered]@{ name = 'tsvc_size_min.h'; path = $configPath }
    )
    foreach ($input in $inputs) {
        $input.sha256 = (
            Get-FileHash -LiteralPath $input.path -Algorithm SHA256
        ).Hash.ToLowerInvariant()
        $input.consumed = $true
    }

    $tools = [ordered]@{}
    foreach ($architecture in @('arm64')) {
        $records = @()
        foreach ($definition in @(
            @('compiler', 'cl.exe'),
            @('linker', 'link.exe')
        )) {
            $path = [IO.Path]::GetFullPath((Join-Path $toolset (
                "bin\Hostx64\$architecture\$($definition[1])")))
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
                throw "Trusted Task 2 tool is unavailable: $path"
            }
            $records += [ordered]@{
                role = $definition[0]
                path = $path
                sha256 = (
                    Get-FileHash -LiteralPath $path -Algorithm SHA256
                ).Hash.ToLowerInvariant()
            }
        }
        $tools[$architecture] = $records
    }

    $includes = @(
        $sourceDirectory,
        [IO.Path]::GetFullPath((Join-Path $toolset 'include')),
        [IO.Path]::GetFullPath((Join-Path $sdk "Include\$WindowsSdkVersion\ucrt")),
        [IO.Path]::GetFullPath((Join-Path $sdk "Include\$WindowsSdkVersion\shared")),
        [IO.Path]::GetFullPath((Join-Path $sdk "Include\$WindowsSdkVersion\um"))
    )
    $libraries = [ordered]@{}
    foreach ($architecture in @('arm64', 'x64')) {
        $libraries[$architecture] = @(
            [IO.Path]::GetFullPath((Join-Path $toolset "lib\$architecture")),
            [IO.Path]::GetFullPath(
                (Join-Path $sdk "Lib\$WindowsSdkVersion\ucrt\$architecture")),
            [IO.Path]::GetFullPath(
                (Join-Path $sdk "Lib\$WindowsSdkVersion\um\$architecture"))
        )
    }
    $libraries['arm64ec'] = @(
        [IO.Path]::GetFullPath((Join-Path $toolset 'lib\arm64ec'))
    ) + @($libraries['arm64'])

    return [ordered]@{
        WorkspaceRoot = $workspace
        Builder = [ordered]@{
            path = $builderPath
            sha256 = (
                Get-FileHash -LiteralPath $builderPath -Algorithm SHA256
            ).Hash.ToLowerInvariant()
        }
        DescriptorHelper = [ordered]@{
            path = $descriptorPath
            sha256 = (
                Get-FileHash -LiteralPath $descriptorPath -Algorithm SHA256
            ).Hash.ToLowerInvariant()
        }
        Inputs = $inputs
        SourceDirectory = $sourceDirectory
        ConfigPath = $configPath
        ToolsetDirectory = $toolset
        ToolsetVersion = $ToolsetVersion
        WindowsSdkRoot = $sdk
        WindowsSdkVersion = $WindowsSdkVersion
        Tools = $tools
        IncludeDirectories = $includes
        LibraryDirectories = $libraries
    }
}

function Get-LiveTsvcTrustedAnchors {
    param(
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [string]$VisualStudioRoot,
        [string]$WindowsSdkVersion
    )

    $builderPath = [IO.Path]::GetFullPath(
        (Join-Path $WorkspaceRoot '.vscode\build-windows-arm64.ps1'))
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile(
        $builderPath, [ref]$tokens, [ref]$errors)
    if ($errors.Count -ne 0) {
        throw "Cannot parse trusted Task 2 builder: $builderPath"
    }
    foreach ($name in @(
        'Test-VersionDirectory',
        'Get-ValidatedToolsetDirectory',
        'Get-ValidatedWindowsSdk'
    )) {
        $matches = @($ast.FindAll({
            param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -ceq $name
        }, $true))
        if ($matches.Count -ne 1) {
            throw "Expected one trusted Task 2 helper $name in $builderPath."
        }
        . ([scriptblock]::Create($matches[0].Extent.Text))
    }

    $toolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot `
        -CrtLibraryName 'libcmt.lib' `
        -RequiredLibraries @(
            'libcmt.lib', 'msvcrt.lib', 'libvcruntime.lib',
            'vcruntime.lib', 'oldnames.lib') `
        -RequiredTools @(
            'bin/Hostx64/arm64/cl.exe', 'bin/Hostx64/arm64/link.exe',
            'bin/Hostx64/x64/cl.exe', 'bin/Hostx64/x64/link.exe')
    $sdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion `
        -RequiredUmArchitectures @('arm64', 'x64')
    return New-TsvcTrustedAnchors -WorkspaceRoot $WorkspaceRoot `
        -ToolsetDirectory $toolset.Directory `
        -ToolsetVersion ([string]$toolset.Version) `
        -WindowsSdkRoot $sdk.Root `
        -WindowsSdkVersion ([string]$sdk.Version)
}

function Assert-LiveFileRecord {
    param(
        [Collections.IDictionary]$Record,
        [string]$Label,
        [string]$ExpectedPath = ''
    )
    Assert-Sha256 $Record.sha256 "$Label hash"
    $path = [IO.Path]::GetFullPath([string]$Record.path)
    if ($ExpectedPath -and $path -cne [IO.Path]::GetFullPath($ExpectedPath)) {
        throw "$Label path mismatch."
    }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "$Label file is unavailable: $path"
    }
    $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -cne [string]$Record.sha256) {
        throw "$Label hash mismatch: expected $($Record.sha256), got $actual."
    }
}

function Get-ExpectedTsvcSamples {
    $identities = @($script:TsvcVariants) +
        @($script:TsvcVariants | ForEach-Object { "full/$_" }) +
        @('host-x64')
    return @($identities | ForEach-Object {
        $identity = $_
        $architecture = if ($identity -ceq 'host-x64') {
            'x64'
        } elseif ($identity -like '*arm64ec-*') {
            'arm64ec'
        } else {
            'arm64'
        }
        [ordered]@{
            id = $identity
            architecture = $architecture
            runtimeLibrary = $(if ($identity -ceq 'host-x64' -or $identity -like '*-mt-*') { 'MT' } else { 'MD' })
            floatingPoint = $(if ($identity -like '*-fast') { 'fast' } else { 'precise' })
            sizeMode = $(if ($identity -like 'full/*') { 'full' } else { 'reduced' })
            cpuModel = 'ARM64_A72'
            manifest = "$identity/build.json"
        }
    })
}

function Assert-TsvcBuildIndex {
    param([string]$Root, [object]$ExpectedSha256)
    $indexPath = Join-Path $Root 'samples.json'
    $index = if ($PSBoundParameters.ContainsKey('ExpectedSha256')) {
        Read-JsonHashtable $indexPath 'TSVC sample index' $ExpectedSha256
    } else {
        Read-JsonHashtable $indexPath 'TSVC sample index'
    }
    Assert-ExactKeys $index @('schema', 'sampleSet', 'cpuModel', 'samples') 'TSVC sample index'
    if ($index.schema -ne 1 -or $index.sampleSet -cne 'tsvc' -or
        $index.cpuModel -cne 'ARM64_A72') {
        throw 'TSVC sample index identity mismatch.'
    }
    $actual = @($index.samples)
    $expected = @(Get-ExpectedTsvcSamples)
    if ($actual.Count -ne $expected.Count) {
        throw "TSVC sample index must contain exactly $($expected.Count) identities."
    }
    for ($indexValue = 0; $indexValue -lt $expected.Count; $indexValue++) {
        $sample = $actual[$indexValue]
        if ($sample -isnot [Collections.IDictionary]) {
            throw "TSVC sample index entry $indexValue must be an object."
        }
        Assert-ExactKeys $sample @(
            'id', 'architecture', 'runtimeLibrary', 'floatingPoint',
            'sizeMode', 'cpuModel', 'manifest'
        ) "TSVC sample index entry $indexValue"
        foreach ($field in $expected[$indexValue].Keys) {
            if ($sample[$field] -cne $expected[$indexValue][$field]) {
                throw "TSVC sample index entry $indexValue $field mismatch."
            }
        }
    }
}

function Assert-TsvcBuildManifest {
    param(
        [Collections.IDictionary]$Manifest,
        [string]$Root,
        [string]$Variant,
        [Parameter(Mandatory = $true)]
        [Collections.IDictionary]$TrustedAnchors
    )
    Assert-ExactKeys $Manifest @(
        'schema', 'id', 'architecture', 'runtimeLibrary', 'floatingPoint',
        'sizeMode', 'cpuModel', 'outputDirectory', 'inputs', 'toolchain',
        'objects', 'module', 'artifacts', 'outputs', 'fingerprint'
    ) "TSVC build manifest for $Variant"

    $expectedArchitecture = if ($Variant.StartsWith('arm64ec-')) { 'arm64ec' } else { 'arm64' }
    $expectedRuntime = if ($Variant.Contains('-md-')) { 'MD' } else { 'MT' }
    $expectedFloating = if ($Variant.EndsWith('-fast')) { 'fast' } else { 'precise' }
    $expectedIdentity = [ordered]@{
        schema = 1
        id = $Variant
        architecture = $expectedArchitecture
        runtimeLibrary = $expectedRuntime
        floatingPoint = $expectedFloating
        sizeMode = 'reduced'
        cpuModel = 'ARM64_A72'
    }
    foreach ($field in $expectedIdentity.Keys) {
        if ($Manifest[$field] -cne $expectedIdentity[$field]) {
            throw "TSVC build manifest mismatch for ${Variant}: $field."
        }
    }
    $identityDirectory = [IO.Path]::GetFullPath((Join-Path $Root $Variant))
    if ([IO.Path]::GetFullPath([string]$Manifest.outputDirectory) -cne $identityDirectory) {
        throw "TSVC build manifest outputDirectory mismatch for $Variant."
    }
    $present = @(Get-ChildItem -LiteralPath $identityDirectory -Force |
        ForEach-Object { $_.Name } | Sort-Object)
    if (($present -join '|') -cne (@('build.json', 'tsvc.exe', 'tsvc.map', 'tsvc.pdb') -join '|')) {
        throw "TSVC build manifest identity entries mismatch for $Variant."
    }

    $inputs = @($Manifest.inputs)
    $inputNames = @('tsc.c', 'dummy.c', 'tsvc_platform.h', 'tsvc_size_min.h')
    if ($inputs.Count -ne $inputNames.Count) {
        throw "TSVC build manifest input count mismatch for $Variant."
    }
    for ($inputIndex = 0; $inputIndex -lt $inputs.Count; $inputIndex++) {
        $input = $inputs[$inputIndex]
        if ($input -isnot [Collections.IDictionary]) {
            throw "TSVC build manifest input $inputIndex for $Variant must be an object."
        }
        Assert-ExactKeys $input @('name', 'path', 'sha256', 'consumed') "TSVC build manifest input $inputIndex for $Variant"
        if ($input.name -cne $inputNames[$inputIndex] -or $input.consumed -cne $true) {
            throw "TSVC build manifest input identity mismatch for $Variant."
        }
        Assert-LiveFileRecord $input "TSVC build manifest input hash for $Variant/$($input.name)"
    }
    if ((Get-CanonicalJson $inputs) -cne
        (Get-CanonicalJson @($TrustedAnchors.Inputs))) {
        throw "TSVC build manifest inputs do not match the trusted Task 2 source and configuration anchors for $Variant."
    }
    $configPath = [string]$TrustedAnchors.ConfigPath

    if ($Manifest.toolchain -isnot [Collections.IDictionary]) {
        throw "TSVC build manifest toolchain for $Variant must be an object."
    }
    $toolchain = $Manifest.toolchain
    Assert-ExactKeys $toolchain @(
        'toolsetDirectory', 'toolsetVersion', 'windowsSdkRoot',
        'windowsSdkVersion', 'tools', 'includeDirectories',
        'libraryDirectories', 'libraries'
    ) "TSVC build manifest toolchain for $Variant"
    foreach ($field in @('toolsetDirectory', 'toolsetVersion', 'windowsSdkRoot', 'windowsSdkVersion')) {
        Assert-NonEmptyText $toolchain[$field] "TSVC build manifest $field for $Variant"
    }
    if ([IO.Path]::GetFullPath([string]$toolchain.toolsetDirectory) -cne
            [string]$TrustedAnchors.ToolsetDirectory -or
        [string]$toolchain.toolsetVersion -cne [string]$TrustedAnchors.ToolsetVersion -or
        [IO.Path]::GetFullPath([string]$toolchain.windowsSdkRoot) -cne
            [string]$TrustedAnchors.WindowsSdkRoot -or
        [string]$toolchain.windowsSdkVersion -cne
            [string]$TrustedAnchors.WindowsSdkVersion) {
        throw "TSVC build manifest does not match the trusted Task 2 toolchain anchors for $Variant."
    }
    $tools = @($toolchain.tools)
    if ($tools.Count -ne 2) {
        throw "TSVC build manifest tools for $Variant must contain compiler and linker."
    }
    foreach ($toolIndex in 0..1) {
        $tool = $tools[$toolIndex]
        if ($tool -isnot [Collections.IDictionary]) {
            throw "TSVC build manifest tool $toolIndex for $Variant must be an object."
        }
        Assert-ExactKeys $tool @('role', 'path', 'sha256') "TSVC build manifest tool $toolIndex for $Variant"
        $role = @('compiler', 'linker')[$toolIndex]
        if ($tool.role -cne $role) {
            throw "TSVC build manifest tool role mismatch for $Variant."
        }
        Assert-LiveFileRecord $tool "TSVC build manifest tool hash for $Variant/$role"
    }
    foreach ($directory in @($toolchain.includeDirectories) + @($toolchain.libraryDirectories)) {
        if ($directory -isnot [string] -or
            -not (Test-Path -LiteralPath ([IO.Path]::GetFullPath($directory)) -PathType Container)) {
            throw "TSVC build manifest toolchain directory is unavailable for ${Variant}: $directory"
        }
    }
    $libraries = @($toolchain.libraries)
    if ($libraries.Count -eq 0) {
        throw "TSVC build manifest libraries for $Variant must be non-empty."
    }
    foreach ($library in $libraries) {
        if ($library -isnot [Collections.IDictionary]) {
            throw "TSVC build manifest library for $Variant must be an object."
        }
        Assert-ExactKeys $library @('path', 'sha256') "TSVC build manifest library for $Variant"
        Assert-LiveFileRecord $library "TSVC build manifest library hash for $Variant"
    }

    $objects = @($Manifest.objects)
    if ($objects.Count -ne 2) {
        throw "TSVC build manifest objects for $Variant must contain tsc and dummy."
    }
    for ($objectIndex = 0; $objectIndex -lt $objects.Count; $objectIndex++) {
        $object = $objects[$objectIndex]
        if ($object -isnot [Collections.IDictionary]) {
            throw "TSVC build manifest object $objectIndex for $Variant must be an object."
        }
        Assert-ExactKeys $object @('name', 'source', 'compiler', 'arguments') "TSVC build manifest object $objectIndex for $Variant"
        $expectedName = @('tsc', 'dummy')[$objectIndex]
        if ($object.name -cne $expectedName -or $object.source -cne "$expectedName.c" -or
            [IO.Path]::GetFullPath([string]$object.compiler) -cne
                [IO.Path]::GetFullPath([string]$tools[0].path)) {
            throw "TSVC build manifest object identity mismatch for $Variant/$expectedName."
        }
        $arguments = @($object.arguments)
        $requiredArguments = @(
            '/nologo', '/W4', '/O2', '/GL-', '/Zi', '/TC', '/std:c17',
            '/Brepro', "/fp:$expectedFloating", "/$expectedRuntime",
            '/arch:armv8.0', '/c'
        )
        foreach ($argument in $requiredArguments) {
            if ($argument -cnotin $arguments) {
                throw "TSVC build manifest compiler arguments for $Variant/$expectedName omit $argument."
            }
        }
        if ($expectedArchitecture -ceq 'arm64ec') {
            if ('/arm64EC' -cnotin $arguments) {
                throw "TSVC build manifest compiler arguments for $Variant do not target ARM64EC."
            }
        } elseif ('/arm64EC' -cin $arguments) {
            throw "TSVC build manifest compiler arguments for $Variant unexpectedly target ARM64EC."
        }
        foreach ($directory in @($toolchain.includeDirectories)) {
            if ("/I$directory" -cnotin $arguments) {
                throw "TSVC build manifest compiler arguments for $Variant omit an include directory."
            }
        }
        $sizeArguments = @($arguments | Where-Object { $_ -clike '/DTSVC_CONFIG=*' })
        if ($sizeArguments.Count -ne 1 -or
            $sizeArguments[0] -cne "/DTSVC_CONFIG=`"$configPath`"") {
            throw "TSVC build manifest size configuration mismatch for $Variant."
        }
        if ([IO.Path]::GetFullPath([string]$arguments[-1]) -cne
            [IO.Path]::GetFullPath([string]$inputs[$objectIndex].path)) {
            throw "TSVC build manifest source argument mismatch for $Variant/$expectedName."
        }
    }

    if ($Manifest.module -isnot [Collections.IDictionary]) {
        throw "TSVC build manifest module for $Variant must be an object."
    }
    Assert-ExactKeys $Manifest.module @('file', 'linker', 'arguments') "TSVC build manifest module for $Variant"
    if ($Manifest.module.file -cne 'tsvc.exe' -or
        [IO.Path]::GetFullPath([string]$Manifest.module.linker) -cne
            [IO.Path]::GetFullPath([string]$tools[1].path)) {
        throw "TSVC build manifest module identity mismatch for $Variant."
    }
    $linkArguments = @($Manifest.module.arguments)
    $machine = if ($expectedArchitecture -ceq 'arm64ec') { 'ARM64EC' } else { 'ARM64' }
    foreach ($argument in @(
        '/nologo', "/MACHINE:$machine", '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO',
        '/DEBUG:FULL', '/OPT:NOICF', '/Brepro', '/PDBALTPATH:%_PDB%', '/VERBOSE:LIB'
    )) {
        if ($argument -cnotin $linkArguments) {
            throw "TSVC build manifest linker arguments for $Variant omit $argument."
        }
    }
    foreach ($directory in @($toolchain.libraryDirectories)) {
        if ("/LIBPATH:$directory" -cnotin $linkArguments) {
            throw "TSVC build manifest linker arguments for $Variant omit a library directory."
        }
    }

    $outputs = $Manifest.outputs
    if ($outputs -isnot [Collections.IDictionary]) {
        throw "TSVC build manifest outputs for $Variant must be an object."
    }
    Assert-ExactKeys $outputs @('executable', 'map', 'pdb') "TSVC build manifest outputs for $Variant"
    $outputFiles = [ordered]@{ executable = 'tsvc.exe'; map = 'tsvc.map'; pdb = 'tsvc.pdb' }
    foreach ($outputName in $outputFiles.Keys) {
        $output = $outputs[$outputName]
        if ($output -isnot [Collections.IDictionary]) {
            throw "TSVC build manifest output $outputName for $Variant must be an object."
        }
        Assert-ExactKeys $output @('path', 'sha256') "TSVC build manifest output $outputName for $Variant"
        Assert-LiveFileRecord $output "TSVC build manifest output hash for $Variant/$outputName" `
            (Join-Path $identityDirectory $outputFiles[$outputName])
    }
    $artifacts = @($Manifest.artifacts)
    if ($artifacts.Count -ne 3) {
        throw "TSVC build manifest artifacts for $Variant must contain three records."
    }
    for ($artifactIndex = 0; $artifactIndex -lt 3; $artifactIndex++) {
        $artifact = $artifacts[$artifactIndex]
        if ($artifact -isnot [Collections.IDictionary]) {
            throw "TSVC build manifest artifact $artifactIndex for $Variant must be an object."
        }
        Assert-ExactKeys $artifact @('file', 'sha256') "TSVC build manifest artifact $artifactIndex for $Variant"
        $outputName = @($outputFiles.Keys)[$artifactIndex]
        if ($artifact.file -cne $outputFiles[$outputName] -or
            $artifact.sha256 -cne $outputs[$outputName].sha256) {
            throw "TSVC build manifest artifact provenance mismatch for $Variant."
        }
    }

    try {
        $bound = [string]$Manifest.fingerprint | ConvertFrom-Json -AsHashtable
        $recipe = [string]$bound.recipe | ConvertFrom-Json -AsHashtable
    } catch {
        throw "TSVC build manifest fingerprint for $Variant is invalid JSON."
    }
    Assert-ExactKeys $bound @('recipe', 'libraries') "TSVC build manifest fingerprint for $Variant"
    if ((Get-CanonicalJson @($bound.libraries)) -cne (Get-CanonicalJson $libraries)) {
        throw "TSVC build manifest fingerprint libraries mismatch for $Variant."
    }

    $build = @(Get-TsvcBuildDescriptors | Where-Object { $_.Id -ceq $Variant })
    if ($build.Count -ne 1) {
        throw "TSVC build manifest has no trusted Task 2 descriptor for $Variant."
    }
    $toolArchitecture = if ($expectedArchitecture -ceq 'x64') { 'x64' } else { 'arm64' }
    $expectedTools = @($TrustedAnchors.Tools[$toolArchitecture])
    $expectedIncludes = @($TrustedAnchors.IncludeDirectories)
    $expectedLibraryDirectories = @(
        $TrustedAnchors.LibraryDirectories[$expectedArchitecture])
    if ((Get-CanonicalJson @($toolchain.tools)) -cne
        (Get-CanonicalJson $expectedTools) -or
        (Get-CanonicalJson @($toolchain.includeDirectories)) -cne
        (Get-CanonicalJson $expectedIncludes) -or
        (Get-CanonicalJson @($toolchain.libraryDirectories)) -cne
        (Get-CanonicalJson $expectedLibraryDirectories)) {
        throw "TSVC build manifest does not match the trusted Task 2 toolchain recipe for $Variant."
    }

    $libraryPaths = @{}
    foreach ($library in $libraries) {
        $libraryPath = [IO.Path]::GetFullPath([string]$library.path)
        if ($libraryPaths.ContainsKey($libraryPath)) {
            throw "TSVC build manifest repeats a trusted Task 2 library for $Variant."
        }
        $libraryPaths[$libraryPath] = $true
        $libraryParent = [IO.Path]::GetDirectoryName($libraryPath)
        if ($libraryParent -cnotin $expectedLibraryDirectories) {
            throw "TSVC build manifest library is outside the trusted Task 2 directories for ${Variant}: $libraryPath"
        }
    }

    $trustedPlan = New-TsvcBuildRecipePlan -Build $build[0] `
        -WorkspaceRoot ([string]$TrustedAnchors.WorkspaceRoot) `
        -Builder $TrustedAnchors.Builder `
        -DescriptorHelper $TrustedAnchors.DescriptorHelper `
        -InputRecords @($TrustedAnchors.Inputs) `
        -ToolsetDirectory ([string]$TrustedAnchors.ToolsetDirectory) `
        -ToolsetVersion ([string]$TrustedAnchors.ToolsetVersion) `
        -WindowsSdkRoot ([string]$TrustedAnchors.WindowsSdkRoot) `
        -WindowsSdkVersion ([string]$TrustedAnchors.WindowsSdkVersion) `
        -ToolRecords $expectedTools `
        -IncludeDirectories $expectedIncludes `
        -LibraryDirectories $expectedLibraryDirectories `
        -SourceDirectory ([string]$TrustedAnchors.SourceDirectory) `
        -ConfigPath $configPath `
        -IdentityDirectory $identityDirectory `
        -WorkDirectory ([IO.Path]::GetFullPath(
            (Join-Path $Root ".work\$($Variant.Replace('/', '-'))")))
    if ([string]$bound.recipe -cne [string]$trustedPlan.FingerprintText -or
        (Get-CanonicalJson $objects) -cne
            (Get-CanonicalJson @($trustedPlan.Recipe.objects)) -or
        (Get-CanonicalJson $Manifest.module) -cne
            (Get-CanonicalJson ([ordered]@{
                file = 'tsvc.exe'
                linker = $trustedPlan.Recipe.module.linker
                arguments = @($trustedPlan.Recipe.module.arguments)
            }))) {
        throw "TSVC build manifest does not match the trusted Task 2 recipe for $Variant."
    }
}

function Get-TsvcVariantBuild {
    param(
        [string]$Root,
        [string]$Variant,
        [Parameter(Mandatory = $true)]
        [Collections.IDictionary]$TrustedAnchors,
        [object]$ExpectedSha256
    )
    $manifestPath = Join-Path $Root "$Variant\build.json"
    $manifest = if ($PSBoundParameters.ContainsKey('ExpectedSha256')) {
        Read-JsonHashtable $manifestPath "TSVC build manifest for $Variant" $ExpectedSha256
    } else {
        Read-JsonHashtable $manifestPath "TSVC build manifest for $Variant"
    }
    Assert-TsvcBuildManifest -Manifest $manifest -Root $Root -Variant $Variant `
        -TrustedAnchors $TrustedAnchors
    return New-TsvcVariantBuild -Root $Root -Variant $Variant -Manifest $manifest
}

function New-TsvcVariantBuild {
    param([string]$Root, [string]$Variant, [Collections.IDictionary]$Manifest)
    return [ordered]@{
        path = [IO.Path]::GetFullPath((Join-Path $Root "$Variant\tsvc.exe"))
        sha256 = [string]$Manifest.outputs.executable.sha256
        architecture = [string]$Manifest.architecture
    }
}

function Assert-TsvcBuildReceiptDestination {
    param(
        [string]$Root,
        [string]$Destination,
        [string[]]$ValidatedPaths,
        [scriptblock]$IdentityResolver
    )
    $rootIdentity = Resolve-TsvcReceiptPathIdentity -Path $Root `
        -IdentityResolver $IdentityResolver
    $destinationIdentity = Resolve-TsvcReceiptPathIdentity -Path $Destination `
        -AllowMissing -IdentityResolver $IdentityResolver
    $rootPath = [IO.Path]::TrimEndingDirectorySeparator(
        [string]$rootIdentity.canonical_path)
    $destinationPath = [IO.Path]::TrimEndingDirectorySeparator(
        [string]$destinationIdentity.canonical_path)
    $comparison = [StringComparison]::OrdinalIgnoreCase
    if (($destinationIdentity.exists -and
            [string]$destinationIdentity.file_id -ceq
            [string]$rootIdentity.file_id) -or
        $destinationPath.Equals($rootPath, $comparison) -or
        $destinationPath.StartsWith(
            $rootPath + [IO.Path]::DirectorySeparatorChar, $comparison)) {
        throw 'TSVC build receipt destination resolves inside the validated build root.'
    }
    foreach ($path in $ValidatedPaths) {
        $validatedIdentity = Resolve-TsvcReceiptPathIdentity -Path $path `
            -IdentityResolver $IdentityResolver
        $validatedPath = [IO.Path]::TrimEndingDirectorySeparator(
            [string]$validatedIdentity.canonical_path)
        if (($destinationIdentity.exists -and
                [string]$destinationIdentity.file_id -ceq
                [string]$validatedIdentity.file_id) -or
            $destinationPath.Equals($validatedPath, $comparison)) {
            throw "TSVC build receipt destination collides with a validated filesystem identity: $validatedPath"
        }
    }
    return $destinationPath
}

function Export-TsvcBuildReceipt {
    param([string]$Root, [string]$Destination, [Collections.IDictionary]$TrustedAnchors)
    $rootPath = [IO.Path]::GetFullPath($Root)
    $destinationPath = [IO.Path]::GetFullPath($Destination)
    $indexPath = Join-Path $rootPath 'samples.json'
    $validatedPaths = @($indexPath)
    $indexHash = Get-TsvcFileSha256 $indexPath
    Assert-TsvcBuildIndex -Root $rootPath -ExpectedSha256 $indexHash
    $manifests = [ordered]@{}
    foreach ($variant in $script:TsvcVariants) {
        $manifestPath = Join-Path $rootPath "$variant\build.json"
        $hash = Get-TsvcFileSha256 $manifestPath
        $manifest = Read-JsonHashtable $manifestPath `
            "TSVC build manifest for $variant" $hash
        Assert-TsvcBuildManifest -Manifest $manifest -Root $rootPath `
            -Variant $variant -TrustedAnchors $TrustedAnchors
        $validatedPaths += $manifestPath
        foreach ($record in @($manifest.inputs) +
                @($manifest.toolchain.tools) +
                @($manifest.toolchain.libraries) +
                @($manifest.outputs.Values)) {
            $validatedPaths += [string]$record.path
        }
        $manifests[$variant] = $hash
    }
    $destinationPath = Assert-TsvcBuildReceiptDestination -Root $rootPath `
        -Destination $destinationPath -ValidatedPaths $validatedPaths
    $receipt = [ordered]@{ schema = 1; index_sha256 = $indexHash; manifests = $manifests }
    $receipt | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $destinationPath -Encoding utf8
    Write-Host "Verified TSVC build receipt SHA-256: $(Get-TsvcFileSha256 $destinationPath)"
}

function Import-TsvcBuildReceipt {
    param([string]$Root, [string]$WorkspaceRoot, [string]$Path, [string]$ExpectedSha256)
    $receipt = Read-JsonHashtable $Path 'TSVC build receipt' $ExpectedSha256
    Assert-ExactKeys $receipt @('schema', 'index_sha256', 'manifests') 'TSVC build receipt'
    if ($receipt.schema -cne 1 -or $receipt.manifests -isnot [Collections.IDictionary]) {
        throw 'Invalid TSVC build receipt schema or manifests.'
    }
    Assert-ExactKeys $receipt.manifests $script:TsvcVariants 'TSVC build receipt manifests'
    Assert-TsvcBuildIndex -Root $Root -ExpectedSha256 $receipt.index_sha256

    # A trusted export already verified historical tool paths and recipe. Recheck
    # only live checkout inputs and artifacts here; never open historical paths.
    $inputPaths = [ordered]@{
        'tsc.c' = 'TSVC\tsc.c'
        'dummy.c' = 'TSVC\dummy.c'
        'tsvc_platform.h' = 'TSVC\tsvc_platform.h'
        'tsvc_size_min.h' = 'Qiling\examples\src\windows\tsvc\tsvc_size_min.h'
    }
    $builds = [ordered]@{}
    foreach ($variant in $script:TsvcVariants) {
        $identity = Join-Path $Root $variant
        $manifest = Read-JsonHashtable (Join-Path $identity 'build.json') `
            "TSVC build manifest for $variant" $receipt.manifests[$variant]
        if ($manifest.id -cne $variant -or $manifest.sizeMode -cne 'reduced') {
            throw "TSVC relocated build identity mismatch for $variant."
        }
        foreach ($record in $manifest.inputs) {
            $localPath = Join-Path $WorkspaceRoot $inputPaths[[string]$record.name]
            Assert-TsvcFileHash $localPath $record.sha256 "TSVC build input hash for $variant/$($record.name)"
        }
        $bound = [string]$manifest.fingerprint | ConvertFrom-Json -AsHashtable
        $recipe = [string]$bound.recipe | ConvertFrom-Json -AsHashtable
        Assert-TsvcFileHash (Join-Path $WorkspaceRoot '.vscode\build-windows-arm64.ps1') `
            $recipe.builder.sha256 "TSVC builder hash for $variant"
        Assert-TsvcFileHash (Join-Path $WorkspaceRoot '.vscode\tsvc-build-descriptors.ps1') `
            $recipe.descriptorHelper.sha256 "TSVC descriptor helper hash for $variant"
        foreach ($file in @('tsvc.exe', 'tsvc.map', 'tsvc.pdb')) {
            $record = @($manifest.artifacts | Where-Object { $_.file -ceq $file })
            if ($record.Count -ne 1) { throw "TSVC build manifest for $variant must name $file once." }
            Assert-TsvcFileHash (Join-Path $identity $file) $record[0].sha256 `
                "TSVC build output hash for $variant/$file"
        }
        $builds[$variant] = New-TsvcVariantBuild -Root $Root -Variant $variant -Manifest $manifest
    }
    return $builds
}

function Get-TsvcVcRuntime {
    param([string]$Workspace, [string]$Variant, [string]$Architecture)
    if ($Variant -notlike '*-md-*') {
        return @()
    }
    $fixtureName = if ($Architecture -eq 'arm64ec') { 'arm64ec_windows_tsvc' } else { 'arm64_windows_tsvc' }
    $fixture = Join-Path $Workspace "Qiling\examples\rootfs\$fixtureName"
    $manifest = Read-JsonHashtable (Join-Path $fixture 'windows-manifest.json') "TSVC rootfs manifest for $Variant"
    if ($manifest.samples -isnot [Collections.IDictionary] -or $manifest.samples[$Variant] -isnot [Collections.IDictionary]) {
        throw "TSVC rootfs manifest is missing variant $Variant."
    }
    $required = @($manifest.samples[$Variant].required_dlls)
    $vcNames = @($required | Where-Object {
        $_ -is [string] -and $_ -match '^vcruntime[a-z0-9_]*\.dll$'
    } | ForEach-Object { [string]$_ } | Sort-Object)
    if ($vcNames.Count -eq 0) {
        throw "TSVC rootfs manifest has no app-local VC runtime for $Variant."
    }
    $records = @{}
    foreach ($record in @($manifest.required_dlls)) {
        if ($record -is [Collections.IDictionary] -and $record.path -is [string]) {
            $records[[string]$record.path.ToLowerInvariant()] = $record
        }
    }
    $result = @()
    foreach ($relative in $vcNames) {
        $key = $relative.ToLowerInvariant()
        if (-not $records.ContainsKey($key)) {
            throw "TSVC rootfs manifest has no VC runtime record for ${Variant}: $relative."
        }
        $source = Join-Path $fixture "Windows\System32\$relative"
        $record = $records[$key]
        Assert-Sha256 $record.sha256 "TSVC rootfs VC runtime hash for $Variant/$relative"
        $identity = Get-FileIdentity -Path $source -Name ([IO.Path]::GetFileName($relative))
        if ($identity.sha256 -cne [string]$record.sha256) {
            throw "TSVC rootfs VC runtime hash mismatch for ${Variant}: $relative."
        }
        $result += [ordered]@{ source = $source; identity = $identity }
    }
    return $result
}

function Invoke-TsvcHardwareCollection {
    param(
        [string]$Root,
        [string]$Destination,
        [Collections.IDictionary]$TrustedAnchors,
        [string]$VisualStudioRoot,
        [string]$WindowsSdkVersion,
        [string]$ReceiptPath,
        [string]$ReceiptSha256
    )
    $hostIsWindows = [Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [Runtime.InteropServices.OSPlatform]::Windows
    )
    $architecture = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    Assert-TsvcNativeArm64Host -HostIsWindows $hostIsWindows -Architecture $architecture

    $workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
    $rootPath = [IO.Path]::GetFullPath($Root)
    if ($ReceiptPath) {
        $builds = Import-TsvcBuildReceipt -Root $rootPath -WorkspaceRoot $workspace `
            -Path $ReceiptPath -ExpectedSha256 $ReceiptSha256
    } else {
        if ($null -eq $TrustedAnchors) {
            $TrustedAnchors = Get-LiveTsvcTrustedAnchors -WorkspaceRoot $workspace `
                -VisualStudioRoot $VisualStudioRoot `
                -WindowsSdkVersion $WindowsSdkVersion
        }
        Assert-TsvcBuildIndex -Root $rootPath
        $builds = [ordered]@{}
        foreach ($variant in $script:TsvcVariants) {
            $builds[$variant] = Get-TsvcVariantBuild -Root $rootPath `
                -Variant $variant -TrustedAnchors $TrustedAnchors
        }
    }
    $systemUcrt = Join-Path $env:SystemRoot 'System32\ucrtbase.dll'
    $ucrt = Get-FileIdentity -Path $systemUcrt -Name 'ucrtbase.dll'
    $cpuNames = @(Get-CimInstance Win32_Processor | ForEach-Object { [string]$_.Name.Trim() } | Sort-Object -Unique)
    if ($cpuNames.Count -eq 0 -or @($cpuNames | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count) {
        throw 'Native ARM64 CPU identity is unavailable.'
    }

    $privateRoot = Join-Path $workspace "build\tsvc-hardware-runs\$([guid]::NewGuid().ToString('N'))"
    $variants = [ordered]@{}
    try {
        [void][IO.Directory]::CreateDirectory($privateRoot)
        foreach ($variant in $script:TsvcVariants) {
            $build = $builds[$variant]
            $runtime = @(Get-TsvcVcRuntime -Workspace $workspace -Variant $variant -Architecture $build.architecture)
            $runRoot = Join-Path $privateRoot $variant
            [void][IO.Directory]::CreateDirectory($runRoot)
            $privateExecutable = Join-Path $runRoot 'tsvc.exe'
            Copy-Item -LiteralPath $build.path -Destination $privateExecutable
            Assert-TsvcFileHash $privateExecutable $build.sha256 "TSVC staged executable hash for $variant"
            foreach ($item in $runtime) {
                $privateRuntime = Join-Path $runRoot $item.identity.name
                Copy-Item -LiteralPath $item.source -Destination $privateRuntime
                Assert-TsvcFileHash $privateRuntime $item.identity.sha256 "TSVC staged VC runtime hash for $variant"
            }
            $runs = @(1..3 | ForEach-Object {
                Invoke-NativeTsvcRun -Executable $privateExecutable -WorkingDirectory $runRoot
            })
            $variants[$variant] = [ordered]@{
                executable_sha256 = $build.sha256
                vc_runtime = @($runtime | ForEach-Object { $_.identity })
                runs = $runs
            }
        }
        $receipt = @{
            schema = 1
            host = @{
                architecture = 'ARM64'
                cpu = $cpuNames -join '; '
                windows_build = [Environment]::OSVersion.Version.ToString()
                ucrt = $ucrt
            }
            variants = $variants
        }
        $document = ConvertTo-TsvcHardwareGoldenDocument -ReceiptDocument $receipt
        $destinationPath = [IO.Path]::GetFullPath($Destination)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destinationPath))
        $temporary = "$destinationPath.new"
        $document | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $temporary -Encoding utf8
        Move-Item -LiteralPath $temporary -Destination $destinationPath -Force
        Write-Host "Collected native ARM64 TSVC hardware goldens: $destinationPath"
    } finally {
        if (Test-Path -LiteralPath $privateRoot) {
            Remove-Item -LiteralPath $privateRoot -Recurse -Force
        }
    }
}

if (-not $LibraryOnly) {
    if ([bool]$BuildReceipt -ne [bool]$BuildReceiptSha256 -or ($WriteBuildReceipt -and $BuildReceipt)) {
        throw 'Use -WriteBuildReceipt alone to export, or supply both -BuildReceipt and -BuildReceiptSha256 to collect.'
    }
    if ($WriteBuildReceipt) {
        $workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
        $anchors = Get-LiveTsvcTrustedAnchors -WorkspaceRoot $workspace `
            -VisualStudioRoot $VisualStudioRoot -WindowsSdkVersion $WindowsSdkVersion
        Export-TsvcBuildReceipt -Root ([IO.Path]::GetFullPath($BuildRoot)) `
            -Destination $WriteBuildReceipt -TrustedAnchors $anchors
    } else {
        Invoke-TsvcHardwareCollection -Root $BuildRoot -Destination $OutputPath `
            -VisualStudioRoot $VisualStudioRoot -WindowsSdkVersion $WindowsSdkVersion `
            -ReceiptPath $BuildReceipt -ReceiptSha256 $BuildReceiptSha256
    }
}
