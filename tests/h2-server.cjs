const http2 = require('node:http2');
const fs = require('node:fs');
const s = http2.createServer();
s.on('stream', stream => {
  stream.respond({ ':status': 200 });
  stream.end('winlibs-http2');
});
s.listen(0, '127.0.0.1', () => fs.writeFileSync(process.argv[2], String(s.address().port)));
