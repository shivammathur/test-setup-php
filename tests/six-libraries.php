<?php
declare(strict_types=1);
function check(bool $ok, string $name): void {
    if (!$ok) { throw new RuntimeException($name); }
}
$curl = curl_init('http://127.0.0.1:' . $argv[1] . '/');
curl_setopt_array($curl, [CURLOPT_HTTP_VERSION => CURL_HTTP_VERSION_2_PRIOR_KNOWLEDGE, CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 10, CURLOPT_NOPROXY => '*']);
check(curl_exec($curl) === 'winlibs-http2' && curl_getinfo($curl, CURLINFO_HTTP_VERSION) === CURL_HTTP_VERSION_2_0, 'curl HTTP/2 negotiation');
check(iconv('UTF-8','UTF-16LE',"Aé") === "A\0\xe9\0",'iconv conversion');
$xml=new DOMDocument();
check($xml->loadXML("<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><v>caf\xe9</v>") && $xml->documentElement->textContent === 'café','XML encoding');
$xsl=new DOMDocument();
$xsl->loadXML('<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform"><xsl:output method="text"/><xsl:template match="/"><xsl:value-of select="v"/></xsl:template></xsl:stylesheet>');
$t=new XSLTProcessor(); $t->importStylesheet($xsl);
check($t->transformToXML($xml)==='café','XSLT conversion');
$tmp=tempnam(sys_get_temp_dir(),'xpm');
file_put_contents($tmp,"/* XPM */\nstatic char *pic[] = {\n\"2 1 2 1\",\n\"a c #FF0000\",\n\"b c #0000FF\",\n\"ab\"\n};\n");
$im=imagecreatefromxpm($tmp);
check($im !== false && imagesx($im)===2 && imagecolorsforindex($im,imagecolorat($im,0,0))['red']===255,'GD XPM reader');
unlink($tmp);
$tmp=tempnam(sys_get_temp_dir(),'zip');
$z=new ZipArchive();
$data=str_repeat("staging ZIP\n",256);
check($z->open($tmp,ZipArchive::OVERWRITE)===true && $z->addFromString('sample',$data) && $z->setCompressionName('sample',ZipArchive::CM_ZSTD) && $z->close(),'ZIP zstd write');
check($z->open($tmp)===true && $z->statName('sample')['comp_method']===ZipArchive::CM_ZSTD && $z->getFromName('sample')===$data,'ZIP zstd read');
$z->close(); unlink($tmp);
echo "HTTP/2, iconv, XML, XSLT, GD XPM and ZIP zstd passed\n";
