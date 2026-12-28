. ./common.ps1
$case=(Get-Content php.json -Raw | ConvertFrom-Json -AsHashtable)[$env:CASE]
if (!$case) { throw 'No matching PHP case' }
$root=Join-Path $env:RUNNER_TEMP 'php-build'
Fetch-Zip $case.artifact $root
$probe = Join-Path $env:RUNNER_TEMP 'cert-times.php'
@'
<?php
$times = [];
foreach (['LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUVzVENDQTVtZ0F3SUJBZ0lRZHdyR3dycFJwQndkWFMrWnNtc01HakFOQmdrcWhraUc5dzBCQVFVRkFEQSsKTVFzd0NRWURWUVFHRXdKUVRERWJNQmtHQTFVRUNoTVNWVzVwZW1WMGJ5QlRjQzRnZWlCdkxtOHVNUkl3RUFZRApWUVFERXdsRFpYSjBkVzBnUTBFd0loZ1BNakF3T1RBek1ETXhNalV6TVRoYUdBOHlNREkwTURNd016RXlOVE14Ck9Gb3dkekVMTUFrR0ExVUVCaE1DVUV3eElqQWdCZ05WQkFvVEdWVnVhWHBsZEc4Z1ZHVmphRzV2Ykc5bmFXVnoKSUZNdVFTNHhKekFsQmdOVkJBc1RIa05sY25SMWJTQkRaWEowYVdacFkyRjBhVzl1SUVGMWRHaHZjbWwwZVRFYgpNQmtHQTFVRUF4TVNRMlZ5ZEhWdElFeGxkbVZzSUVsSklFTkJNSUlCSWpBTkJna3Foa2lHOXcwQkFRRUZBQU9DCkFROEFNSUlCQ2dLQ0FRRUE0TEUwSXh3OGg1THBlcjl0SFZ0WmtXSXVqeFlzUFZnVVpBQmVaWmdRc0tUZEpqYUcKVlA2NEIvb2lFVjVIZDNBeFJxYVo3ZFJSc2Y0UGcvUFNTLzJtSFJRUS9TSDNYQUNickRIbXVjRHZZZ3RVL1dvWgp5cDlkNlBYVlBZNGo3SjV0LzUycytFYlpENXN3U3VRTEdqWjlpd2c5c1hYM0pkSjlUeStCM3o4MG9pYWpwSzBCCndxQXhyY1gzRGVrRU9rbmo3TGtBT0s2aXVRS0k4NVJFajRJVmI5a0Q3S0tJV2RJU0diZkw0RXpoL1RQNTFlMEwKL1doVEo3bEhiSGJSekZmUFUvb2kzUXl0NXRFZXhyUEtlKzZOK0pyZWpkYjVZYTdOZTN0S3VqRFU3S2xiTytkbgpwekZIN1ZIa0JQSmNRSjdRVXJwclBhcVZzVmczSkoxUFhUcVZud0lEQVFBQm80SUJiRENDQVdnd0R3WURWUjBUCkFRSC9CQVV3QXdFQi96QWRCZ05WSFE0RUZnUVVnR0lSM3NCcnB4RGhDUEJWdERDRHYvcVBDR0F3VWdZRFZSMGoKQkVzd1NhRkNwRUF3UGpFTE1Ba0dBMVVFQmhNQ1VFd3hHekFaQmdOVkJBb1RFbFZ1YVhwbGRHOGdVM0F1SUhvZwpieTV2TGpFU01CQUdBMVVFQXhNSlEyVnlkSFZ0SUVOQmdnTUJBQ0F3RGdZRFZSMFBBUUgvQkFRREFnRUdNQ3dHCkExVWRId1FsTUNNd0lhQWZvQjJHRzJoMGRIQTZMeTlqY213dVkyVnlkSFZ0TG5Cc0wyTmhMbU55YkRCb0JnZ3IKQmdFRkJRY0JBUVJjTUZvd0tBWUlLd1lCQlFVSE1BR0dIR2gwZEhBNkx5OXpkV0pqWVM1dlkzTndMV05sY25SMQpiUzVqYjIwd0xnWUlLd1lCQlFVSE1BS0dJbWgwZEhBNkx5OXlaWEJ2YzJsMGIzSjVMbU5sY25SMWJTNXdiQzlqCllTNWpaWEl3T2dZRFZSMGdCRE13TVRBdkJnUlZIU0FBTUNjd0pRWUlLd1lCQlFVSEFnRVdHV2gwZEhCek9pOHYKZDNkM0xtTmxjblIxYlM1d2JDOURVRk13RFFZSktvWklodmNOQVFFRkJRQURnZ0VCQUkvalNEQVcvdzlxTHpGNgo0b1FpSVJCN2RHS3AyTmxqMjd4WkZZREJSSU5uNERLeVpFeGtwYW5BU0Yyb2Y5ZUV6dnJTK3FvRFkyOW1oWENpCk1raUdyMHZDc1ZobjBSZVVwamc0WjVTc2lRaFoyQkdTalhpT0pnYURJN0R3MU1IN1J1NmpkZlNiTHlkOTdFRmoKRVIwRVJHZHJjQTJrTHc3S2ZRbTc4SWtDbFhFRUtqS25BVVRuMWQvNVk0VXVCV0RDRUwwRkxnTzlBcU5YRXpJeQpybFhWR0lzNzNrZGVmQUsrWjFUNmRtODN2VXJETXl6ZW1XTlJCSTJ0VkJ1amtONnprYUY2dVBqRTRoZm9Ja0VRClo0MzE3YnlGa0c0bXhqQVRVK3RRTEcxQnM4OEhVQU9yeHRKT28vV29lQ05zRkpheGJZUHQ0b1FHeElWWWR6MjkKT1VYOUNRQT0KLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo=','LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSURiRENDQXRXZ0F3SUJBZ0lKQUs3RlZzeHlOMUNpTUEwR0NTcUdTSWIzRFFFQkJRVUFNSUdCTVFzd0NRWUQKVlFRR0V3SkNVakVhTUJnR0ExVUVDQk1SVW1sdklFZHlZVzVrWlNCa2J5QlRkV3d4RlRBVEJnTlZCQWNUREZCdgpjblJ2SUVGc1pXZHlaVEVlTUJ3R0ExVUVBeE1WU0dWdWNtbHhkV1VnWkc4Z1RpNGdRVzVuWld4dk1SOHdIUVlKCktvWklodmNOQVFrQkZoQm9ibUZ1WjJWc2IwQndhSEF1Ym1WME1CNFhEVEE0TURZek1ERXdNamcwTTFvWERUQTQKTURjek1ERXdNamcwTTFvd2dZRXhDekFKQmdOVkJBWVRBa0pTTVJvd0dBWURWUVFJRXhGU2FXOGdSM0poYm1SbApJR1J2SUZOMWJERVZNQk1HQTFVRUJ4TU1VRzl5ZEc4Z1FXeGxaM0psTVI0d0hBWURWUVFERXhWSVpXNXlhWEYxClpTQmtieUJPTGlCQmJtZGxiRzh4SHpBZEJna3Foa2lHOXcwQkNRRVdFR2h1WVc1blpXeHZRSEJvY0M1dVpYUXcKZ1o4d0RRWUpLb1pJaHZjTkFRRUJCUUFEZ1kwQU1JR0pBb0dCQU10ZW5vK1FLMXVsWDQvV0RBVkJZZm9UUFJUegplNFNaTHdnYWVsNGp3V1R5dGorOGM1bk5sbHJGRUxENldqSnpmamFvSU1oQ0Y0dzRJMmJrV1I2L1BUcXJ2bnYrCmlpaUl0SGZLdkpnWXFJb2JVaGtpS21XYTJ3TDNtZ3F2TlJJcVRyVEM0aldadUNreFEva3NxTDlPL0Y2emsrYVIKUzFkK0tiUGFxQ1I1UncrbEFnTUJBQUdqZ2Vrd2dlWXdIUVlEVlIwT0JCWUVGTnQrUUhLOVhEV0Y3Q2twZ1JMbwpZbWhxdHo5OU1JRzJCZ05WSFNNRWdhNHdnYXVBRk50K1FISzlYRFdGN0NrcGdSTG9ZbWhxdHo5OW9ZR0hwSUdFCk1JR0JNUXN3Q1FZRFZRUUdFd0pDVWpFYU1CZ0dBMVVFQ0JNUlVtbHZJRWR5WVc1a1pTQmtieUJUZFd3eEZUQVQKQmdOVkJBY1RERkJ2Y25SdklFRnNaV2R5WlRFZU1Cd0dBMVVFQXhNVlNHVnVjbWx4ZFdVZ1pHOGdUaTRnUVc1bgpaV3h2TVI4d0hRWUpLb1pJaHZjTkFRa0JGaEJvYm1GdVoyVnNiMEJ3YUhBdWJtVjBnZ2tBcnNWV3pISTNVS0l3CkRBWURWUjBUQkFVd0F3RUIvekFOQmdrcWhraUc5dzBCQVFVRkFBT0JnUUNQMUdVblN0QzBUQnFuZ3IzS3grelMKVVc4S3V0S08wT1JjNVI4YVYveDlMbGFKcnpQeVFKZ2lQcHU1aFhvZ0xTS1JJSHhRUzNYMitZMFZ2SXBXNzJMVwpQVktQaFlsTnRPM29LbmZvSkdLaW4wZUVoWFJaTWpmRVcva3puWStaWm1OaWZWMnI4cytLaE5BcUk0UGJDbHZuCjR2aDh4Ri85K2VWRWoraE0rME9mbEE9PQotLS0tLUVORCBDRVJUSUZJQ0FURS0tLS0tCg=='] as $encoded) {
    $cert = openssl_x509_parse(base64_decode($encoded));
    if (!$cert) { exit(2); }
    $times[] = [$cert['validFrom_time_t'], $cert['validTo_time_t']];
}
echo json_encode(['sodium'=>extension_loaded('sodium'), 'enchant'=>extension_loaded('enchant'), 'times'=>$times]);
'@ | Set-Content -Path $probe -Encoding ascii
foreach ($v in $case.variants) {
    $zip=Join-Path $root $v.name
    $hash=(Get-FileHash $zip).Hash.ToLowerInvariant()
    if ($hash -ne $v.sha256) { throw "Unexpected runtime $zip" }
    Write-Host "Verified $($v.name) $hash"
    $dir=Join-Path $root "$($v.arch)-$($v.ts)"
    [IO.Compression.ZipFile]::ExtractToDirectory($zip,$dir)
    foreach ($k in $v.dlls.Keys) {
        if ((Get-FileHash (Join-Path $dir $k)).Hash -ne $v.dlls[$k]) { throw "Mismatched $k" }
    }
    Install-Provider "$dir/lib/enchant/libenchant2_hunspell.dll" $v.dlls['lib/enchant/libenchant2_hunspell.dll']
    if ($env:CASE -in @('8.5', '8.6', 'master')) {
        $options=@('-n','-d',"extension_dir=$dir/ext",'-d','extension=php_openssl.dll')
        $without=& "$dir/php.exe" @options $probe
        if ($LASTEXITCODE) { throw "Isolated OpenSSL check failed $without" }
        $with=& "$dir/php.exe" @options -d extension=php_sodium.dll -d extension=php_enchant.dll $probe
        if ($LASTEXITCODE) { throw "Combined OpenSSL check failed $with" }
        Write-Host "OpenSSL comparison $($v.name) $without $with"
        $a=$without|ConvertFrom-Json
        $b=$with|ConvertFrom-Json
        if ($a.sodium -or $a.enchant -or !$b.sodium -or !$b.enchant -or (($a.times | ConvertTo-Json -Compress) -ne ($b.times | ConvertTo-Json -Compress))) { throw 'OpenSSL timestamps changed with extensions' }
    }
    $data=& "$dir/php.exe" -n -d "extension_dir=$dir/ext" -d extension=php_sodium.dll -d extension=php_enchant.dll ./check.php $v.arch $v.ts $case.version
    if ($LASTEXITCODE) { throw "PHP failed: $data" }
    $result=$data | ConvertFrom-Json
    if ($result.iterations -ne 32 -or $result.enchant -ne '2.8.22' -or $result.sodium -ne '1.0.23') { throw "Incomplete test: $data" }
    Write-Host "PASS $data"
}
