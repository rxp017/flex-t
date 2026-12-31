import test from 'node:test';
import assert from 'node:assert/strict';
import { encode } from 'gpt-tokenizer';
import {
  countTextTokens,
  computeConversationLedger,
  estimateImageInputTokens,
  estimateVideoGenTokens,
} from '../src/tokenizer.mjs';
import { parseChatGptConversation } from '../src/parsers/chatgpt_parser.mjs';
import { parseClaudeConversation } from '../src/parsers/claude_parser.mjs';
import {
  normalizeGeminiConversation,
  normalizeGeminiModelAndEffort,
  parseBatchExecuteEnvelope,
  parseGeminiListResponse,
  parseGeminiRpcConversation,
} from '../src/parsers/gemini_parser.mjs';
import { runPool } from '../src/sync_pool.mjs';

test('exact o200k_base BPE tokenization & calibrated Claude/Gemini accuracy', () => {
  const prose =
    'Flex T. tracks lifetime AI tokens across Antigravity, Codex, Claude Code, ChatGPT, Claude, and Gemini with high precision.';
  const code = `export async function computeTokens(input: string[]): Promise<number> {
  return input.reduce((acc, s) => acc + s.length, 0);
}`;
  const exactProse = encode(prose).length;
  const exactCode = encode(code).length;

  assert.equal(countTextTokens(prose, 'chatgpt_web'), exactProse);
  assert.equal(countTextTokens(code, 'chatgpt_web'), exactCode);
  assert.equal(countTextTokens(prose, 'claude_web'), Math.round(exactProse * 1.05));
  assert.equal(countTextTokens(code, 'claude_web'), Math.round(exactCode * 1.03));
  assert.equal(countTextTokens(prose, 'gemini_web'), Math.round(exactProse * 1.02));
  assert.equal(estimateImageInputTokens({ width: 1024, height: 1024 }, 'chatgpt_web'), 85 + 170 * 4);
  assert.equal(estimateVideoGenTokens({ durationSec: 8 }), 2320);
});

