/**
 * Pure normalizer & direct `batchexecute` RPC parser for Gemini Web (`gemini.google.com`).
 *
 * Supports:
 * 1. Direct `MaZiqc` (list chats) and `hNvQHb` (fetch full conversation turns + timestamps)
 *    RPC responses via `parseBatchExecuteEnvelope`, `parseGeminiListResponse`,
 *    and `parseGeminiRpcConversation`.
 * 2. Fallback DOM turn payloads via `normalizeGeminiConversation`.
 * 3. Clean model & reasoning effort separation (fixes glued UI badges like "Gemini NeonHigh"
 *    and "Geminihelium").
 */

const EFFORT_SUFFIX_RE =
  /^(.*?[a-z])\s*(Extra\s*High|XHigh|Minimal|Medium|High|Low)$/i;

/**
 * Strips Google's `)]}'` anti-XSSI prefix and extracts the parsed JSON payload
 * for the requested `wrb.fr` RPC ID (`MaZiqc` or `hNvQHb`).
 */
export function parseBatchExecuteEnvelope(rawText, rpcId) {
  if (typeof rawText !== 'string' || !rawText.trim()) return null;
  const cleaned = rawText.replace(/^\)\]\}'\s*/, '');
  const lines = cleaned.split(/\r?\n/);

  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (!line || !line.startsWith('[')) continue;
    let parsed;
    try {
      parsed = JSON.parse(line);
    } catch {
      continue;
    }
    if (!Array.isArray(parsed)) continue;
    for (const item of parsed) {
      if (
        Array.isArray(item) &&
        item[0] === 'wrb.fr' &&
        (!rpcId || item[1] === rpcId) &&
        typeof item[2] === 'string'
      ) {
        try {
          return JSON.parse(item[2]);
        } catch {
          return null;
        }
      }
    }
  }
  return null;
}

function findEpochTuple(node, depth = 0) {
  if (depth > 5 || !Array.isArray(node)) return 0;
  if (
    node.length >= 2 &&
    typeof node[0] === 'number' &&
    node[0] > 1600000000 &&
    node[0] < 2200000000 &&
    typeof node[1] === 'number'
  ) {
    return node[0];
  }
  for (const child of node) {
    const hit = findEpochTuple(child, depth + 1);
    if (hit > 0) return hit;
  }
  return 0;
}

/**
 * Parses `MaZiqc` RPC inner JSON into `{ conversations: [{ id, rawId, title, updatedAt }], nextCursor }`.
 */
export function parseGeminiListResponse(inner) {
  const conversations = [];
  let nextCursor = null;
  if (!Array.isArray(inner)) return { conversations, nextCursor };

  // Find next pagination cursor string (typically inner[1] or inner[0][1])
  for (let i = 1; i < Math.min(inner.length, 4); i++) {
    if (typeof inner[i] === 'string' && inner[i].length >= 8 && !inner[i].startsWith('c_')) {
      nextCursor = inner[i];
      break;
    }
  }

  const seen = new Set();
  function walkList(arr, depth = 0) {
    if (depth > 5 || !Array.isArray(arr)) return;
    if (
      arr.length >= 2 &&
      typeof arr[0] === 'string' &&
      /^c_[a-zA-Z0-9_-]{6,}$/.test(arr[0])
    ) {
      const rawId = arr[0];
      const id = rawId.slice(2);
      if (!seen.has(id)) {
        seen.add(id);
        const title = typeof arr[1] === 'string' ? arr[1].trim() : '';
        const updatedAt = findEpochTuple(arr, 0);
        conversations.push({
          id,
          rawId,
          title,
          updatedAt,
        });
      }
      return;
    }
    for (const child of arr) {
      if (Array.isArray(child)) walkList(child, depth + 1);
    }
  }

  walkList(inner);
  return { conversations, nextCursor };
}

function extractFencedCodeBlocks(text) {
  if (typeof text !== 'string' || !text.includes('```')) return [];
  const blocks = [];
  const re = /```[^\n]*\n([\s\S]*?)```/g;
  let m;
  while ((m = re.exec(text)) !== null) {
    if (m[1]?.trim()) blocks.push(m[1].trim());
  }
  return blocks;
}

