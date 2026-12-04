import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, existsSync, readFileSync, writeFileSync, chmodSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const home = mkdtempSync(join(tmpdir(), 'sb-home-'));
const projectDir = mkdtempSync(join(tmpdir(), 'sb-proj-'));
process.env.SHOTBRIDGE_HOME = home;

const { loadConfig, addProject } = await import('../src/config.js');
const { createBridgeServer, pairingUrl } = await import('../src/server.js');
const { readMeta } = await import('../src/store.js');
const { hookMessage } = await import('../src/hook.js');
const { buildMcpServer } = await import('../src/mcp.js');
const { Client } = await import('@modelcontextprotocol/sdk/client/index.js');
const { InMemoryTransport } = await import('@modelcontextprotocol/sdk/inMemory.js');

// 1×1 transparent PNG
const PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

let server, base, cfg, project;

before(async () => {
  cfg = loadConfig();
  project = addProject(cfg, projectDir, { name: 'Demo' });
  server = createBridgeServer(() => loadConfig(), { log: () => {}, advertise: false });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(() => server.close());

const auth = () => ({ authorization: `Bearer ${cfg.token}`, 'content-type': 'application/json' });
const post = (body, headers = auth()) => fetch(`${base}/v1/captures`, { method: 'POST', headers, body: JSON.stringify(body) });

test('pairing url carries host, port and token', () => {
  const u = new URL(pairingUrl(cfg, { hosts: ['192.168.1.5'], name: 'mac' }));
  assert.equal(u.protocol, 'shotbridge:');
  assert.equal(u.searchParams.get('h'), '192.168.1.5');
  assert.equal(u.searchParams.get('t'), cfg.token);
});

test('health is open, everything else needs the token', async () => {
  assert.equal((await fetch(`${base}/v1/health`)).status, 200);
  assert.equal((await fetch(`${base}/v1/projects`)).status, 401);
  assert.equal((await fetch(`${base}/v1/projects`, { headers: { authorization: 'Bearer nope' } })).status, 401);
  const r = await fetch(`${base}/v1/projects`, { headers: auth() });
  const body = await r.json();
  assert.equal(body.projects[0].name, 'Demo');
});

test('rejects non-images and unknown projects', async () => {
  assert.equal((await post({ projectId: project.id, image: { annotated: Buffer.from('hello').toString('base64') } })).status, 400);
  assert.equal((await post({ projectId: 'zzz', image: { annotated: PNG } })).status, 404);
});

let captureId;
test('capture lands in the project inbox with a brief', async () => {
  const r = await post({
    projectId: project.id,
    prompt: 'Make the login button bigger',
    image: { annotated: PNG, original: PNG, width: 1179, height: 2556, scale: 3 },
    annotations: [{ index: 1, kind: 'region', rect: { x: 0.1, y: 0.8, w: 0.8, h: 0.06 }, note: 'too small', color: '#FF3B30' }],
    hasDrawing: true,
    device: { model: 'iPhone', system: 'iOS 26.1' },
  });
  assert.equal(r.status, 201);
  const body = await r.json();
  captureId = body.id;
  const dir = join(projectDir, '.shotbridge', 'inbox', captureId);
  assert.ok(existsSync(join(dir, 'annotated.png')));
  assert.ok(existsSync(join(dir, 'original.png')));
  assert.equal(readFileSync(join(projectDir, '.shotbridge', '.gitignore'), 'utf8'), '*\n');
  const brief = readFileSync(join(dir, 'brief.md'), 'utf8');
  assert.match(brief, /Make the login button bigger/);
  assert.match(brief, /pixels: x=118, y=2045, w=943, h=153/);
});

test('hook announces new screenshots', () => {
  assert.match(hookMessage(join(projectDir, 'src')), /1 new annotated iPhone screenshot/);
});

test('MCP tools list, open (with image) and resolve', async () => {
  const mcp = buildMcpServer({ projectDir });
  const [ct, st] = InMemoryTransport.createLinkedPair();
  await mcp.connect(st);
  const client = new Client({ name: 'test', version: '0' });
  await client.connect(ct);

  const tools = (await client.listTools()).tools.map((t) => t.name).sort();
  assert.deepEqual(tools, ['get_screenshot', 'list_screenshots', 'resolve_screenshot']);

  const list = await client.callTool({ name: 'list_screenshots', arguments: {} });
  assert.match(list.content[0].text, new RegExp(captureId));

  const got = await client.callTool({ name: 'get_screenshot', arguments: { include_original: true } });
  assert.equal(got.content.filter((c) => c.type === 'image').length, 2);
  assert.equal(readMeta(projectDir, captureId).status, 'seen');
  assert.equal(hookMessage(projectDir), '');

  await client.callTool({ name: 'resolve_screenshot', arguments: { id: captureId, summary: 'Button is now 56pt tall' } });
  const status = await (await fetch(`${base}/v1/projects/${project.id}/captures/${captureId}`, { headers: auth() })).json();
  assert.equal(status.status, 'done');
  assert.equal(status.resolution.summary, 'Button is now 56pt tall');

  const prompts = await client.listPrompts();
  assert.equal(prompts.prompts[0].name, 'latest');
  await client.close();
});

test('dispatch is refused unless enabled, then runs claude headless', async () => {
  let r = await (await post({ projectId: project.id, dispatch: true, image: { annotated: PNG } })).json();
  assert.equal(r.dispatched, false);
  assert.match(r.note, /--dispatch/);

  const fake = join(home, 'fake-claude');
  writeFileSync(fake, '#!/bin/sh\necho "Changed LoginView.swift"\n');
  chmodSync(fake, 0o755);
  process.env.SHOTBRIDGE_CLAUDE_BIN = fake;
  addProject(loadConfig(), projectDir, { dispatch: true });

  r = await (await post({ projectId: project.id, dispatch: true, prompt: 'fix it', image: { annotated: PNG } })).json();
  assert.equal(r.dispatched, true);
  let meta;
  for (let i = 0; i < 50; i++) {
    meta = readMeta(projectDir, r.id);
    if (meta.dispatch.state !== 'running') break;
    await new Promise((res) => setTimeout(res, 50));
  }
  assert.equal(meta.status, 'done');
  assert.equal(meta.resolution.summary, 'Changed LoginView.swift');
});
