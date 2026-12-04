// stdio MCP server that Claude Code launches inside a project.
// It reads the project's ShotBridge inbox and returns the screenshots as images.
import { readFileSync } from 'node:fs';
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { z } from 'zod';
import { loadConfig, resolveProjectForDir } from './config.js';
import { listCaptures, readMeta, updateMeta, imagePath, renderBrief } from './store.js';
import { VERSION } from './server.js';

function mime(file) {
  return file.endsWith('.png') ? 'image/png' : 'image/jpeg';
}

function line(m) {
  const regions = m.annotations.length ? `${m.annotations.length} region(s)` : 'no regions';
  const prompt = m.prompt ? ` — "${m.prompt.replace(/\s+/g, ' ').slice(0, 100)}"` : '';
  return `${m.id} [${m.status}] ${regions}${m.hasDrawing ? ' + drawing' : ''}${prompt}`;
}

export function buildMcpServer({ projectDir = process.env.SHOTBRIDGE_PROJECT || process.cwd() } = {}) {
  const project = () => resolveProjectForDir(loadConfig(), projectDir);
  const server = new McpServer({ name: 'shotbridge', version: VERSION });

  server.registerTool(
    'list_screenshots',
    {
      title: 'List iPhone screenshots',
      description:
        'List annotated screenshots the user sent from their iPhone with ShotBridge for this project, newest first. ' +
        'Use when the user mentions a screenshot, "what I sent", "on my phone", or marked-up UI feedback.',
      inputSchema: { status: z.enum(['new', 'seen', 'working', 'done', 'failed', 'all']).optional().describe('Filter; default "all"') },
      annotations: { readOnlyHint: true },
    },
    async ({ status }) => {
      const p = project();
      const items = listCaptures(p.path, { status: status || 'all' }).slice(0, 30);
      const text = items.length
        ? `Screenshots for ${p.name} (${p.path}):\n` + items.map(line).join('\n')
        : `No screenshots${status && status !== 'all' ? ` with status "${status}"` : ''} for ${p.name} yet. ` +
          `The user sends them from the ShotBridge iPhone app${p.unregistered ? `; this folder is not registered yet — run: shotbridge add "${p.path}"` : ''}.`;
      return { content: [{ type: 'text', text }] };
    },
  );

  server.registerTool(
    'get_screenshot',
    {
      title: 'Open an iPhone screenshot',
      description:
        'Get one annotated screenshot with the user\'s request, the numbered regions they marked (with coordinates and notes) and the image itself. ' +
        'Defaults to the newest unhandled one. After you have acted on it, call resolve_screenshot.',
      inputSchema: {
        id: z.string().optional().describe('Capture id from list_screenshots; omit for the newest new one'),
        include_original: z.boolean().optional().describe('Also return the unmarked screenshot (default false)'),
      },
    },
    async ({ id, include_original }) => {
      const p = project();
      let meta;
      if (id) meta = readMeta(p.path, id);
      else meta = listCaptures(p.path, { status: 'new' })[0] || listCaptures(p.path)[0];
      if (!meta) {
        return { isError: true, content: [{ type: 'text', text: id ? `No screenshot with id ${id}.` : 'No screenshots yet.' }] };
      }
      if (meta.status === 'new') updateMeta(p.path, meta.id, (m) => (m.status = 'seen'));

      const content = [{ type: 'text', text: renderBrief(meta, `.shotbridge/inbox/${meta.id}`) }];
      const annotated = imagePath(p.path, meta, 'annotated');
      content.push({ type: 'image', data: readFileSync(annotated).toString('base64'), mimeType: mime(annotated) });
      const original = imagePath(p.path, meta, 'original');
      if (include_original && original) {
        content.push({ type: 'text', text: 'Original screenshot without markup:' });
        content.push({ type: 'image', data: readFileSync(original).toString('base64'), mimeType: mime(original) });
      }
      return { content };
    },
  );

  server.registerTool(
    'resolve_screenshot',
    {
      title: 'Mark screenshot handled',
      description: 'Mark a screenshot as done and leave a short summary of what changed. The summary is shown to the user on their iPhone.',
      inputSchema: {
        id: z.string().describe('Capture id'),
        summary: z.string().max(4000).describe('One or two sentences on what you changed'),
      },
    },
    async ({ id, summary }) => {
      const p = project();
      const meta = updateMeta(p.path, id, (m) => {
        m.status = 'done';
        m.resolution = { summary, at: new Date().toISOString(), by: 'mcp' };
      });
      if (!meta) return { isError: true, content: [{ type: 'text', text: `No screenshot with id ${id}.` }] };
      return { content: [{ type: 'text', text: `Marked ${id} done.` }] };
    },
  );

  server.registerPrompt(
    'latest',
    {
      title: 'Work on the latest iPhone screenshot',
      description: 'Open the newest annotated screenshot and implement what it asks for',
    },
    () => ({
      messages: [
        {
          role: 'user',
          content: {
            type: 'text',
            text:
              'Call get_screenshot from the shotbridge server to open my newest annotated iPhone screenshot. ' +
              'Find the code that renders that screen, make the change I asked for in the request and the numbered regions, ' +
              'then call resolve_screenshot with a short summary.',
          },
        },
      ],
    }),
  );

  return server;
}

export async function runMcp() {
  const server = buildMcpServer();
  await server.connect(new StdioServerTransport());
}
