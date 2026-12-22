<?php

use Phinx\Seed\AbstractSeed;

final class SetupSeed extends AbstractSeed
{
    public function run(): void
    {
        $this->execute('CREATE TABLE runtime (version VARCHAR(32) NOT NULL)');
        $this->table('runtime')->insert([['version' => PHP_VERSION]])->saveData();
    }
}
