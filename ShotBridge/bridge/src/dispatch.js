// Optional: start a headless Claude Code run on a fresh capture.
// Only for projects where the user turned dispatch on (`shotbridge add --dispatch`).
import { spawn } from 'node:child_process';
import { createWriteStream } from 'node:fs';
import { join } from 'node:path';
import { inboxDir, updateMeta } from './store.js';

export function dispatchPrompt(meta) {
  const dir = `.shotbridge/inbox/${meta.id}`;
  return [
    `An annotated iPhone screenshot was just sent from ShotBridge.`,
    `Read the brief at ${dir}/brief.md, then look at ${dir}/${meta.image.files.annotated}` +
      (meta.image.files.original ? ` (and ${dir}/${meta.image.files.original} for the unmarked screen)` : '') + '.',
    `Find the code in this project that renders that screen and make the requested change.`,
    `Numbered boxes on the image match the numbered regions in the brief.`,
    `When finished, reply with a short summary of what you changed (it is shown on the phone).`,
  ].join('\n');
}

/**
 * Spawn `claude -p` in the project directory. Resolves immediately; status is
 * written to capture.json as the run progresses so the phone can poll it.
 */
export function dispatch(project, meta, { log = () => {} } = {}) {
  const bin = process.env.SHOTBRIDGE_CLAUDE_BIN || 'claude';
  const permissionMode = project.permissionMode || 'acceptEdits';
  const args = ['-p', dispatchPrompt(meta), '--permission-mode', permissionMode, '--output-format', 'text'];
  const logFile = join(inboxDir(project.path), meta.id, 'claude.log');
  const out = createWriteStream(logFile);
  let summary = '';

  updateMeta(project.path, meta.id, (m) => {
    m.status = 'working';
    m.dispatch = { requested: true, state: 'running', startedAt: new Date().toISOString() };
  });

  let child;
  try {
    child = spawn(bin, args, { cwd: project.path, stdio: ['ignore', 'pipe', 'pipe'], env: process.env });
  } catch (err) {
    finish(1, String(err));
    return;
  }
  child.stdout.on('data', (d) => {
    out.write(d);
    summary += d.toString();
  });
  child.stderr.on('data', (d) => out.write(d));
  child.on('error', (err) => finish(1, `Could not start "${bin}": ${err.message}`));
  child.on('close', (code) => finish(code ?? 1));

  let finished = false;
  function finish(code, error) {
    if (finished) return;
    finished = true;
    out.end();
    updateMeta(project.path, meta.id, (m) => {
      m.dispatch.state = code === 0 ? 'succeeded' : 'failed';
      m.dispatch.finishedAt = new Date().toISOString();
      m.dispatch.exitCode = code;
      if (code === 0) {
        m.status = 'done';
        m.resolution = { summary: summary.trim().slice(-4000), at: m.dispatch.finishedAt, by: 'dispatch' };
      } else {
        m.status = 'failed';
        m.resolution = { summary: (error || `claude exited with code ${code}; see claude.log`).slice(0, 4000), at: m.dispatch.finishedAt, by: 'dispatch' };
      }
    });
    log(`[dispatch] ${meta.id} ${code === 0 ? 'finished' : 'failed'} (exit ${code})`);
  }
}
