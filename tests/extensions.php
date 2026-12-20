<?php
// Keep the runtime probes compatible with the oldest supported Windows PHP.
foreach (array_slice($argv, 1) as $group) {
    foreach (explode(',', $group) as $spec) {
        $spec = trim($spec);
        if ($spec === '') continue;
        $disabled = $spec[0] === ':';
        $parts = explode('=', ltrim($spec, ':'), 2);
        $name = $parts[0];
        if (!extension_loaded($name) && extension_loaded('Zend ' . $name)) $name = 'Zend ' . $name;
        if (extension_loaded($name) === $disabled) {
            throw new Exception('Unexpected module state for ' . $spec . ' in ' . php_ini_loaded_file());
        }
        if (!$disabled && isset($parts[1]) && strpos(phpversion($name) . '.', $parts[1] . '.') !== 0) {
            throw new Exception('Expected ' . $spec . ', found ' . phpversion($name));
        }
        echo $spec, ' OK', PHP_EOL;
    }
}
