param(
  [string]$BuildTools,
  [string]$AndroidJar,
  [string]$ApiOrigin = '',
  [string]$CaFile,
  [string]$PublicKeyPin
)
$ErrorActionPreference = 'Stop'
function Invoke-BuildStep($exe) {
  & $exe @args
  if ($LASTEXITCODE -ne 0) { throw "$exe failed ($LASTEXITCODE)" }
}
if (!$BuildTools -and $env:ANDROID_HOME) { $BuildTools = Join-Path $env:ANDROID_HOME 'build-tools/35.0.0' }
if (!$AndroidJar -and $env:ANDROID_HOME) { $AndroidJar = Join-Path $env:ANDROID_HOME 'platforms/android-35/android.jar' }
if (!$BuildTools -or !$AndroidJar) { throw 'Set ANDROID_HOME or supply -BuildTools and -AndroidJar.' }
$tools = (Resolve-Path -LiteralPath $BuildTools).Path
$api = (Resolve-Path -LiteralPath $AndroidJar).Path
$endpoint = ''
if ($ApiOrigin) {
  if ($ApiOrigin -notmatch '^https://[a-z0-9.-]+(:[0-9]{1,5})?/?\z' -or
      ![Uri]::IsWellFormedUriString($ApiOrigin, [UriKind]::Absolute) -or ([Uri]$ApiOrigin).Port -lt 1) {
    throw 'Expected https://host[:port] without credentials, path or query.'
  }
  $endpoint = $ApiOrigin.TrimEnd('/') + '/api/'
}
if ([bool]$CaFile -ne [bool]$PublicKeyPin) { throw 'Supply both -CaFile and -PublicKeyPin.' }
if ($CaFile) {
  if (!$endpoint -or $PublicKeyPin -cnotmatch '^[A-Za-z0-9+/]{43}=\z') { throw 'Expected HTTPS origin and a Base64 SHA-256 public key pin.' }
  $cert = Get-Content -Raw -LiteralPath $CaFile
  if ($cert -cnotmatch '\A\s*-----BEGIN CERTIFICATE-----[A-Za-z0-9+/=\s]+-----END CERTIFICATE-----\s*\z') {
    throw 'Expected one public PEM certificate only.'
  }
}
Push-Location $PSScriptRoot
try {
  foreach ($file in Get-ChildItem assets/*.js) { Invoke-BuildStep node --check $file.FullName }
  # Isolate each build so previous targets and certificates cannot be packaged by accident.
  $work = Join-Path $PSScriptRoot ('build/' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path "$work/classes","$work/dex","$work/res/xml","$work/res/drawable" -Force | Out-Null
  Copy-Item res/drawable/icon.xml "$work/res/drawable/"
  Copy-Item res/xml/security.xml "$work/res/xml/"
  if ($CaFile) {
    New-Item -ItemType Directory "$work/res/raw" | Out-Null
    Set-Content "$work/res/raw/issuer.pem" $cert -Encoding ascii
    $domain = ([Uri]$ApiOrigin).Host
    @"
<network-security-config>
  <domain-config cleartextTrafficPermitted="false">
    <domain>$domain</domain>
    <trust-anchors><certificates src="@raw/issuer"/></trust-anchors>
    <pin-set><pin digest="SHA-256">$PublicKeyPin</pin></pin-set>
  </domain-config>
</network-security-config>
"@ | Set-Content "$work/res/xml/security.xml" -Encoding ascii
  }
  Set-Content "$work/Target.java" ('package com.tianan.questions; final class Target {static final String API="' + $endpoint + '";}') -Encoding ascii
  Invoke-BuildStep "$tools/aapt2.exe" compile --dir "$work/res" -o "$work/res.zip"
  Push-Location $work
  try {
    Invoke-BuildStep jar xf $api resources.arsc
    Invoke-BuildStep jar cf0 framework-res.apk resources.arsc
  } finally { Pop-Location }
  Invoke-BuildStep "$tools/aapt2.exe" link -o "$work/base.apk" -I "$work/framework-res.apk" --manifest AndroidManifest.xml -A assets "$work/res.zip"
  Invoke-BuildStep javac -encoding UTF-8 --release 8 -classpath $api -d "$work/classes" "$work/Target.java" src/MainActivity.java
  Invoke-BuildStep jar cf "$work/app.jar" -C "$work/classes" .
  Invoke-BuildStep java -cp "$tools/lib/d8.jar" com.android.tools.r8.D8 --lib $api --min-api 26 --output "$work/dex" "$work/app.jar"
  Invoke-BuildStep jar uf "$work/base.apk" -C "$work/dex" classes.dex
  Invoke-BuildStep "$tools/zipalign.exe" -f 4 "$work/base.apk" "$work/aligned.apk"
  Invoke-BuildStep "$tools/zipalign.exe" -c 4 "$work/aligned.apk"
  Copy-Item "$work/aligned.apk" build/Tianan-unsigned.apk -Force
  Get-FileHash build/Tianan-unsigned.apk
} finally { Pop-Location }