test('ChatGPT parser handles branching history, o3 reasoning duration, DALL-E images, Python code & sandbox files', () => {
  const mockConv = {
    conversation_id: 'gpt-conv-1',
    title: 'Landing page & hero render',
    create_time: 1797000000,
    update_time: 1797000500,
    default_model_slug: 'gpt-4o',
    mapping: {
      root: { id: 'root', parent: null, children: ['u1'], message: null },
      u1: {
        id: 'u1',
        parent: 'root',
        children: ['a1_thought', 'a1_regen'],
        message: {
          author: { role: 'user' },
          create_time: 1797000010,
          content: { content_type: 'text', parts: ['Generate a hero image and Python CSV report.'] },
          metadata: {
            attachments: [{ name: 'metrics.csv', mimeType: 'text/csv', size: 4200 }],
          },
        },
      },
      a1_thought: {
        id: 'a1_thought',
        parent: 'u1',
        children: ['a1_code'],
        message: {
          author: { role: 'assistant' },
          create_time: 1797000020,
          content: { content_type: 'thoughts', thoughts: [{ summary: 'Planning chart & render' }] },
          metadata: { model_slug: 'o3', finished_duration_sec: 12 },
        },
      },
      a1_code: {
        id: 'a1_code',
        parent: 'a1_thought',
        children: ['t1_py'],
        message: {
          author: { role: 'assistant' },
          recipient: 'python',
          create_time: 1797000025,
          content: { content_type: 'code', text: 'import pandas as pd\nprint("done")' },
          metadata: { model_slug: 'o3' },
        },
      },
      t1_py: {
        id: 't1_py',
        parent: 'a1_code',
        children: ['t1_dalle'],
        message: {
          author: { role: 'tool', name: 'python' },
          create_time: 1797000028,
          content: { content_type: 'execution_output', text: 'Saved sandbox:/mnt/data/report.xlsx' },
          metadata: {},
        },
      },
      t1_dalle: {
        id: 't1_dalle',
        parent: 't1_py',
        children: ['a1_final'],
        message: {
          author: { role: 'tool', name: 'dalle.text2im' },
          create_time: 1797000035,
          content: {
            content_type: 'multimodal_text',
            parts: [{ content_type: 'image_asset_pointer', width: 1024, height: 1024 }],
          },
          metadata: {},
        },
      },
      a1_final: {
        id: 'a1_final',
        parent: 't1_dalle',
        children: ['u2'],
        message: {
          author: { role: 'assistant' },
          create_time: 1797000040,
          content: {
            content_type: 'text',
            parts: ['Here is your image and [report](sandbox:/mnt/data/report.xlsx):\n```python\nprint(42)\n```'],
          },
          metadata: { model_slug: 'o3' },
        },
      },
      // Regenerated side-branch directly off u1 (must NOT pollute u2 cache_read!)
      a1_regen: {
        id: 'a1_regen',
        parent: 'u1',
        children: [],
        message: {
          author: { role: 'assistant' },
          create_time: 1797000045,
          content: { content_type: 'text', parts: ['Alternative brief reply.'] },
          metadata: { model_slug: 'gpt-4o' },
        },
      },
      u2: {
        id: 'u2',
        parent: 'a1_final',
        children: ['a2'],
        message: {
          author: { role: 'user' },
          create_time: 1797000200,
          content: { content_type: 'text', parts: ['Summarize the results in two bullets.'] },
          metadata: {},
        },
      },
      a2: {
        id: 'a2',
        parent: 'u2',
        children: [],
        message: {
          author: { role: 'assistant' },
          create_time: 1797000215,
          content: { content_type: 'text', parts: ['- Bullet one\n- Bullet two'] },
          metadata: { model_slug: 'gpt-4o' },
        },
      },
    },
  };

  const raw = parseChatGptConversation(mockConv, { key: 'alex@example.com', email: 'alex@example.com' });
  const ledger = computeConversationLedger('chatgpt_web', raw);

  assert.equal(ledger.conv_id, 'gpt-conv-1');
  assert.equal(ledger.turns.length, 3); // a1_final, a2, and side-branch a1_regen
  // Turn 0 (a1_final): o3 12s thinking (>= 12*85 = 1020), DALL-E image (1536), sandbox file, Python code
  assert.ok(ledger.turns[0].thinking >= 1020);
  assert.ok(ledger.turns[0].output >= 1020 + 1536 + 512);
  assert.equal(ledger.turns[0].cache_read, 0);
  // Turn 1 (a2): re-reads Turn 0 context in cache_read > 0
  assert.ok(ledger.turns[1].cache_read > 0);
  // Side-branch Turn 2 (a1_regen): branches from root (before a1_final), so cache_read === 0!
  assert.equal(ledger.turns[2].cache_read, 0);

  assert.equal(ledger.tool_counts['Images generated'], 1);
  assert.equal(ledger.tool_counts['Files generated'] >= 1, true);
  assert.equal(ledger.tool_counts['Code blocks generated'], 2); // 1 python + 1 markdown fence
  assert.equal(ledger.tool_counts['Files & images uploaded'], 1);
  // Privacy guarantee: no raw text field exists in ledger JSON
  const serialized = JSON.stringify(ledger);
  assert.equal(serialized.includes('Generate a hero image'), false);
});

