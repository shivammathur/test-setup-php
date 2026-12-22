<?php

use PHPUnit\Framework\TestCase;

final class RuntimeTest extends TestCase
{
    public function testExtensions(): void
    {
        self::assertSame('42', bcadd('20', '22'));
        self::assertSame(1, mb_strlen('あ', 'UTF-8'));
        self::assertSame(1, imagesx(imagecreatetruecolor(1, 1)));
        $image = new Imagick();
        $image->newImage(1, 1, 'white');
        self::assertSame(1, $image->getImageWidth());
    }
}
