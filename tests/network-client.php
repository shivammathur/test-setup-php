<?php
declare(strict_types=1);
$r = json_decode($argv[1], true, flags: JSON_THROW_ON_ERROR);
$ch = curl_init($r['url']);
$options = [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 15, CURLOPT_PROXY => '', CURLOPT_ENCODING => ''];
if (isset($r['ca'])) { $options[CURLOPT_CAINFO] = $r['ca']; }
if (isset($r['user'])) { $options[CURLOPT_USERPWD] = $r['user']; }
if (isset($r['ntlm'])) { $options[CURLOPT_HTTPAUTH] = CURLAUTH_NTLM; }
if (isset($r['proxy'])) {
    $options[CURLOPT_PROXY] = $r['proxy'];
    $options[CURLOPT_NOPROXY] = '';
    $options[CURLOPT_PROXYAUTH] = CURLAUTH_NTLM;
    $options[CURLOPT_PROXYUSERPWD] = $r['proxy_user'];
}
if (isset($r['pin'])) { $options[CURLOPT_SSH_HOST_PUBLIC_KEY_SHA256] = $r['pin']; }
if (isset($r['http2'])) { $options[CURLOPT_HTTP_VERSION] = CURL_HTTP_VERSION_2_0; }
$options[CURLOPT_FAILONERROR] = true;
$configured = curl_setopt_array($ch, $options);
$body = $configured ? curl_exec($ch) : false;
echo json_encode(['code' => curl_errno($ch), 'error' => curl_error($ch),
    'body' => base64_encode($body === false ? '' : $body),
    'http_version' => curl_getinfo($ch, CURLINFO_HTTP_VERSION)], JSON_THROW_ON_ERROR);
