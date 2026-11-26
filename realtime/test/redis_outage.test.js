'use strict';
// A lost Redis connection must not take the relay down. These tests use a small
// stand-in for Redis that can be switched off and on, so that they also run
// where there is no Redis (CI's relay job).
const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const net = require('node:net');
const jwt = require('jsonwebtoken');
const { io: connect } = require('socket.io-client');
const { createRealtime } = require('../src/server');

const SECRET = 's'.repeat(40);
const ROOM = '11111111-1111-1111-1111-111111111111';
const PASSWORD = 'not-a-real-password';

// Just enough of the Redis protocol for the relay and its Socket.io adapter.
function fakeRedis() {
  const open = new Map(); // socket -> { patterns, resp3 }
  const bulk = (s) => `$${Buffer.byteLength(s)}\r\n${s}\r\n`;
  let server, port = 0;

  // Reads whole RESP arrays of bulk strings and returns what is left over.
  function parse(text, run) {
    for (;;) {
      const lines = text.split('\r\n');
      if (lines.length < 2 || lines[0][0] !== '*') return text;
      const n = Number(lines[0].slice(1));
      if (lines.length < 2 * n + 2) return text;
      const args = [];
      for (let i = 0; i < n; i++) args.push(lines[2 * i + 2]);
      text = lines.slice(2 * n + 1).join('\r\n');
      run(args);
    }
  }

  function onConnection(sock) {
    const state = { patterns: new Set(), resp3: false, subs: 0 };
    open.set(sock, state);
    sock.on('close', () => open.delete(sock));
    sock.on('error', () => {});
    const push = (items) => `${state.resp3 ? '>' : '*'}${items.length}\r\n` +
      items.map((v) => (typeof v === 'number' ? `:${v}\r\n` : bulk(v))).join('');
    const run = ([name, ...rest]) => {
      const cmd = name.toUpperCase();
      if (cmd === 'HELLO') { state.resp3 = rest[0] === '3'; return sock.write(`%1\r\n${bulk('proto')}:3\r\n`); }
      if (cmd === 'INCR') return sock.write(':1\r\n');
      if (cmd === 'EXPIRE') return sock.write(':1\r\n');
      if (cmd === 'PUBLISH') { fake.publishes++; return fake.holdPublishes || sock.write(':1\r\n'); }
      if (cmd === 'PING') return sock.write('+PONG\r\n');
      if (cmd === 'QUIT') return sock.end('+OK\r\n');
      if (/^P?(UN)?SUBSCRIBE$/.test(cmd)) {
        for (const ch of rest) {
          if (cmd === 'PSUBSCRIBE') state.patterns.add(ch);
          state.subs += cmd.includes('UN') ? -1 : 1;
          sock.write(push([cmd.toLowerCase(), ch, Math.max(0, state.subs)]));
        }
        return true;
      }
      return sock.write('+OK\r\n'); // AUTH, CLIENT SETINFO and the like
    };
    let buffer = '';
    sock.on('data', (d) => { buffer = parse(buffer + d.toString('latin1'), run); });
  }

  const fake = {
    publishes: 0,
    holdPublishes: false, // leaves a PUBLISH unanswered: it is then in flight when the connection drops
    get url() { return `redis://:${PASSWORD}@127.0.0.1:${port}`; },
    async start() {
      if (server && server.listening) return;
      server = net.createServer(onConnection);
      await new Promise((resolve) => server.listen(port, '127.0.0.1', resolve));
      port = server.address().port;
    },
    async stop() {
      if (!server.listening) return;
      const closed = new Promise((resolve) => server.close(resolve));
      for (const s of open.keys()) s.destroy();
      await closed;
    },
    subscribed(pattern) { return [...open.values()].some((s) => s.patterns.has(pattern)); },
    publish(channel, message) {
      for (const [sock, s] of open) {
        if (!s.patterns.has('sig:*')) continue;
        sock.write(`${s.resp3 ? '>' : '*'}4\r\n${bulk('pmessage')}${bulk('sig:*')}${bulk(channel)}${bulk(message)}`);
      }
    },
  };
  return fake;
}

const until = async (what, cond, ms = 5000) => {
  const end = Date.now() + ms;
  while (!cond()) {
    if (Date.now() > end) throw new Error(`timeout waiting for ${what}`);
    await new Promise((r) => setTimeout(r, 20));
  }
};
const within = (what, promise, ms = 2000) => Promise.race([
  promise,
  new Promise((_, rej) => setTimeout(() => rej(new Error(`timeout: ${what}`)), ms).unref()),
]);

