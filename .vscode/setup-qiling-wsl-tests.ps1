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

throw 'WSL test setup is retired; only Windows hosts and guests are supported.'
