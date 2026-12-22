<?php

use Phinx\Migration\AbstractMigration;

final class VerifyRuntime extends AbstractMigration
{
    public function up(): void
    {
        if ($this->fetchRow('SELECT version FROM runtime')['version'] !== PHP_VERSION) {
            throw new RuntimeException('Unexpected PHP version in seed');
        }
        $this->table('runtime')->addIndex(['version'])->update();
    }
}
