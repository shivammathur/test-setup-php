const http = require('node:http');
const fs = require('node:fs');
const attempts = new Map();
const server = http.createServer((request, response) => {
  const url = request.url;
  const attempt = (attempts.get(url) || 0) + 1;
  attempts.set(url, attempt);
  const time = Number(process.hrtime.bigint() / 1000000n);
  fs.appendFileSync('requests.log', JSON.stringify({url, attempt, time}) + '\n');
  if (url === '/down' || attempt === 1) {
    response.writeHead(503);
    response.end('Unavailable');
  } else if (attempt === 2) {
    response.writeHead(200, {'Content-Type': 'application/json', 'Content-Length': 100});
    response.write('partial');
    setTimeout(() => request.socket.resetAndDestroy(), 100);
  } else if (url === '/releases') {
    response.writeHead(200, {'Content-Type': 'application/json'});
    response.end('{"cli":"2.1.0","probe":{"php":"1.2.3"}}');
  } else {
    response.writeHead(200, {'Content-Type': 'text/plain'});
    response.end('complete');
  }
});
server.listen(0, '127.0.0.1', () => fs.writeFileSync('port.txt', String(server.address().port)));
