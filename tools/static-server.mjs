import { createServer } from 'node:http';
import { readFile, stat } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';

export async function serveDirectory(source) {
  const root = resolve(source);
  const mimeTypes = {
    '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css',
    '.png': 'image/png', '.svg': 'image/svg+xml', '.jpg': 'image/jpeg', '.webp': 'image/webp',
  };
  const server = createServer(async (request, response) => {
    try {
      const path = new URL(request.url, 'http://localhost').pathname;
      let target = resolve(root, '.' + decodeURIComponent(path));
      if (target !== root && !target.startsWith(root + sep)) throw new Error('Outside publication');
      if ((await stat(target)).isDirectory()) {
        if (!path.endsWith('/')) {
          response.writeHead(308, { location: path + '/' }).end();
          return;
        }
        target = resolve(target, 'index.html');
      }
      const data = await readFile(target);
      response.writeHead(200, { 'content-type': mimeTypes[extname(target)] || 'application/octet-stream' });
      response.end(data);
    } catch {
      response.writeHead(404).end();
    }
  });
  await new Promise((fulfill, reject) => server.listen(0, '127.0.0.1', fulfill).once('error', reject));
  const base = new URL('http://127.0.0.1:' + server.address().port + '/');
  return { base, close: () => server.close() };
}
