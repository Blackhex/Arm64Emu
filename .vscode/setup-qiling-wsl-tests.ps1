[CmdletBinding()]
param(
    [switch]$VerifyOnly,
    [switch]$Rebuild,
    [switch]$InstallSystemPackages,
    [ValidateSet('Release', 'Debug')]
    [string]$Configuration = 'Release',
    [string]$Distro = 'Ubuntu-24.04',
    [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$setupScriptRelative = 'Qiling/tests/tools/setup_wsl_tests.py'
$verifyScriptRelative = 'Qiling/tests/tools/verify_wsl_tests.py'
$pointerDirectory = Join-Path $WorkspaceRoot 'build/pytest-wsl'
$pointerPath = Join-Path $pointerDirectory 'receipt-pointer.json'
$requiredToolPackages = [ordered]@{
    python3 = @('python3', 'python3-venv', 'python3-dev', 'python3-psutil')
    cmake = @('cmake')
    ninja = @('ninja-build')
    git = @('git')
    'pkg-config' = @('pkg-config')
    cc = @('build-essential')
    file = @('file')
}

function Get-RequiredTools {
    return @($requiredToolPackages.Keys)
}

function Get-RequiredPackages {
    $packages = New-Object 'System.Collections.Generic.List[string]'
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($tool in $requiredToolPackages.Keys) {
        foreach ($package in @($requiredToolPackages[$tool])) {
            if ($seen.Add([string]$package)) {
                $packages.Add([string]$package)
            }
        }
    }
    return @($packages.ToArray())
}

$requiredTools = Get-RequiredTools
$requiredPackages = Get-RequiredPackages

function Invoke-Wsl {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,
        [switch]$AllowFailure
    )

    $output = & wsl.exe @Arguments 2>&1
    $exitCode = $LASTEXITCODE
    if (-not $AllowFailure -and $exitCode -ne 0) {
        $message = if ($output) { ($output -join [Environment]::NewLine) } else { 'wsl.exe failed without output.' }
        throw $message
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output = @($output)
        Text = ($output -join [Environment]::NewLine).Trim()
    }
}

function Get-WslWorkspacePath {
    param([string]$Root)

    $escapedRoot = $Root.Replace('\', '\\')
    $result = Invoke-Wsl -Arguments @('-d', $Distro, '--', 'wslpath', '-a', $escapedRoot)
    if (-not $result.Text) {
        throw 'wslpath returned an empty workspace path.'
    }
    return $result.Text
}

function Get-WslHome {
    $result = Invoke-Wsl -Arguments @('-d', $Distro, '--', 'bash', '-lc', 'printf %s "$HOME"')
    if (-not $result.Text) {
        throw 'Unable to resolve the WSL home directory.'
    }
    return $result.Text
}

function Get-WslCacheRoot {
    param([string]$WslHome)

    $workspaceLeaf = Split-Path -Leaf $WorkspaceRoot
    return "$WslHome/.cache/arm64emu/$workspaceLeaf"
}

function Get-RootfsCommit {
    $rootfsRepo = Join-Path $WorkspaceRoot 'Qiling/examples/rootfs'
    $result = & git -C $rootfsRepo rev-parse HEAD 2>&1
    if ($LASTEXITCODE -ne 0) {
        $message = if ($result) { ($result -join [Environment]::NewLine) } else { 'git rev-parse failed without output.' }
        throw $message
    }
    return ($result -join [Environment]::NewLine).Trim()
}

function Get-ReceiptPointer {
    if (-not (Test-Path -LiteralPath $pointerPath)) {
        return $null
    }
    return Get-Content -LiteralPath $pointerPath -Raw -Encoding utf8 | ConvertFrom-Json
}

function Write-ReceiptPointer {
    param(
        [string]$WslWorkspace,
        [string]$CacheRoot,
        [string]$ReceiptPath
    )

    New-Item -ItemType Directory -Path $pointerDirectory -Force | Out-Null
    [ordered]@{
        schema = 1
        distro = $Distro
        workspace = $WorkspaceRoot
        wsl_workspace = $WslWorkspace
        cache_root = $CacheRoot
        receipt_path = $ReceiptPath
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $pointerPath -Encoding utf8
}

function Get-MissingTools {
    $probe = 'missing=(); for tool in ' + ($requiredTools -join ' ') + '; do command -v "\$tool" >/dev/null 2>&1 || missing+=("\$tool"); done; if ! python3 -c "import psutil" >/dev/null 2>&1; then missing+=("python3-psutil"); fi; printf ''%s
'' "\${missing[@]}"; test \${#missing[@]} -eq 0'
    $result = Invoke-Wsl -Arguments @('-d', $Distro, '--', 'bash', '-lc', $probe) -AllowFailure
    $missing = @()
    foreach ($line in $result.Output) {
        $text = [string]$line
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            $missing += $text.Trim()
        }
    }
    return [pscustomobject]@{
        ExitCode = $result.ExitCode
        Missing = $missing
    }
}

function Write-InstallCommands {
    Write-Host "wsl.exe -d $Distro -u root -- apt-get update"
    Write-Host ('wsl.exe -d ' + $Distro + ' -u root -- apt-get install -y ' + ($requiredPackages -join ' '))
}

function Invoke-WslPython {
    param(
        [string]$ScriptPath,
        [string[]]$ScriptArguments
    )

    $qilingRoot = "$wslWorkspace/Qiling"
    $arguments = @('-d', $Distro, '--', 'env', "PYTHONPATH=$qilingRoot", 'python3', $ScriptPath) + $ScriptArguments
    $result = Invoke-Wsl -Arguments $arguments -AllowFailure
    if ($result.ExitCode -ne 0) {
        if ($result.Text) {
            Write-Error $result.Text
        }
        exit 1
    }
}

$wslWorkspace = $null
$wslHome = $null
$cacheRoot = $null
$receiptPath = $null

if ($VerifyOnly) {
    $pointer = Get-ReceiptPointer
    if ($null -eq $pointer) {
        Write-Error 'Missing setup-receipt.json pointer. Run Setup/Qiling/Test/WSL first.'
        exit 1
    }
    $wslWorkspace = [string]$pointer.wsl_workspace
    $cacheRoot = [string]$pointer.cache_root
    $receiptPath = [string]$pointer.receipt_path
    Invoke-WslPython -ScriptPath ("$wslWorkspace/$verifyScriptRelative") -ScriptArguments @(
        '--workspace',
        $wslWorkspace,
        '--receipt',
        $receiptPath,
        '--configuration',
        'Release'
    )
    Invoke-WslPython -ScriptPath ("$wslWorkspace/$verifyScriptRelative") -ScriptArguments @(
        '--workspace',
        $wslWorkspace,
        '--receipt',
        $receiptPath,
        '--configuration',
        'Debug'
    )
    exit 0
}

$missing = Get-MissingTools
if ($missing.ExitCode -ne 0 -and $missing.Missing.Count -gt 0) {
    if (-not $InstallSystemPackages) {
        Write-Error ('Missing WSL system packages: ' + ($missing.Missing -join ', '))
        Write-InstallCommands
        exit 1
    }
    & wsl.exe '-d' $Distro '-u' 'root' '--' 'apt-get' 'update'
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    & wsl.exe '-d' $Distro '-u' 'root' '--' 'apt-get' 'install' '-y' @requiredPackages
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}

$wslWorkspace = Get-WslWorkspacePath -Root $WorkspaceRoot
$wslHome = Get-WslHome
$cacheRoot = Get-WslCacheRoot -WslHome $wslHome
$receiptPath = "$cacheRoot/setup-receipt.json"
$rootfsCommit = Get-RootfsCommit
$setupArgs = @(
    '--workspace',
    $wslWorkspace,
    '--cache-root',
    $cacheRoot,
    '--rootfs-commit',
    $rootfsCommit
)
if ($Rebuild) {
    $setupArgs += '--rebuild'
}

Invoke-WslPython -ScriptPath ("$wslWorkspace/$setupScriptRelative") -ScriptArguments $setupArgs
Write-ReceiptPointer -WslWorkspace $wslWorkspace -CacheRoot $cacheRoot -ReceiptPath $receiptPath
Invoke-WslPython -ScriptPath ("$wslWorkspace/$verifyScriptRelative") -ScriptArguments @(
    '--workspace',
    $wslWorkspace,
    '--receipt',
    $receiptPath,
    '--configuration',
    'Release'
)
Invoke-WslPython -ScriptPath ("$wslWorkspace/$verifyScriptRelative") -ScriptArguments @(
    '--workspace',
    $wslWorkspace,
    '--receipt',
    $receiptPath,
    '--configuration',
    'Debug'
)