/**
 * Structurally parses a Gemini `hNvQHb` RPC inner payload into a provider-agnostic
 * `rawConv` with exact per-turn timestamps, user text, assistant text, thinking
 * trace, code blocks, Imagen images, Veo videos, and Canvas docs.
 */
export function parseGeminiRpcConversation(inner, meta = {}, account = null) {
  if (!Array.isArray(inner)) return null;
  const rawConvId = String(meta.id || meta.convId || '').replace(/^c_/, '').trim();
  if (!rawConvId) return null;

  const turnEntries = [];
  const seenResponseIds = new Set();

  function walkTurns(node, depth = 0) {
    if (depth > 6 || !Array.isArray(node)) return;
    // Standard turn node starts with [["c_<cid>", "r_<rid>"], ...]
    if (
      Array.isArray(node[0]) &&
      node[0].length >= 2 &&
      typeof node[0][0] === 'string' &&
      node[0][0].startsWith('c_') &&
      typeof node[0][1] === 'string' &&
      node[0][1].startsWith('r_')
    ) {
      const respId = node[0][1];
      if (!seenResponseIds.has(respId)) {
        seenResponseIds.add(respId);
        turnEntries.push(node);
      }
      return;
    }
    for (const child of node) {
      if (Array.isArray(child)) walkTurns(child, depth + 1);
    }
  }

  walkTurns(inner);
  if (turnEntries.length === 0) return null;

  const extractedTurns = [];

  for (let i = 0; i < turnEntries.length; i++) {
    const entry = turnEntries[i];
    const respId = String(entry[0]?.[1] || `turn-${i}`);
    const ts = findEpochTuple(entry, 0);

    // 1. Extract user prompt strings & uploaded attachments from entry[2]
    const userStrings = [];
    const userImages = [];
    const userFiles = [];
    const userBlock = entry[2];
    if (Array.isArray(userBlock)) {
      if (Array.isArray(userBlock[0])) {
        for (const s of userBlock[0]) {
          if (typeof s === 'string' && s.trim()) userStrings.push(s.trim());
        }
      } else if (typeof userBlock[0] === 'string' && userBlock[0].trim()) {
        userStrings.push(userBlock[0].trim());
      }
      // Scan attachment tuples inside userBlock for uploaded images/files
      const scanUploads = (arr, d = 0) => {
        if (d > 5 || !Array.isArray(arr)) return;
        for (const el of arr) {
          if (typeof el === 'string') {
            if (/^image\//i.test(el)) {
              userImages.push({ width: 1024, height: 1024 });
            } else if (/^(application\/pdf|text\/|application\/vnd)/i.test(el)) {
              userFiles.push({ name: el, sizeBytes: 8192 });
            }
          } else if (Array.isArray(el)) {
            scanUploads(el, d + 1);
          }
        }
      };
      if (userBlock.length > 1) scanUploads(userBlock.slice(1));
    }

    // 2. Find active assistant candidate ("rc_...") inside entry[3] or deeper
    let assistantText = '';
    let thinkingText = '';
    const generatedImages = [];
    const generatedVideos = [];
    const generatedFiles = [];
    let detectedModel = '';

    const findCandidate = (arr, d = 0) => {
      if (d > 6 || !Array.isArray(arr)) return null;
      if (typeof arr[0] === 'string' && arr[0].startsWith('rc_')) {
        return arr;
      }
      for (const el of arr) {
        if (Array.isArray(el)) {
          const hit = findCandidate(el, d + 1);
          if (hit) return hit;
        }
      }
      return null;
    };

    const cand = findCandidate(entry[3] || entry);
    if (cand) {
      if (Array.isArray(cand[1])) {
        assistantText = cand[1]
          .filter((s) => typeof s === 'string' && s.trim())
          .join('\n')
          .trim();
      } else if (typeof cand[1] === 'string') {
        assistantText = cand[1].trim();
      }

      // Scan remaining candidate fields for thoughts, generated media, canvas docs & model hints
      const seenImageUrls = new Set();
      const seenVideoUrls = new Set();
      const scanCandidate = (arr, d = 0) => {
        if (d > 7 || !Array.isArray(arr)) return;
        for (let j = 0; j < arr.length; j++) {
          const el = arr[j];
          if (typeof el === 'string') {
            if (
              el.includes('googleusercontent.com') &&
              !el.includes('/a/') &&
              !seenImageUrls.has(el)
            ) {
              seenImageUrls.add(el);
              generatedImages.push({ width: 1024, height: 1024 });
            } else if (
              (el.includes('.mp4') || el.includes('video/mp4') || el.includes('veo')) &&
              /^https?:\/\//.test(el) &&
              !seenVideoUrls.has(el)
            ) {
              seenVideoUrls.add(el);
              generatedVideos.push({ durationSec: 8 });
            } else if (
              !detectedModel &&
              /^gemini[- ]?(2\.5|3|3\.1|3\.8|4|neon|carbon|helium|hydrogen|argon)/i.test(el) &&
              el.length <= 42
            ) {
              detectedModel = el;
            }
          } else if (Array.isArray(el)) {
            // Gemini thoughts block is often nested near the end of candidate as [["thought text..."]]
            if (
              d >= 1 &&
              el.length >= 1 &&
              typeof el[0] === 'string' &&
              el[0].length > 25 &&
              el[0] !== assistantText &&
              !assistantText.includes(el[0].slice(0, 48)) &&
              !el[0].startsWith('http') &&
              !el[0].startsWith('rc_') &&
              !el[0].startsWith('c_') &&
              !el[0].startsWith('r_') &&
              arr[0] !== 'rc_' &&
              j >= 30
            ) {
              thinkingText = thinkingText ? `${thinkingText}\n${el[0]}` : el[0];
            } else {
              scanCandidate(el, d + 1);
            }
          }
        }
      };
      scanCandidate(cand.slice(2));
    }

    const userText = userStrings.join('\n').trim();
    const codeBlocks = extractFencedCodeBlocks(assistantText);

    if (
      userText ||
      assistantText ||
      thinkingText ||
      generatedImages.length > 0 ||
      generatedVideos.length > 0 ||
      generatedFiles.length > 0
    ) {
      extractedTurns.push({
        step: respId,
        ts,
        model: detectedModel || meta.model || 'Gemini 2.5 Pro',
        userText,
        userImages,
        userFiles,
        assistantText,
        thinkingText,
        codeBlocks,
        generatedImages,
        generatedVideos,
        generatedFiles,
      });
    }
  }

  if (extractedTurns.length === 0) return null;

  // Gemini `hNvQHb` returns turns newest-first; sort chronologically by timestamp (or reverse order)
  const hasTimestamps = extractedTurns.some((t) => t.ts > 0);
  if (hasTimestamps) {
    extractedTurns.sort((a, b) => (a.ts || 0) - (b.ts || 0));
  } else {
    extractedTurns.reverse();
  }

  return normalizeGeminiConversation(
    {
      convId: rawConvId,
      title: meta.title || extractedTurns[0]?.userText?.slice(0, 60) || 'Gemini chat',
      model: meta.model || extractedTurns[0]?.model || 'Gemini 2.5 Pro',
      updatedAt:
        Number(meta.updatedAt || 0) ||
        extractedTurns[extractedTurns.length - 1]?.ts ||
        Math.floor(Date.now() / 1000),
      turns: extractedTurns,
    },
    account,
  );
}

