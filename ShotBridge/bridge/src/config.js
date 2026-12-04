// Persistent bridge configuration: pairing token, port and registered projects.
import { randomBytes, createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync, existsSync, renameSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve, basename, sep } from 'node:path';

export const DEFAULT_PORT = 7337;

export function bridgeHome() {
  return process.env.SHOTBRIDGE_HOME || join(homedir(), '.shotbridge');
}

function configPath() {
  return join(bridgeHome(), 'config.json');
}

export function projectIdFor(path) {
  return createHash('sha256').update(resolve(path)).digest('hex').slice(0, 10);
}

export function loadConfig() {
  const file = configPath();
  let cfg = {};
  if (existsSync(file)) {
    cfg = JSON.parse(readFileSync(file, 'utf8'));
  }
  let changed = false;
  if (!cfg.token) {
    cfg.token = randomBytes(24).toString('base64url');
    changed = true;
  }
  if (!cfg.port) {
    cfg.port = DEFAULT_PORT;
    changed = true;
  }
  if (!Array.isArray(cfg.projects)) {
    cfg.projects = [];
    changed = true;
  }
  if (changed) saveConfig(cfg);
  return cfg;
}

export function saveConfig(cfg) {
  mkdirSync(bridgeHome(), { recursive: true, mode: 0o700 });
  const file = configPath();
  const tmp = `${file}.tmp`;
  writeFileSync(tmp, JSON.stringify(cfg, null, 2) + '\n', { mode: 0o600 });
  renameSync(tmp, file);
}

export function addProject(cfg, path, { name, dispatch } = {}) {
  const abs = resolve(path);
  const id = projectIdFor(abs);
  const existing = cfg.projects.find((p) => p.id === id);
  if (existing) {
    if (name) existing.name = name;
    if (dispatch !== undefined) existing.dispatch = dispatch;
    saveConfig(cfg);
    return existing;
  }
  const project = { id, name: name || basename(abs), path: abs, dispatch: dispatch ?? false };
  cfg.projects.push(project);
  saveConfig(cfg);
  return project;
}

export function removeProject(cfg, idOrPath) {
  const abs = resolve(idOrPath);
  const before = cfg.projects.length;
  cfg.projects = cfg.projects.filter((p) => p.id !== idOrPath && p.path !== abs);
  saveConfig(cfg);
  return before !== cfg.projects.length;
}

export function rotateToken(cfg) {
  cfg.token = randomBytes(24).toString('base64url');
  saveConfig(cfg);
  return cfg.token;
}

/**
 * Find the registered project that contains `dir` (longest path wins).
 * Falls back to treating `dir` itself as an unregistered project.
 */
export function resolveProjectForDir(cfg, dir) {
  const abs = resolve(dir);
  const matches = cfg.projects
    .filter((p) => abs === p.path || abs.startsWith(p.path + sep))
    .sort((a, b) => b.path.length - a.path.length);
  if (matches.length) return matches[0];
  return { id: projectIdFor(abs), name: basename(abs), path: abs, dispatch: false, unregistered: true };
}
