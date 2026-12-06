<?php
use PHPUnit\Framework\TestCase;

final class AnnotationTest extends TestCase
{
    public function testWarning(): void
    {
        trigger_error('comparison warning from PHPUnit', E_USER_WARNING);
        self::assertTrue(true);
    }
}
