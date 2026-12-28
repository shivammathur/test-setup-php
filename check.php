<?php
declare(strict_types=1);
function ensure(bool $pass, string $label): void {
    if (!$pass) { throw new RuntimeException($label); }
}
ensure(extension_loaded('sodium') && extension_loaded('enchant'), 'extension loading');
ensure(SODIUM_LIBRARY_VERSION === '1.0.23', 'libsodium '.SODIUM_LIBRARY_VERSION);
ensure(LIBENCHANT_VERSION === '2.8.22', 'libenchant '.LIBENCHANT_VERSION);
ensure((PHP_INT_SIZE === 8 ? 'x64' : 'x86') === $argv[1], 'architecture');
ensure((PHP_ZTS ? 'ts' : 'nts') === $argv[2], 'thread safety');
ensure(str_starts_with(PHP_VERSION, $argv[3].'.'), 'PHP version');
foreach (['', 'test', random_bytes(1024), random_bytes(65537)] as $message) {
    $key = sodium_crypto_secretbox_keygen();
    $nonce = random_bytes(SODIUM_CRYPTO_SECRETBOX_NONCEBYTES);
    $box = sodium_crypto_secretbox($message, $nonce, $key);
    ensure(sodium_crypto_secretbox_open($box, $nonce, $key) === $message, 'secretbox');
    $box[0] = $box[0] ^ "\1";
    ensure(sodium_crypto_secretbox_open($box, $nonce, $key) === false, 'tamper check');
    $pair = sodium_crypto_sign_keypair();
    $sig = sodium_crypto_sign_detached($message, sodium_crypto_sign_secretkey($pair));
    $pk = sodium_crypto_sign_publickey($pair);
    ensure(sodium_crypto_sign_verify_detached($sig, $message, $pk), 'signature');
    ensure(!sodium_crypto_sign_verify_detached($sig, $message.'x', $pk), 'wrong message');
    $state = sodium_crypto_generichash_init();
    sodium_crypto_generichash_update($state, $message);
    ensure(hash_equals(sodium_crypto_generichash($message), sodium_crypto_generichash_final($state)), 'hash');
}
for ($i = 0; $i < 32; $i++) {
    $a = enchant_broker_init();
    $b = enchant_broker_init();
    ensure($a && $b && enchant_broker_dict_exists($a, 'en_US') && enchant_broker_dict_exists($b,'en_US'), 'Hunspell dictionary');
    unset($b);
    $d = enchant_broker_request_dict($a, 'en_US');
    ensure($d && enchant_dict_check($d, 'hello') && !enchant_dict_check($d, 'hellp'), 'spelling');
    ensure(in_array('hello', enchant_dict_suggest($d, 'hellp'), true), 'suggestion');
    ensure(!enchant_dict_check($d, 'winlibstest'), 'session isolation');
    enchant_dict_add_to_session($d, 'winlibstest');
    ensure(enchant_dict_check($d, 'winlibstest'), 'add to session');
    unset($d, $a);
}
echo json_encode(['php'=>PHP_VERSION,'arch'=>$argv[1],'ts'=>$argv[2],'sodium'=>SODIUM_LIBRARY_VERSION,'enchant'=>LIBENCHANT_VERSION,'iterations'=>32], JSON_THROW_ON_ERROR), PHP_EOL;
