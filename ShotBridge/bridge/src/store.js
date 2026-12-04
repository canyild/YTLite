// On-disk inbox of captures, kept inside each project: <project>/.shotbridge/inbox/<id>/
//   original.png   untouched screenshot
//   annotated.png  screenshot with numbered regions and drawing burned in
//   capture.json   metadata, annotations, status
//   brief.md       human/AI-readable brief that points at the images
import { randomBytes } from 'node:crypto';
import { mkdirSync, writeFileSync, readFileSync, readdirSync, existsSync, renameSync } from 'node:fs';
import { join } from 'node:path';

export const STATUSES = ['new', 'seen', 'working', 'done', 'failed'];

export function inboxDir(projectPath) {
  return join(projectPath, '.shotbridge', 'inbox');
}

function ensureInbox(projectPath) {
  const root = join(projectPath, '.shotbridge');
  mkdirSync(inboxDir(projectPath), { recursive: true });
  // Keep captures out of git without touching the project's own .gitignore.
  const gi = join(root, '.gitignore');
  if (!existsSync(gi)) writeFileSync(gi, '*\n');
}

function newId(now = new Date()) {
  const p = (n) => String(n).padStart(2, '0');
  const stamp = `${now.getFullYear()}${p(now.getMonth() + 1)}${p(now.getDate())}-${p(now.getHours())}${p(now.getMinutes())}${p(now.getSeconds())}`;
  return `${stamp}-${randomBytes(2).toString('hex')}`;
}

const ID_RE = /^[0-9]{8}-[0-9]{6}-[0-9a-f]{4}$/;
export function isValidId(id) {
  return typeof id === 'string' && ID_RE.test(id);
}

function decodeImage(b64, field) {
  if (typeof b64 !== 'string' || b64.length === 0) throw new ValidationError(`${field} is required (base64 PNG or JPEG)`);
  const clean = b64.replace(/^data:image\/[a-z]+;base64,/, '');
  const buf = Buffer.from(clean, 'base64');
  const isPng = buf.length > 8 && buf.readUInt32BE(0) === 0x89504e47;
  const isJpeg = buf.length > 3 && buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff;
  if (!isPng && !isJpeg) throw new ValidationError(`${field} is not a PNG or JPEG image`);
  return { buf, ext: isPng ? 'png' : 'jpg', mime: isPng ? 'image/png' : 'image/jpeg' };
}

export class ValidationError extends Error {}

function clamp01(n) {
  const v = Number(n);
  if (!Number.isFinite(v)) return 0;
  return Math.min(1, Math.max(0, v));
}

function sanitizeAnnotations(list) {
  if (!Array.isArray(list)) return [];
  return list.slice(0, 100).map((a, i) => ({
    index: Number.isInteger(a?.index) ? a.index : i + 1,
    kind: ['region', 'arrow', 'text'].includes(a?.kind) ? a.kind : 'region',
    rect: {
      x: clamp01(a?.rect?.x),
      y: clamp01(a?.rect?.y),
      w: clamp01(a?.rect?.w),
      h: clamp01(a?.rect?.h),
    },
    note: typeof a?.note === 'string' ? a.note.slice(0, 4000) : '',
    color: typeof a?.color === 'string' && /^#[0-9a-fA-F]{6}$/.test(a.color) ? a.color : '#FF3B30',
  }));
}

function str(v, max) {
  return typeof v === 'string' ? v.slice(0, max) : '';
}

/** Validate an incoming payload and write it to the project's inbox. */
export function saveCapture(project, payload) {
  if (!payload || typeof payload !== 'object') throw new ValidationError('body must be a JSON object');
  const annotated = decodeImage(payload.image?.annotated, 'image.annotated');
  const original = payload.image?.original ? decodeImage(payload.image.original, 'image.original') : null;

  ensureInbox(project.path);
  const id = newId();
  const dir = join(inboxDir(project.path), id);
  mkdirSync(dir);

  const files = { annotated: `annotated.${annotated.ext}` };
  writeFileSync(join(dir, files.annotated), annotated.buf);
  if (original) {
    files.original = `original.${original.ext}`;
    writeFileSync(join(dir, files.original), original.buf);
  }

  const meta = {
    id,
    projectId: project.id,
    createdAt: new Date().toISOString(),
    status: 'new',
    prompt: str(payload.prompt, 20000),
    title: str(payload.title, 200),
    image: {
      width: Number(payload.image?.width) || null,
      height: Number(payload.image?.height) || null,
      scale: Number(payload.image?.scale) || null,
      files,
    },
    annotations: sanitizeAnnotations(payload.annotations),
    hasDrawing: Boolean(payload.hasDrawing),
    device: {
      model: str(payload.device?.model, 100),
      system: str(payload.device?.system, 100),
      app: str(payload.device?.app, 200),
    },
    dispatch: { requested: Boolean(payload.dispatch), state: 'none' },
    resolution: null,
  };
  writeMeta(project.path, meta);
  writeFileSync(join(dir, 'brief.md'), renderBrief(meta, `.shotbridge/inbox/${id}`));
  return meta;
}

