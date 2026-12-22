param([string]$ExpectedCommit)
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
if ((git config --local --get rideprobe.autoPublish) -ne 'true') { return }
$sha=git rev-parse HEAD
if ($sha -ne $ExpectedCommit -or $sha -notmatch '^[0-9a-f]{40}$' -or
    (git branch --show-current) -ne 'main' -or
    (git remote get-url --push origin) -ne 'https://github.com/zhangyonggang76-star/RideProbe.git') {
    throw 'Expected a stable main checkout and the RideProbe origin.'
}
$changes=git status --porcelain
if($LASTEXITCODE -or $changes){throw 'Commit the intended source changes before publishing.'}
$app=(Get-Content AppScope/app.json5 -Raw -Encoding UTF8 | ConvertFrom-Json).app
if($app.versionName -notmatch '^\d+\.\d+\.\d+$'){throw 'Expected a numeric version.'}
$tag="v$($app.versionName)"
$name="RideProbe-$tag-unsigned.hap"
$file=(Resolve-Path 'entry/build/default/outputs/default/entry-default-unsigned.hap').Path
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=[IO.Compression.ZipFile]::OpenRead($file)
try {
    $reader=[IO.StreamReader]::new($zip.GetEntry('module.json').Open())
    try {$manifest=($reader.ReadToEnd() | ConvertFrom-Json).app} finally {$reader.Dispose()}
} finally {$zip.Dispose()}
if ($manifest.bundleName -ne 'com.localride.probe' -or $manifest.versionName -ne $app.versionName -or
    $manifest.versionCode -ne $app.versionCode) {throw 'HAP manifest mismatch.'}
$hash=(Get-FileHash $file).Hash.ToLower()
$env:GCM_INTERACTIVE='never'
$user='zhangyonggang76-star'
$cred=("protocol=https`nhost=github.com`nusername=$user`n`n" | git credential fill | ConvertFrom-StringData)
if(!$cred.password){throw 'Authorization missing'}
$h=@{Authorization="Bearer $($cred.password)";Accept='application/vnd.github+json'}
$api='https://api.github.com'
$url="$api/repos/$user/RideProbe"
if((Invoke-RestMethod -Headers $h -Uri "$api/user").login -ne $user){throw 'Account mismatch'}
$repo=Invoke-RestMethod -Headers $h -Uri $url
if ($repo.full_name -ne "$user/RideProbe" -or $repo.private){throw 'Repository mismatch'}

$releases=Invoke-RestMethod -Headers $h -Uri "$url/releases?per_page=100"
$r=$releases | Where-Object tag_name -eq $tag
if($r -and !$r.draft){
    Write-Host "Already published $tag. Skipping upload."
    return
}
if($r -and $r.target_commitish -ne $sha){throw 'Draft points to another commit.'}
$refs=git ls-remote origin "refs/tags/$tag"
if($LASTEXITCODE -ne 0 -or ($refs -and !$r)){throw 'Existing tag or unavailable remote. No changes made.'}
git push origin "${sha}:refs/heads/main"
if($LASTEXITCODE -ne 0){throw 'Push failed'}
if((Invoke-RestMethod -Headers $h -Uri "$url/commits/main").sha -ne $sha){throw 'Commit mismatch'}
if(!$r){
$body=@"
**未签名 HAP，安装前请自行签名。** [版本说明和安装方法](https://github.com/zhangyonggang76-star/RideProbe/blob/$tag/README.md)

SHA-256  $hash
"@
$json=@{tag_name=$tag;target_commitish=$sha;name="骑行助手 $tag（未签名）";body=$body;draft=$true;prerelease=$true}|ConvertTo-Json
$r=Invoke-RestMethod -Method Post -Headers $h -Uri "$url/releases" -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8'
}
if($r.target_commitish -ne $sha -or !$r.name.Contains('未签名')){throw 'Existing release needs review'}
$asset=$r.assets | Where-Object name -eq $name
if(!$asset){
$asset=Invoke-RestMethod -Headers $h -Method Post -Uri "https://uploads.github.com/repos/$user/RideProbe/releases/$($r.id)/assets?name=$name" -InFile $file -ContentType 'application/octet-stream'
}
$asset | Select-Object name,state,size,digest
if($asset.state -ne 'uploaded' -or $asset.size -ne (Get-Item $file).Length -or $asset.digest -ne "sha256:$hash"){throw 'Verify digest'}
if($r.draft){$r=Invoke-RestMethod -Headers $h -Method Patch -Uri "$url/releases/$($r.id)" -Body '{"draft":false,"prerelease":true}' -ContentType 'application/json'}
$check=Invoke-RestMethod -Headers $h -Uri "$url/releases/tags/$tag"
$check | Format-List html_url,draft,prerelease
$check.assets | Format-List browser_download_url,digest
$published=git ls-remote origin "refs/tags/$tag"
if(!$published -or $published.Split()[0] -ne $sha -or $check.draft -or
   !($check.assets | Where-Object { $_.name -eq $name -and $_.digest -eq "sha256:$hash" })){
    throw 'Published release verification failed.'
}