async function relay(t) {
  const redis = fakeRedis();
  await redis.start();
  const api = http.createServer((req, res) => res.writeHead(204).end()); // every access check passes
  await new Promise((resolve) => api.listen(0, resolve));
  const logs = [];
  for (const level of ['log', 'warn', 'error']) t.mock.method(console, level, (...a) => { logs.push(a.join(' ')); });
  const rt = await createRealtime({ apiBase: `http://127.0.0.1:${api.address().port}`, jwtSecret: SECRET, redisUrl: redis.url });
  const clients = [];
  let closed = false;
  const close = async () => { if (!closed) { closed = true; await rt.close(); } };
  t.after(async () => {
    clients.forEach((c) => c.close());
    await redis.start().catch(() => {}); // lets a relay that cannot close offline finish
    await close();
    await redis.stop();
    api.close();
  });
  const client = async () => {
    const token = jwt.sign({ typ: 'access' }, SECRET,
      { algorithm: 'HS256', issuer: 'connectme', audience: 'connectme-api', subject: 'alice', expiresIn: 60 });
    const s = connect(`http://127.0.0.1:${rt.port}`, { auth: { token }, transports: ['websocket'], reconnection: false });
    clients.push(s);
    await within('connect', new Promise((res, rej) => { s.on('connect', res); s.on('connect_error', rej); }));
    return s;
  };
  return { redis, rt, logs, client, close };
}

test('the relay survives losing Redis, refuses work meanwhile and picks it up again', async (t) => {
  const h = await relay(t);
  const a = await h.client();
  const watch = () => within('watch ack', new Promise((res) => a.emit('watch', { kind: 'live', id: ROOM }, res)));
  const signalled = () => within('signal', new Promise((res) => a.once('signal', res)));
  assert.deepEqual(await watch(), { ok: true });

  await h.redis.stop();
  await new Promise((r) => setTimeout(r, 400)); // several reconnect attempts fail

  const health = await fetch(`http://127.0.0.1:${h.rt.port}/healthz`);
  assert.equal(health.status, 200, 'the process is still serving');
  assert.deepEqual(await watch(), { ok: false, error: 'rate_limited' },
    'with the shared budgets out of reach the answer is an immediate "no"');

  await h.redis.start();
  await until('all three connections to return', () => h.logs.filter((l) => /restored/.test(l)).length === 3);
  await until('the signal subscription to return', () => h.redis.subscribed('sig:*'));
  const got = signalled();
  h.redis.publish(`sig:live:${ROOM}`, '1');
  assert.deepEqual(await got, { topic: `live:${ROOM}` }, 'signals flow again');
  assert.deepEqual(await watch(), { ok: true });

  const text = h.logs.join('\n');
  assert.equal(h.logs.filter((l) => /redis .*lost/i.test(l)).length, 3, 'one line per connection, not one per retry:\n' + text);
  assert.equal(h.logs.filter((l) => /redis .*restored/i.test(l)).length, 3, text);
  assert.ok(!text.includes(PASSWORD) && !text.includes('127.0.0.1'), 'the log never names the Redis address or password:\n' + text);
});

test('a fan-out in flight when the connection drops does not end the relay', async (t) => {
  const h = await relay(t);
  const a = await h.client();
  const emit = (event, payload) => within(`${event} ack`, new Promise((res) => a.emit(event, payload, res)));
  assert.deepEqual(await emit('join_match', { match_id: ROOM }), { ok: true });

  h.redis.holdPublishes = true;
  const before = h.redis.publishes;
  assert.deepEqual(await emit('typing', { match_id: ROOM, is_typing: true }), { ok: true });
  await until('the fan-out to reach Redis', () => h.redis.publishes > before);
  await h.redis.stop();
  await new Promise((r) => setTimeout(r, 200));

  const health = await fetch(`http://127.0.0.1:${h.rt.port}/healthz`);
  assert.equal(health.status, 200);
});

test('the relay can still shut down while Redis is unreachable', async (t) => {
  const h = await relay(t);
  await h.redis.stop();
  await new Promise((r) => setTimeout(r, 200));
  await within('close', h.close());
  await new Promise((r) => setTimeout(r, 100)); // nothing left behind may fail afterwards
});