test('Claude parser handles Extended Thinking, Artifacts without double-counting, attachments & cache_read', () => {
  const mockClaude = {
    uuid: 'claude-conv-1',
    name: 'Interactive chart artifact',
    model: 'claude-3-7-sonnet-20250219',
    created_at: '2026-12-20T10:00:00Z',
    updated_at: '2026-12-20T10:05:00Z',
    chat_messages: [
      {
        uuid: 'h1',
        index: 0,
        sender: 'human',
        created_at: '2026-12-20T10:00:00Z',
        text: 'Build a React SVG chart from this CSV.',
        attachments: [{ file_name: 'sales.csv', file_size: 80, extracted_content: 'month,rev\nJan,100\nFeb,200' }],
      },
      {
        uuid: 'a1',
        index: 1,
        sender: 'assistant',
        parent_message_uuid: 'h1',
        created_at: '2026-12-20T10:01:00Z',
        content: [
          { type: 'thinking', thinking: 'Let me design a clean responsive bar chart component.' },
          {
            type: 'tool_use',
            name: 'artifacts',
            input: {
              type: 'application/vnd.ant.react',
              title: 'SalesChart.jsx',
              content: 'export default function SalesChart() { return <svg width="400" height="200" />; }',
            },
          },
          { type: 'text', text: 'I created the interactive SalesChart artifact for you.' },
        ],
      },
      {
        uuid: 'h2',
        index: 2,
        sender: 'human',
        parent_message_uuid: 'a1',
        created_at: '2026-12-20T10:04:00Z',
        text: 'Add hover tooltips.',
      },
      {
        uuid: 'a2',
        index: 3,
        sender: 'assistant',
        parent_message_uuid: 'h2',
        created_at: '2026-12-20T10:05:00Z',
        content: [{ type: 'text', text: 'Added interactive tooltips on hover.' }],
      },
    ],
  };

  const raw = parseClaudeConversation(mockClaude, { key: 'alex@example.com', email: 'alex@example.com' });
  const ledger = computeConversationLedger('claude_web', raw);

  assert.equal(ledger.turns.length, 2);
  assert.ok(ledger.turns[0].thinking > 0);
  assert.ok(ledger.turns[0].output > ledger.turns[0].thinking);
  assert.equal(ledger.turns[0].cache_read, 0);
  assert.ok(ledger.turns[1].cache_read > 0);
  assert.equal(ledger.tool_counts['Files generated'], 1);
  assert.equal(ledger.tool_counts['Code blocks generated'], 1);
  assert.equal(ledger.tool_counts['Files & images uploaded'], 1);
  assert.equal(JSON.stringify(ledger).includes('SalesChart'), false);
});

test('Gemini normalizer counts thinking, Imagen images, Veo videos, code & files', () => {
  const raw = normalizeGeminiConversation(
    {
      convId: 'gem-1',
      title: 'Veo trailer & Imagen poster',
      model: '2.5 Pro',
      updatedAt: 1797100000,
      turns: [
        {
          userText: 'Create an 8-second Veo clip and poster image with code snippet.',
          assistantText: 'Here is your trailer and poster!\n```js\nconsole.log("veo");\n```',
          thinkingText: 'Composing shot lighting and camera motion.',
          codeBlocks: ['console.log("veo");'],
          generatedImages: [{ width: 1024, height: 1024 }],
          generatedVideos: [{ durationSec: 8 }],
          generatedFiles: [{ name: 'Storyboard Canvas', sizeBytes: 4096 }],
        },
      ],
    },
    { key: 'alex@example.com', email: 'alex@example.com' },
  );
  const ledger = computeConversationLedger('gemini_web', raw);

  assert.equal(ledger.turns.length, 1);
  assert.equal(ledger.turns[0].model, 'Gemini 2.5 Pro');
  assert.ok(ledger.turns[0].thinking > 0);
  // Output includes Imagen (1290) + Veo 8s (2320) + Canvas file (683) + text + thinking
  assert.ok(ledger.turns[0].output > 1290 + 2320 + 500);
  assert.equal(ledger.tool_counts['Images generated'], 1);
  assert.equal(ledger.tool_counts['Videos generated'], 1);
  assert.equal(ledger.tool_counts['Files generated'], 1);
  assert.ok(ledger.tool_counts['Code blocks generated'] >= 1);
});

