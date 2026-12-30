# Inspect the actual output, including effective permissions and packaged resources.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Path,
    [ValidateSet('debug','release')][string]$Mode = 'debug',
    [switch]$Proof
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$path = (Resolve-Path -LiteralPath $Path).Path
$bundle = if ($Proof) { 'com.tianan.offline.proof' } else { 'com.tianan.offline' }
$zip = [IO.Compression.ZipFile]::OpenRead($path)
try {
    $reader = [IO.StreamReader]::new($zip.GetEntry('module.json').Open())
    try { $cfg = ConvertFrom-Json -InputObject ($reader.ReadToEnd()) } finally { $reader.Dispose() }
    if ($cfg.app.bundleName -cne $bundle -or $cfg.module.mainElement -cne 'EntryAbility') { throw 'Unexpected app ID or entry ability.' }
    if ([bool]$cfg.app.debug -ne ($Mode -eq 'debug')) { throw 'Unexpected build mode.' }
    $permissions = @($cfg.module.requestPermissions | Where-Object { $_ } | ForEach-Object { $_.name })
    $allowed = if ($Proof) { '' } else { 'ohos.permission.INTERNET' }
    if (($permissions -join ',') -cne $allowed) { throw 'Unexpected permission list.' }
    if ($null -eq $zip.GetEntry('ets/modules.abc') -or $zip.GetEntry('ets/modules.abc').Length -le 0) { throw 'Missing bytecode.' }
    $names = @($zip.Entries | ForEach-Object { $_.FullName })
    if ($names -match '(^|/)(\.local|\.git|tests|secrets|node_modules)/|\.(?:p12|p7b|pem|cer|key|db|tianan|tianan\.json|log|keystore)$') {
        throw 'Unexpected private files in the application.'
    }
    if (@($names | Sort-Object -Unique).Count -ne $names.Count) { throw 'Duplicate archive entry.' }
    $raw = Join-Path (Split-Path -Parent $PSScriptRoot) 'entry/src/main/resources/rawfile'
    $files = @(Get-ChildItem -LiteralPath $raw -File)
    if (@($names | Where-Object { $_ -like 'resources/rawfile/*' -and !$_.EndsWith('/') }).Count -ne $files.Count) {
        throw 'Unexpected rawfile manifest.'
    }
    foreach ($file in $files) {
        $entry = $zip.GetEntry('resources/rawfile/' + $file.Name)
        if ($null -eq $entry) { throw ('Missing resource: ' + $file.Name) }
        $bytes = $entry.Open()
        try { $actual = (Get-FileHash -InputStream $bytes -Algorithm SHA256).Hash } finally { $bytes.Dispose() }
        if ($actual -cne (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash) { throw ('Resource mismatch: ' + $file.Name) }
    }
    Write-Output "PASS $bundle $($cfg.app.versionName) $Mode, $($permissions.Count) permissions, $($files.Count) raw resources match sources."
    Write-Output $path
    Write-Output ('SHA256 ' + (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash)
} finally { $zip.Dispose() }
