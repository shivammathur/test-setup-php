<?php

use PHPUnit\Framework\TestCase;

final class AnswerTest extends TestCase
{
    public function testAnswer(): void
    {
        self::assertSame(42, require __DIR__ . '/api/answer.php');
    }
}