test('Gemini batchexecute RPC parser handles MaZiqc pagination, hNvQHb turns/timestamps & glued model names', () => {
  const maZiqcInner = [
    null,
    'CURSOR_PAGE_2_TOKEN',
    [
      ['c_abc12345', 'Deploy Flutter App', null, null, null, [1797100100, 0]],
      ['c_def67890', 'Debug Web Extension', null, null, null, [1797100900, 0]],
    ],
  ];
  const rawListText = `)]}'\n\n123\n${JSON.stringify([['wrb.fr', 'MaZiqc', JSON.stringify(maZiqcInner), null, null, null, 'generic']])}`;
  const decodedList = parseBatchExecuteEnvelope(rawListText, 'MaZiqc');
  const { conversations, nextCursor } = parseGeminiListResponse(decodedList);
  assert.equal(nextCursor, 'CURSOR_PAGE_2_TOKEN');
  assert.equal(conversations.length, 2);
  assert.equal(conversations[0].id, 'abc12345');
  assert.equal(conversations[0].updatedAt, 1797100100);
  assert.equal(conversations[1].title, 'Debug Web Extension');

  // hNvQHb returns turns newest-first; parser sorts them chronologically and extracts media/code/thinking
  const turn2 = [
    ['c_abc12345', 'r_turn2'],
    null,
    [['Generate a poster and video clip.']],
    [
      [
        'rc_cand2',
        ['Done! Here is your code:\n```ts\nexport const ok = true;\n```'],
        'https://lh3.googleusercontent.com/rd-gg/generated-poster-1',
        'https://storage.googleapis.com/veo-demo/clip.mp4',
        'Gemini NeonHigh',
      ],
    ],
    [1797100500, 0],
  ];
  const turn1 = [
    ['c_abc12345', 'r_turn1'],
    null,
    [['Analyze this screenshot'], ['image/png']],
    [
      [
        'rc_cand1',
        ['Looks like a clean Liquid Glass dashboard.'],
      ],
    ],
    [1797100100, 0],
  ];
  const rawConvText = `)]}'\n\n456\n${JSON.stringify([['wrb.fr', 'hNvQHb', JSON.stringify([[turn2, turn1]]), null, null, null, 'generic']])}`;
  const decodedConv = parseBatchExecuteEnvelope(rawConvText, 'hNvQHb');
  const raw = parseGeminiRpcConversation(
    decodedConv,
    { id: 'abc12345', title: 'Deploy Flutter App', updatedAt: 1797100500 },
    { key: 'alex@example.com', email: 'alex@example.com' },
  );
  const ledger = computeConversationLedger('gemini_web', raw);

  assert.equal(ledger.turns.length, 2);
  assert.equal(ledger.turns[0].ts, 1797100100);
  assert.equal(ledger.turns[1].ts, 1797100500);
  assert.equal(ledger.turns[1].model, 'Gemini Neon');
  assert.equal(ledger.turns[1].effort, 'High');
  assert.ok(ledger.turns[1].cache_read > 0);
  assert.equal(ledger.tool_counts['Images generated'], 1);
  assert.equal(ledger.tool_counts['Videos generated'], 1);
  assert.equal(ledger.tool_counts['Files & images uploaded'], 1);
  assert.equal(ledger.tool_counts['Code blocks generated'], 1);
  assert.equal(JSON.stringify(ledger).includes('Liquid Glass dashboard'), false);

  assert.deepEqual(normalizeGeminiModelAndEffort('Gemini NeonHigh'), { model: 'Gemini Neon', effort: 'High' });
  assert.deepEqual(normalizeGeminiModelAndEffort('Geminihelium'), { model: 'Gemini Helium', effort: null });
  assert.deepEqual(normalizeGeminiModelAndEffort('Gemini 4 Neon'), { model: 'Gemini Neon', effort: null });
});

test('sync_pool runPool processes items concurrently up to concurrency limit and honors cancellation', async () => {
  const items = Array.from({ length: 18 }, (_, i) => i);
  let active = 0;
  let peak = 0;
  const done = [];
  await runPool(items, 6, async (item) => {
    active++;
    peak = Math.max(peak, active);
    await new Promise((r) => setTimeout(r, 8));
    done.push(item);
    active--;
  });
  assert.equal(done.length, 18);
  assert.ok(peak >= 2 && peak <= 6, `Expected bounded concurrency <= 6, got ${peak}`);

  const stopped = [];
  await runPool(
    items,
    4,
    async (item) => {
      stopped.push(item);
    },
    () => stopped.length >= 3,
  );
  assert.ok(stopped.length < items.length);
});
