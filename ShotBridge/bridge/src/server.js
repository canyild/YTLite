// LAN HTTP server the iPhone app talks to, advertised over Bonjour.
import { createServer } from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import { hostname, networkInterfaces } from 'node:os';
import { Bonjour } from 'bonjour-service';
import { saveCapture, readMeta, listCaptures, pendingCount, ValidationError } from './store.js';
import { dispatch } from './dispatch.js';

export const SERVICE_TYPE = 'shotbridge'; // advertised as _shotbridge._tcp
export const VERSION = '0.1.0';
const MAX_BODY = 60 * 1024 * 1024;

export function lanAddresses() {
  const out = [];
  for (const list of Object.values(networkInterfaces())) {
    for (const a of list || []) {
      if (a.family === 'IPv4' && !a.internal) out.push(a.address);
    }
  }
  return out;
}

export function pairingUrl(cfg, { hosts = lanAddresses(), name = hostname() } = {}) {
  const q = new URLSearchParams({ h: hosts.join(','), p: String(cfg.port), t: cfg.token, n: name });
  return `shotbridge://pair?${q.toString()}`;
}

function authorized(req, token) {
  const header = req.headers.authorization || '';
  const m = /^Bearer (.+)$/.exec(header);
  if (!m) return false;
  const a = Buffer.from(m[1]);
  const b = Buffer.from(token);
  return a.length === b.length && timingSafeEqual(a, b);
}

function send(res, code, body) {
  const data = JSON.stringify(body);
  res.writeHead(code, { 'content-type': 'application/json; charset=utf-8', 'content-length': Buffer.byteLength(data) });
  res.end(data);
}

function readJson(req) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > MAX_BODY) {
        reject(Object.assign(new Error('payload too large'), { status: 413 }));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on('end', () => {
      try {
        resolve(JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}'));
      } catch {
        reject(Object.assign(new Error('invalid JSON'), { status: 400 }));
      }
    });
    req.on('error', reject);
  });
}

function publicProject(p) {
  return { id: p.id, name: p.name, dispatch: Boolean(p.dispatch), pending: pendingCount(p.path) };
}

function publicCapture(m) {
  return {
    id: m.id,
    projectId: m.projectId,
    createdAt: m.createdAt,
    status: m.status,
    title: m.title,
    prompt: m.prompt,
    dispatch: m.dispatch,
    resolution: m.resolution,
  };
}

/**
 * @param {() => object} getConfig returns the live config (re-read so `shotbridge add` takes effect without restart)
 */
export function createBridgeServer(getConfig, { log = console.log, advertise = true } = {}) {
  const server = createServer(async (req, res) => {
    const url = new URL(req.url, 'http://localhost');
    const parts = url.pathname.split('/').filter(Boolean);
    const cfg = getConfig();
    try {
      if (req.method === 'GET' && url.pathname === '/v1/health') {
        return send(res, 200, { name: 'ShotBridge', version: VERSION, host: hostname() });
      }
      if (!authorized(req, cfg.token)) return send(res, 401, { error: 'unauthorized: pair this phone again' });

      if (req.method === 'GET' && url.pathname === '/v1/projects') {
        return send(res, 200, { host: hostname(), projects: cfg.projects.map(publicProject) });
      }

      if (req.method === 'POST' && url.pathname === '/v1/captures') {
        const body = await readJson(req);
        const project = cfg.projects.find((p) => p.id === body.projectId);
        if (!project) return send(res, 404, { error: 'unknown project' });
        const meta = saveCapture(project, body);
        log(`[capture] ${project.name} ← ${meta.id} (${meta.annotations.length} region(s))${meta.prompt ? `: ${meta.prompt.slice(0, 80)}` : ''}`);
        let dispatched = false;
        let note;
        if (body.dispatch) {
          if (project.dispatch) {
            dispatch(project, meta, { log });
            dispatched = true;
          } else {
            note = `Auto-run is off for this project. Enable it on the computer with: shotbridge add "${project.path}" --dispatch`;
          }
        }
        return send(res, 201, { id: meta.id, status: dispatched ? 'working' : meta.status, dispatched, note });
      }

      // GET /v1/projects/:pid/captures and /v1/projects/:pid/captures/:id
      if (req.method === 'GET' && parts[0] === 'v1' && parts[1] === 'projects' && parts[3] === 'captures') {
        const project = cfg.projects.find((p) => p.id === parts[2]);
        if (!project) return send(res, 404, { error: 'unknown project' });
        if (parts.length === 4) {
          const items = listCaptures(project.path).slice(0, 50).map(publicCapture);
          return send(res, 200, { captures: items });
        }
        if (parts.length === 5) {
          const meta = readMeta(project.path, parts[4]);
          if (!meta) return send(res, 404, { error: 'unknown capture' });
          return send(res, 200, publicCapture(meta));
        }
      }
      return send(res, 404, { error: 'not found' });
    } catch (err) {
      if (err instanceof ValidationError) return send(res, 400, { error: err.message });
      if (err.status) return send(res, err.status, { error: err.message });
      log(`[error] ${err.stack || err}`);
      return send(res, 500, { error: 'internal error' });
    }
  });

  let bonjour;
  server.on('listening', () => {
    if (!advertise) return;
    try {
      bonjour = new Bonjour();
      bonjour.publish({ name: `ShotBridge on ${hostname()}`, type: SERVICE_TYPE, port: server.address().port, txt: { v: VERSION } });
    } catch (err) {
      log(`[bonjour] could not advertise (${err.message}); the phone can still pair by QR code`);
    }
  });
  server.on('close', () => {
    if (bonjour) bonjour.unpublishAll(() => bonjour.destroy());
  });
  return server;
}
