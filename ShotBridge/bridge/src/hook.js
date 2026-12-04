// Claude Code hook (UserPromptSubmit / SessionStart): tells Claude when new
// screenshots arrived, so a running session picks them up without being asked.
import { loadConfig, resolveProjectForDir } from './config.js';
import { listCaptures } from './store.js';

async function readStdin() {
  if (process.stdin.isTTY) return '';
  const chunks = [];
  for await (const c of process.stdin) chunks.push(c);
  return Buffer.concat(chunks).toString('utf8');
}

export function hookMessage(dir) {
  const project = resolveProjectForDir(loadConfig(), dir);
  const fresh = listCaptures(project.path, { status: 'new' });
  if (!fresh.length) return '';
  const list = fresh
    .slice(0, 5)
    .map((m) => `- ${m.id}${m.prompt ? `: "${m.prompt.replace(/\s+/g, ' ').slice(0, 120)}"` : ''} (${m.annotations.length} marked region(s))`)
    .join('\n');
  return (
    `ShotBridge: ${fresh.length} new annotated iPhone screenshot(s) arrived for this project:\n${list}\n` +
    `If the user's message relates to them (or they say "this", "the screenshot", "what I sent"), open one with the ` +
    `shotbridge get_screenshot tool (or read .shotbridge/inbox/<id>/brief.md and the annotated image), and call resolve_screenshot when done.`
  );
}

export async function runHook() {
  let cwd = process.cwd();
  try {
    const input = JSON.parse((await readStdin()) || '{}');
    if (input.cwd) cwd = input.cwd;
  } catch {
    // Not run by Claude Code, or no input: use the current directory.
  }
  const msg = hookMessage(cwd);
  if (msg) process.stdout.write(msg + '\n');
}
