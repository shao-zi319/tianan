# Windows helper for the unsigned HarmonyOS project. No installation or signing.
[CmdletBinding()]
param(
    [ValidateSet('debug','release')][string]$Mode = 'debug',
    [string]$Studio = $env:DEVECO_STUDIO_HOME,
    [switch]$Proof
)
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Studio)) {
    throw 'Set DEVECO_STUDIO_HOME or pass -Studio with the DevEco Studio installation directory.'
}
$Studio = (Resolve-Path -LiteralPath $Studio).Path
$root = Split-Path -Parent $PSScriptRoot
$hvigor = Join-Path $Studio 'tools/hvigor/bin/hvigorw.bat'
foreach ($file in @('tools/hvigor/bin/hvigorw.bat','jbr/bin/java.exe','tools/node/node.exe','sdk/default/openharmony')) {
    if (-not (Test-Path -LiteralPath (Join-Path $Studio $file))) { throw "DevEco component not found: $file" }
}

$previous = @($env:DEVECO_SDK_HOME, $env:JAVA_HOME, $env:PATH)
Push-Location -LiteralPath $root
try {
    if ($Proof) {
        $created = & node tools/offline-proof.mjs
        if ($LASTEXITCODE -ne 0 -or $created -notmatch '^Generated (\.local/offline-proof(?:-[0-9]+)?), ') {
            throw 'Cannot create local verification project.'
        }
        $folder = $Matches[1]
        Write-Output $created
        Set-Location -LiteralPath (Join-Path $root $folder)
    }
    $profile = Get-Content -LiteralPath 'build-profile.json5' -Encoding UTF8 -Raw | ConvertFrom-Json
    if (@($profile.app.signingConfigs).Count -ne 0) { throw 'Use an unsigned checkout for this build.' }
    $env:DEVECO_SDK_HOME = Join-Path $Studio 'sdk'
    $env:JAVA_HOME = Join-Path $Studio 'jbr'
    $env:PATH = "$Studio/tools/node;$Studio/tools/ohpm/bin;$Studio/tools/hvigor/bin;$Studio/sdk/default/openharmony/toolchains;$Studio/jbr/bin;$env:PATH"
    & $hvigor --mode module -p product=default -p module=entry@default -p "buildMode=$Mode" assembleHap --no-daemon --no-parallel
    if ($LASTEXITCODE -ne 0) { throw 'Hvigor build failed.' }
    $hap = (Resolve-Path -LiteralPath 'entry/build/default/outputs/default/entry-default-unsigned.hap').Path
    & (Join-Path $PSScriptRoot 'check-hap.ps1') -Path $hap -Mode $Mode -Proof:$Proof
} finally {
    $env:DEVECO_SDK_HOME, $env:JAVA_HOME, $env:PATH = $previous
    Pop-Location
}
