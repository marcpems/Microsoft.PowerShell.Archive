# Copyright (c) Microsoft Corporation.
# Licensed under the MIT License.

param([string] $RepositoryPath, [string] $OutputPath)
$ErrorActionPreference = 'Stop'
$RepositoryPath = (Resolve-Path -LiteralPath $RepositoryPath).ProviderPath
Import-Module Pester -MaximumVersion 4.99 -ErrorAction Stop
Import-Module "$RepositoryPath\Microsoft.PowerShell.Archive\Microsoft.PowerShell.Archive.psd1" -Force
$result = Invoke-Pester -Script "$RepositoryPath\Tests" -PassThru -OutputFormat NUnitXml -OutputFile $OutputPath -Show Failed,Summary
$result | Select-Object TotalCount, PassedCount, FailedCount, SkippedCount, PendingCount | ConvertTo-Json
if ($result.FailedCount -gt 0) { exit 1 }
exit 0
