#!/usr/bin/env node
import { resolve } from 'node:path';
import { hostname } from 'node:os';
import { loadConfig, addProject, removeProject, rotateToken } from '../src/config.js';
import { createBridgeServer, pairingUrl, lanAddresses, VERSION } from '../src/server.js';

const HELP = `ShotBridge ${VERSION} — send annotated iPhone screenshots straight to Claude Code

Usage:
  shotbridge add [dir] [--name N] [--dispatch]   Register a project (default: current folder)
  shotbridge remove [dir|id]                     Unregister a project
  shotbridge projects                            List registered projects
  shotbridge serve [--port N]                    Run the bridge the iPhone connects to (shows pairing QR)
  shotbridge pair                                Show the pairing QR code again
  shotbridge rotate-token                        Unpair every phone (new token)
  shotbridge mcp                                 MCP server for Claude Code (stdio)
  shotbridge hook                                Claude Code hook: announce new screenshots

Connect Claude Code (run inside your project):
  claude mcp add shotbridge -- shotbridge mcp
`;

function flag(args, name) {
  const i = args.indexOf(name);
  if (i === -1) return undefined;
  const v = args[i + 1];
  args.splice(i, v && !v.startsWith('--') ? 2 : 1);
  return v && !v.startsWith('--') ? v : true;
}

async function showQr(cfg) {
  const url = pairingUrl(cfg);
  const { default: qrcode } = await import('qrcode-terminal');
  console.log('\nScan with the ShotBridge app (Settings → Pair with computer):\n');
  qrcode.generate(url, { small: true });
  console.log(`Addresses: ${lanAddresses().join(', ') || 'none found'}  port ${cfg.port}`);
  console.log(`Manual pairing token: ${cfg.token}\n`);
}

async function main() {
  const args = process.argv.slice(2);
  const cmd = args.shift();

  switch (cmd) {
    case 'add': {
      const name = flag(args, '--name');
      const dispatch = flag(args, '--dispatch') ? true : flag(args, '--no-dispatch') ? false : undefined;
      const dir = resolve(args[0] || process.cwd());
      const p = addProject(loadConfig(), dir, { name: typeof name === 'string' ? name : undefined, dispatch });
      console.log(`Registered "${p.name}" (${p.id}) → ${p.path}${p.dispatch ? '  [auto-run on]' : ''}`);
      console.log(`\nNext, in that folder:  claude mcp add shotbridge -- shotbridge mcp`);
      return;
    }
    case 'remove': {
      const ok = removeProject(loadConfig(), args[0] || process.cwd());
      console.log(ok ? 'Removed.' : 'No such project.');
      return;
    }
    case 'projects': {
      const cfg = loadConfig();
      if (!cfg.projects.length) console.log('No projects yet. Run: shotbridge add <dir>');
      for (const p of cfg.projects) console.log(`${p.id}  ${p.name}  ${p.path}${p.dispatch ? '  [auto-run]' : ''}`);
      return;
    }
    case 'serve': {
      const port = flag(args, '--port');
      const cfg = loadConfig();
      if (port) cfg.port = Number(port);
      if (!cfg.projects.length) console.log('Tip: no projects registered yet — run "shotbridge add <dir>" in another terminal.');
      const server = createBridgeServer(() => ({ ...loadConfig(), port: cfg.port }));
      server.listen(cfg.port, '0.0.0.0', async () => {
        console.log(`ShotBridge listening on ${hostname()}:${cfg.port}`);
        await showQr(cfg);
      });
      const stop = () => server.close(() => process.exit(0));
      process.on('SIGINT', stop);
      process.on('SIGTERM', stop);
      return;
    }
    case 'pair':
      await showQr(loadConfig());
      return;
    case 'rotate-token': {
      rotateToken(loadConfig());
      console.log('New token created. Restart "shotbridge serve" and pair your phone again.');
      return;
    }
    case 'mcp': {
      const { runMcp } = await import('../src/mcp.js');
      await runMcp();
      return;
    }
    case 'hook': {
      const { runHook } = await import('../src/hook.js');
      await runHook();
      return;
    }
    case undefined:
    case '-h':
    case '--help':
    case 'help':
      console.log(HELP);
      return;
    case '-v':
    case '--version':
      console.log(VERSION);
      return;
    default:
      console.error(`Unknown command "${cmd}".\n`);
      console.log(HELP);
      process.exitCode = 1;
  }
}

main().catch((err) => {
  console.error(err.stack || err);
  process.exit(1);
});
