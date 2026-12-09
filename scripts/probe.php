<?php
function check($ok, $message) {
    if (!$ok) { throw new RuntimeException($message); }
}
$ext = $argv[1];
$version = $argv[2];
check(extension_loaded($ext), "$ext did not load");
check(phpversion($ext) === $version, 'Unexpected extension version');
if ($ext === 'amqp') {
    $connection = new AMQPConnection();
    check($connection->getHost() === 'localhost', 'AMQP constructor failed');
} else {
    $conf = new RdKafka\Conf();
    $conf->set('security.protocol', 'ssl');
    $conf->set('log_level', '0');
    $producer = new RdKafka\Producer($conf);
    $error = new RdKafka\KafkaErrorException('test', -1, 'detail', true, false, true);
    check($error->getErrorString() === 'detail' && $error->isFatal() && !$error->isRetriable(), 'Exception methods failed');
    $partition = new RdKafka\TopicPartition('test', 0, 42);
    check($partition->getOffset() === 42, 'TopicPartition failed');
    if (class_exists('RdKafka\ConsumerGroupMetadata')) {
        $metadata = new RdKafka\ConsumerGroupMetadata('test', 1, 'member', 'instance');
        try {
            $metadata->getGroupId();
            throw new RuntimeException('Expected unavailable metadata getters');
        } catch (RdKafka\Exception $e) {
            check(strpos($e->getMessage(), 'requires librdkafka >= 2.8.0') !== false, $e->getMessage());
        }
    }
}
echo json_encode(['php' => PHP_VERSION, 'extension' => $ext, 'version' => phpversion($ext), 'ts' => PHP_ZTS, 'bits' => PHP_INT_SIZE * 8]), "\n";
