import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { WebSocket, WebSocketServer } from 'ws';
import { isBroodWarRequest, serveBroodWar } from './broodwar.js';
import { createDirectory, sendError, TICK_RATE } from './lobby.js';

const MAX_REQUEST_BODY = 4096;
const MAX_SOCKETS = 1024;
const ROOM_PATH = /^\/ws\/([a-f0-9-]{36}|[a-z]{4})$/i;

function json(response, status, body) {
  response.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': 'no-store',
  });
  response.end(JSON.stringify(body));
}

function object(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

async function readBody(request) {
  const chunks = [];
  let length = 0;
  for await (const chunk of request.iterator({ destroyOnReturn: false })) {
    length += chunk.length;
    if (length > MAX_REQUEST_BODY) {
      request.resume();
      return { status: 413, error: 'body_too_large' };
    }
    chunks.push(chunk);
  }
  try {
    const value = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (object(value)) return { value };
  } catch {
    // Both malformed JSON and non-object JSON use the same response.
  }
  return { status: 400, error: 'invalid_json' };
}

function requestUrl(url) {
  try {
    return new URL(url, 'http://localhost');
  } catch {
    return null;
  }
}

function rejectUpgrade(socket, status) {
  socket.end(`HTTP/1.1 ${status}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
}

export function createLobbyServer({
  now = Date.now,
  graceMs = 60_000,
  heartbeatMs = 15_000,
  joinTimeoutMs = 5_000,
  mpqDir = process.env.BW_MPQ_DIR,
} = {}) {
  const directory = createDirectory({ now, graceMs });
  const sockets = new WebSocketServer({ noServer: true, maxPayload: 16_384, perMessageDeflate: false });
  const server = createServer({ requestTimeout: 10_000, headersTimeout: 5_000 }, async (request, response) => {
    // Check the original target before URL parsing normalizes dot segments.
    const rawPath = request.url?.split('?', 1)[0] ?? '';
    if (isBroodWarRequest(rawPath)) return serveBroodWar(request, response, rawPath, mpqDir);
    const url = requestUrl(request.url);
    if (!url) return json(response, 400, { error: 'invalid_url' });
    if (request.method === 'GET' && url.pathname === '/health') {
      return json(response, 200, { status: 'ok', tickRate: TICK_RATE });
    }
    if (request.method === 'GET' && url.pathname === '/api/lobbies') {
      const code = url.searchParams.get('code');
      if (code !== null && !/^[a-z]{4}$/i.test(code)) return json(response, 400, { error: 'invalid_code' });
      return json(response, 200, { rooms: directory.list(code) });
    }
    if (request.method === 'POST' && url.pathname === '/api/lobbies') {
      try {
        const body = await readBody(request);
        if (body.error) return json(response, body.status, { error: body.error });
        const result = directory.create(body.value);
        if (result.error) return json(response, result.error === 'directory_full' ? 503 : 400, result);
        return json(response, 201, result);
      } catch {
        if (!response.destroyed && !response.headersSent) return json(response, 400, { error: 'invalid_body' });
        return;
      }
    }
    return json(response, 404, { error: 'not_found' });
  });

  server.on('upgrade', (request, socket, head) => {
    const route = ROOM_PATH.exec(requestUrl(request.url)?.pathname);
    const room = route && directory.find(route[1]);
    if (!room) return rejectUpgrade(socket, '404 Not Found');
    if (sockets.clients.size >= MAX_SOCKETS) return rejectUpgrade(socket, '503 Service Unavailable');
    sockets.handleUpgrade(request, socket, head, peer => sockets.emit('connection', peer, room));
  });

  const awaitingPong = new WeakSet();
  sockets.on('connection', (socket, room) => {
    let player;
    const handshake = setTimeout(() => socket.close(1008, 'Join timed out'), joinTimeoutMs);
    socket.on('error', () => socket.terminate());
    socket.on('pong', () => awaitingPong.delete(socket));
    socket.on('close', () => {
      clearTimeout(handshake);
      directory.disconnect(socket, room, player);
    });
    socket.on('message', (data, binary) => {
      if (socket.readyState !== WebSocket.OPEN) return;
      if (binary) {
        sendError(socket, 'text_required');
        return;
      }
      let message;
      try {
        message = JSON.parse(data.toString('utf8'));
      } catch {
        sendError(socket, 'invalid_json');
        return;
      }
      if (!object(message) || typeof message.type !== 'string') {
        sendError(socket, 'invalid_message');
        return;
      }
      if (!player) {
        if (message.type !== 'C2S_JOIN') {
          sendError(socket, 'join_required');
          return;
        }
        player = directory.join(socket, room, message);
        if (player) clearTimeout(handshake);
        return;
      }
      directory.handle(socket, room, player, message);
    });
  });

  const tickTimer = setInterval(() => directory.tick(), 1000 / TICK_RATE);
  const heartbeat = setInterval(() => {
    for (const socket of sockets.clients) {
      if (socket.readyState !== WebSocket.OPEN) continue;
      if (awaitingPong.has(socket)) socket.terminate();
      else {
        awaitingPong.add(socket);
        socket.ping();
      }
    }
  }, heartbeatMs);
  tickTimer.unref();
  heartbeat.unref();

  let closing;
  function close() {
    if (closing) return closing;
    clearInterval(tickTimer);
    clearInterval(heartbeat);
    for (const socket of sockets.clients) socket.terminate();
    closing = Promise.all([
      new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve())),
      new Promise((resolve, reject) => sockets.close(error => error ? reject(error) : resolve())),
    ]);
    return closing;
  }

  return { server, close };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { server, close } = createLobbyServer();
  const host = process.env.HOST ?? '0.0.0.0';
  const port = Number(process.env.PORT ?? 8080);
  server.listen(port, host, () => console.log(`Wargame lobby server listening on ${host}:${server.address().port}`));
  for (const signal of ['SIGINT', 'SIGTERM']) {
    process.once(signal, () => close().catch(error => {
      console.error(error);
      process.exitCode = 1;
    }));
  }
}
