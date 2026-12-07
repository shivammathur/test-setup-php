<?php
foreach (['json', 'mbstring', 'curl'] as $extension) {
    if (!extension_loaded($extension)) {
        fwrite(STDERR, "Missing $extension\n");
        exit(1);
    }
    printf("%s %s enabled\n", $extension, phpversion($extension));
}
