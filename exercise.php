<?php
foreach (array('mbstring', 'dio', 'inotify', 'ssh2', 'mailparse') as $extension) {
    if (!extension_loaded($extension)) {
        fwrite(STDERR, "Missing $extension\n");
        exit(1);
    }
}
if (!function_exists('ssh2_connect')) exit(2);
$msg = mailparse_msg_create();
if (!mailparse_msg_parse($msg, "Subject: PHP\n\nTest\n")) exit(3);
if (!mailparse_msg_get_structure($msg)) exit(4);
mailparse_msg_free($msg);
$path = tempnam(sys_get_temp_dir(), 'check-');
$watch = inotify_init();
if (!$watch || !inotify_add_watch($watch, $path, IN_MODIFY)) exit(5);
stream_set_blocking($watch, false);
$fp = dio_open($path, 2);
if (!$fp || dio_write($fp, 'test') !== 4) exit(6);
dio_close($fp);
$events = inotify_read($watch);
fclose($watch);
$contents = file_get_contents($path);
unlink($path);
if ($contents !== 'test' || !$events || !($events[0]['mask'] & IN_MODIFY)) exit(7);
echo "Extensions passed\n";
