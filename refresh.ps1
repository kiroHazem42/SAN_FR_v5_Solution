# Rebuilds the numbered step folders of SAN_FR_v5_Solution from the main project's force-app.
# For the maintainer only: it needs the main project folder next to this one (..\force-app).
# The numbered folders are also the deploy source of this repository (see sfdx-project.json).
# Run after any change to the solution:  powershell -ExecutionPolicy Bypass -File refresh.ps1

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$src  = Join-Path (Split-Path -Parent $here) 'force-app\main\default'
if (-not (Test-Path -LiteralPath $src)) { throw "Main project not found: $src" }

function Get-ClassFiles([string[]]$names) { foreach ($n in $names) { "classes/$n.cls"; "classes/$n.cls-meta.xml" } }

$map = [ordered]@{
    '01_Agent' = @(
        'aiAuthoringBundles/SAN_AllianceSummaryFR_5',
        'genAiFunctions/SAN_FR_Get_Alliance_Digest_V5')
    '02_Find_Contract_File' = @(
        (Get-ClassFiles 'SAN_GetAllianceSummaryData'))
    '03_Get_Alliance_Digest' = @(
        (Get-ClassFiles 'SAN_FR_GetAllianceDigest'))
    '04_Plan_Parts' = @(
        (Get-ClassFiles 'SAN_FR_Planner', 'SAN_FR_Data360', 'SAN_FR_Settings')) + @(
        'objects/SAN_FR_Setting__mdt',
        'customMetadata/SAN_FR_Setting.Default.md-meta.xml',
        'objects/SAN_FR_Doc_Extract__c')
    '05_Read_Parts' = @(
        (Get-ClassFiles 'SAN_FR_ExtractJob', 'SAN_FR_Llm', 'SAN_FR_Items'))
    '06_Card' = @(
        (Get-ClassFiles 'SAN_FR_SummaryCard', 'SAN_FR_SummaryController', 'SAN_FR_ReadingCard', 'SAN_FR_ReadyController')) + @(
        'lwc/sanFrSummaryCard',
        'lightningTypes/sanFrSummaryCard',
        'lwc/sanFrReadingCard',
        'lightningTypes/sanFrReadingCard')
    '07_Notify_User' = @(
        (Get-ClassFiles 'SAN_FR_Notifier', 'SAN_FR_WaitController')) + @(
        'objects/SAN_FR_Read_Request__c',
        'objects/SAN_FR_Summary_Ready__e',
        'notificationtypes/SAN_FR_Summary_Ready.notiftype-meta.xml',
        'lwc/sanFrReadyNotifier',
        'lwc/sanFrReadyModal',
        'flexipages/Bali_Admin_App_UtilityBar1.flexipage-meta.xml',
        'flexipages/Bali_Partnering_App_UtilityBar.flexipage-meta.xml')
    '08_Write_Summary' = @(
        (Get-ClassFiles 'SAN_FR_SummaryService', 'SAN_FR_SummaryJob', 'SAN_FR_SummaryBuilder')) + @(
        'objects/SAN_FR_Summary_Part__c')
    '09_Access' = @(
        'permissionsets/SAN_FR_Access.permissionset-meta.xml',
        'permissionsets/SAN_FR_Agent_Access.permissionset-meta.xml')
    '10_Admin_Data_Viewer' = @(
        'applications/SAN_FR_Full_Read_Data.app-meta.xml',
        'tabs/SAN_FR_Doc_Extract__c.tab-meta.xml',
        'tabs/SAN_FR_Summary_Part__c.tab-meta.xml',
        'tabs/SAN_FR_Read_Request__c.tab-meta.xml',
        'layouts/SAN_FR_Doc_Extract__c-SAN FR Document Extract Layout.layout-meta.xml',
        'layouts/SAN_FR_Summary_Part__c-SAN FR Summary Part Layout.layout-meta.xml',
        'layouts/SAN_FR_Read_Request__c-SAN FR Read Request Layout.layout-meta.xml',
        'permissionsets/SAN_FR_Data_Viewer.permissionset-meta.xml')
    '11_Tests' = @(
        (Get-ClassFiles 'SAN_FR_Test', 'SAN_FR_V2Test', 'SAN_FR_V3Test', 'SAN_FR_V4Test', 'SAN_FR_V5Test', 'SAN_GetAllianceSummaryDataTest'))
}

# Only the numbered step folders are rebuilt; README.md, 00_Explained, the project files and this script are kept.
foreach ($step in $map.Keys) {
    $dst = Join-Path $here $step
    if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
}

$copied = 0; $missing = @()
foreach ($step in $map.Keys) {
    foreach ($rel in $map[$step]) {
        $from = Join-Path $src $rel
        $to   = Join-Path (Join-Path $here $step) $rel
        if (-not (Test-Path -LiteralPath $from)) { $missing += "$step <- $rel"; continue }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
        Copy-Item -LiteralPath $from -Destination $to -Recurse -Force
        $copied++
    }
}

Write-Output "Copied $copied entries from force-app."
if ($missing.Count -gt 0) { Write-Output 'Missing in force-app (not copied):'; $missing | ForEach-Object { Write-Output "  $_" } }