function metaPath(projectPath, id) {
  return join(inboxDir(projectPath), id, 'capture.json');
}

export function writeMeta(projectPath, meta) {
  const file = metaPath(projectPath, meta.id);
  writeFileSync(`${file}.tmp`, JSON.stringify(meta, null, 2) + '\n');
  renameSync(`${file}.tmp`, file);
}

export function readMeta(projectPath, id) {
  if (!isValidId(id)) return null;
  const file = metaPath(projectPath, id);
  if (!existsSync(file)) return null;
  return JSON.parse(readFileSync(file, 'utf8'));
}

export function updateMeta(projectPath, id, fn) {
  const meta = readMeta(projectPath, id);
  if (!meta) return null;
  fn(meta);
  writeMeta(projectPath, meta);
  return meta;
}

/** All captures for a project, newest first. */
export function listCaptures(projectPath, { status } = {}) {
  const dir = inboxDir(projectPath);
  if (!existsSync(dir)) return [];
  const out = [];
  for (const id of readdirSync(dir)) {
    if (!isValidId(id)) continue;
    try {
      const meta = readMeta(projectPath, id);
      if (meta && (!status || status === 'all' || meta.status === status)) out.push(meta);
    } catch {
      // A half-written capture: skip it.
    }
  }
  return out.sort((a, b) => (a.id < b.id ? 1 : -1));
}

export function pendingCount(projectPath) {
  return listCaptures(projectPath, { status: 'new' }).length;
}

export function imagePath(projectPath, meta, which = 'annotated') {
  const name = meta.image.files[which];
  return name ? join(inboxDir(projectPath), meta.id, name) : null;
}

function pct(n) {
  return `${Math.round(n * 1000) / 10}%`;
}

/** Describe one annotation in words Claude can act on, with pixel coordinates when known. */
export function describeAnnotation(a, width, height) {
  const r = a.rect;
  let where = `x ${pct(r.x)}, y ${pct(r.y)}, size ${pct(r.w)} × ${pct(r.h)} of the screen`;
  if (width && height) {
    const px = (v, s) => Math.round(v * s);
    where += ` (pixels: x=${px(r.x, width)}, y=${px(r.y, height)}, w=${px(r.w, width)}, h=${px(r.h, height)})`;
  }
  const note = a.note ? `: ${a.note}` : ' (no note — the marked area itself is the point)';
  return `[${a.index}] ${a.kind} at ${where}${note}`;
}

export function renderBrief(meta, relDir) {
  const lines = [];
  lines.push(`# Screenshot feedback ${meta.id}`);
  lines.push('');
  if (meta.title) lines.push(`**${meta.title}**`, '');
  lines.push('## Request');
  lines.push(meta.prompt ? meta.prompt : '_No written request: infer it from the marked regions and drawing._');
  lines.push('');
  lines.push('## Marked regions');
  if (meta.annotations.length) {
    lines.push('Each region is drawn as a numbered box on the annotated image.');
    for (const a of meta.annotations) lines.push(`- ${describeAnnotation(a, meta.image.width, meta.image.height)}`);
  } else {
    lines.push('_None._');
  }
  if (meta.hasDrawing) {
    lines.push('', 'The user also drew freehand on the screenshot (circles, arrows, strike-throughs). Read the annotated image for those marks.');
  }
  lines.push('');
  lines.push('## Images');
  lines.push(`- Annotated: \`${relDir}/${meta.image.files.annotated}\``);
  if (meta.image.files.original) lines.push(`- Original (no markup): \`${relDir}/${meta.image.files.original}\``);
  const dev = [meta.device.model, meta.device.system].filter(Boolean).join(', ');
  if (dev || meta.image.width) {
    lines.push('');
    lines.push('## Context');
    if (dev) lines.push(`- Device: ${dev}`);
    if (meta.device.app) lines.push(`- Captured in: ${meta.device.app}`);
    if (meta.image.width) lines.push(`- Screenshot: ${meta.image.width}×${meta.image.height} px @${meta.image.scale || '?'}x`);
  }
  lines.push('');
  return lines.join('\n');
}