/**
 * Normalizes Gemini turn payloads into a provider-agnostic `rawConv` for BPE tokenization.
 */
export function normalizeGeminiConversation(data, account = null) {
  if (!data || typeof data !== 'object') return null;
  const convId = String(data.convId || data.id || '').replace(/^c_/, '').trim();
  if (!convId) return null;

  const rawTurns = Array.isArray(data.turns) ? data.turns : [];
  const nowSec = Math.floor(Date.now() / 1000);
  const baseTs = Number(data.updatedAt || data.lastTs || nowSec);
  const turns = [];

  for (let i = 0; i < rawTurns.length; i++) {
    const t = rawTurns[i] || {};
    const stepId = String(t.step || `turn-${i}`);
    const prevStep = i > 0 ? turns[i - 1]?.step || null : null;
    const ts = Number(t.ts || baseTs - (rawTurns.length - 1 - i) * 30);

    const userText = String(t.userText || '').trim();
    const assistantText = String(t.assistantText || '').trim();
    const thinkingText = String(t.thinkingText || '').trim();

    const codeTexts = Array.isArray(t.codeBlocks)
      ? t.codeBlocks.map((s) => String(s || '')).filter((s) => s.trim().length > 0)
      : [];
    const extraCodeTexts = codeTexts.filter(
      (c) => !assistantText.includes(c.slice(0, 64)),
    );
    const mdFenceMatches = assistantText.match(/```/g);
    const mdFenceCount = mdFenceMatches ? Math.floor(mdFenceMatches.length / 2) : 0;
    const explicitExtraCodeCount = Math.max(0, codeTexts.length - mdFenceCount);

    const genImages = Array.isArray(t.generatedImages) ? t.generatedImages : [];
    const genVideos = Array.isArray(t.generatedVideos) ? t.generatedVideos : [];
    const genFiles = Array.isArray(t.generatedFiles) ? t.generatedFiles : [];
    const userImages = Array.isArray(t.userImages) ? t.userImages : [];
    const userFiles = Array.isArray(t.userFiles) ? t.userFiles : [];

    if (
      !userText &&
      !assistantText &&
      !thinkingText &&
      genImages.length === 0 &&
      genVideos.length === 0 &&
      genFiles.length === 0
    ) {
      continue;
    }

    const { model, effort } = normalizeGeminiModelAndEffort(t.model || data.model);

    turns.push({
      step: stepId,
      parentStep: prevStep,
      ts,
      model,
      effort: effort || (thinkingText.length > 0 ? 'High' : null),
      userText,
      userImages,
      userFiles,
      toolResultText: '',
      assistantText,
      thinkingText,
      thinkingDurationSec: Number(t.thinkingDurationSec || 0),
      codeTexts: extraCodeTexts,
      codeBlocksExplicit: explicitExtraCodeCount,
      generatedImages: genImages,
      generatedVideos: genVideos,
      generatedFiles: genFiles,
      webSearches: Number(t.webSearches || 0),
      codeInterpreterRuns: Number(t.codeInterpreterRuns || 0),
    });
  }

  return {
    convId,
    title: String(data.title || 'Gemini chat'),
    workspace: String(data.workspace || ''),
    account,
    firstTs: turns.length > 0 ? turns[0].ts : baseTs,
    lastTs: turns.length > 0 ? turns[turns.length - 1].ts : baseTs,
    updatedAt: Number(data.updatedAt || baseTs),
    turns,
  };
}

export function normalizeGeminiModelAndEffort(raw) {
  let s = String(raw || '').replace(/\s+/g, ' ').trim();
  if (!s) return { model: 'Gemini 2.5 Pro', effort: null };

  // Fix glued words like "Geminihelium" -> "Gemini Helium"
  s = s.replace(/^gemini(helium|neon|carbon|hydrogen|argon)/i, (_, elem) =>
    `Gemini ${elem[0].toUpperCase()}${elem.slice(1).toLowerCase()}`,
  );

  // Separate glued trailing effort words like "Gemini NeonHigh" or "NeonHigh"
  let effort = null;
  const effMatch = s.match(EFFORT_SUFFIX_RE);
  if (effMatch) {
    s = effMatch[1].trim();
    const eLow = effMatch[2].replace(/\s+/g, ' ').toLowerCase();
    if (eLow === 'extra high' || eLow === 'xhigh') effort = 'XHigh';
    else effort = eLow[0].toUpperCase() + eLow.slice(1);
  }

  if (!/^gemini/i.test(s)) {
    s = `Gemini ${s}`;
  }
  s = s.replace(/^gemini\s+4\s+(neon|carbon|helium|hydrogen|argon)\b/i, (_, elem) =>
    `Gemini ${elem[0].toUpperCase()}${elem.slice(1).toLowerCase()}`,
  );
  return { model: s, effort };
}
