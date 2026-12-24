import { encode } from 'gpt-tokenizer';

const CONTEXT_CAP = {
  chatgpt_web: 128000,
  claude_web: 200000,
  gemini_web: 1000000,
};

const CODE_HINT_RE =
  /```|\b(function|const|let|class|import|export|def |return |SELECT |CREATE TABLE)\b|[{};=>]/;

function looksLikeCode(text) {
  if (!text || text.length < 24) return false;
  return CODE_HINT_RE.test(text);
}

/**
 * Exact o200k_base BPE tokenization with provider-specific vocabulary calibration.
 * - ChatGPT (OpenAI GPT-4o / GPT-4.1 / GPT-5 / o1 / o3 / o4-mini): 1.00x exact o200k_base
 * - Claude (Anthropic BPE): 1.03x code / 1.05x natural prose relative to o200k_base
 * - Gemini (SentencePiece 256k): 1.02x relative to o200k_base
 */
export function countTextTokens(text, provider = 'chatgpt_web') {
  if (typeof text !== 'string' || text.length === 0) return 0;
  const trimmed = text.trim();
  if (trimmed.length === 0) return 0;
  const base = encode(trimmed).length;
  if (provider === 'claude_web') {
    const scale = looksLikeCode(trimmed) ? 1.03 : 1.05;
    return Math.round(base * scale);
  }
  if (provider === 'gemini_web') {
    return Math.round(base * 1.02);
  }
  return base;
}

/**
 * Counts fenced Markdown code blocks (```lang ... ```) inside a response string.
 */
export function countMarkdownCodeBlocks(text) {
  if (typeof text !== 'string' || !text.includes('```')) return 0;
  const matches = text.match(/```/g);
  return matches ? Math.floor(matches.length / 2) : 0;
}

/**
 * Vision input token estimate following official provider tile specifications.
 */
export function estimateImageInputTokens(img, provider = 'chatgpt_web') {
  const w = Number(img?.width || 0);
  const h = Number(img?.height || 0);
  if (provider === 'claude_web') {
    if (w > 0 && h > 0) {
      return Math.min(1600, Math.max(128, Math.round((w * h) / 750)));
    }
    return 1150;
  }
  if (provider === 'gemini_web') {
    if (w > 0 && h > 0) {
      const tiles = Math.max(1, Math.ceil((w * h) / (768 * 768)));
      return Math.min(1290, tiles * 258);
    }
    return 516;
  }
  // OpenAI GPT-4o / GPT-5 high-detail vision tile formula
  if (w > 0 && h > 0) {
    let sw = w;
    let sh = h;
    if (sw > 2048 || sh > 2048) {
      const s = 2048 / Math.max(sw, sh);
      sw *= s;
      sh *= s;
    }
    if (Math.min(sw, sh) > 768) {
      const s = 768 / Math.min(sw, sh);
      sw *= s;
      sh *= s;
    }
    const tiles = Math.ceil(sw / 512) * Math.ceil(sh / 512);
    return 85 + 170 * tiles;
  }
  return 765;
}

/**
 * Multimodal output token equivalent for generated images.
 */
export function estimateImageGenTokens(img, provider = 'chatgpt_web') {
  if (provider === 'gemini_web') {
    return 1290;
  }
  return img?.hd ? 4160 : 1536;
}

/**
 * Multimodal output token equivalent for generated videos (Veo / Sora) at 290 tok/sec.
 */
export function estimateVideoGenTokens(video) {
  const sec = Number(video?.durationSec || 0);
  const effectiveSec = sec > 0 && Number.isFinite(sec) ? Math.min(sec, 600) : 8;
  return Math.max(580, Math.round(effectiveSec * 290));
}

/**
 * Uploaded document / attachment input token count.
 */
export function estimateFileInputTokens(file, provider = 'chatgpt_web') {
  if (typeof file?.extractedText === 'string' && file.extractedText.trim()) {
    return countTextTokens(file.extractedText, provider);
  }
  const pages = Number(file?.pageCount || 0);
  if (pages > 0) return pages * 650;
  const bytes = Number(file?.sizeBytes || 0);
  if (bytes > 0) {
    return Math.min(32000, Math.max(256, Math.round(bytes / 4.2)));
  }
  return 512;
}

/**
 * Generated artifact / sandbox file output token count.
 */
export function estimateFileGenTokens(file, provider = 'chatgpt_web') {
  if (typeof file?.textContent === 'string' && file.textContent.trim()) {
    return Math.max(64, countTextTokens(file.textContent, provider));
  }
  const bytes = Number(file?.sizeBytes || 0);
  if (bytes > 0) {
    return Math.min(16000, Math.max(512, Math.round(bytes / 6)));
  }
  return 512;
}

function reasoningTokensPerSec(model) {
  const m = String(model || '').toLowerCase();
  if (m.includes('mini') || m.includes('flash')) return 115;
  return 85;
}

/**
 * Converts a provider-agnostic extracted conversation into a privacy-safe numeric
 * `ConversationLedger` (zero raw prompt/reply text retained) with active-branch
 * multi-turn prompt-cache (`cache_read`) modeling and multimodal generation metrics.
 *
 * @param {string} provider - 'chatgpt_web' | 'claude_web' | 'gemini_web'
 * @param {object} rawConv
 */
export function computeConversationLedger(provider, rawConv) {
  const cap = CONTEXT_CAP[provider] ?? 128000;
  const rawTurns = Array.isArray(rawConv?.turns) ? rawConv.turns : [];

  // Map step -> cumulative context tokens AFTER that step (along its parent chain)
  const cumulativeByStep = new Map();
  const ledgerTurns = [];

  let codeBlocksTotal = 0;
  let imagesGenTotal = 0;
  let videosGenTotal = 0;
  let filesGenTotal = 0;
  let uploadsTotal = 0;
  const seenUploadKeys = new Set();
  let webSearchesTotal = 0;
  let codeRunsTotal = 0;

  let linearPrevContext = 0;
  let firstTs = Number(rawConv?.firstTs || 0);
  let lastTs = Number(rawConv?.lastTs || 0);

  for (let i = 0; i < rawTurns.length; i++) {
    const t = rawTurns[i] || {};
    const step = String(t.step || `turn-${i}`);
    const hasExplicitParent =
      Object.prototype.hasOwnProperty.call(t, 'parentStep') &&
      t.parentStep !== undefined;
    const parentStep = t.parentStep ? String(t.parentStep) : null;
    const ts = Number(t.ts || 0);
    if (ts > 0) {
      if (firstTs <= 0 || ts < firstTs) firstTs = ts;
      if (ts > lastTs) lastTs = ts;
    }

    // 1. Fresh user/tool input tokens for this turn
    let freshInput = countTextTokens(t.userText || '', provider);

    const uImages = Array.isArray(t.userImages) ? t.userImages : [];
    for (const img of uImages) {
      freshInput += estimateImageInputTokens(img, provider);
      if (!img?.sourceKey || !seenUploadKeys.has(img.sourceKey)) {
        if (img?.sourceKey) seenUploadKeys.add(img.sourceKey);
        uploadsTotal++;
      }
    }

    const uFiles = Array.isArray(t.userFiles) ? t.userFiles : [];
    for (const f of uFiles) {
      freshInput += estimateFileInputTokens(f, provider);
      if (!f?.sourceKey || !seenUploadKeys.has(f.sourceKey)) {
        if (f?.sourceKey) seenUploadKeys.add(f.sourceKey);
        uploadsTotal++;
      }
    }

    if (typeof t.toolResultText === 'string' && t.toolResultText.trim()) {
      freshInput += countTextTokens(t.toolResultText, provider);
    }

    // 2. Assistant visible text, code blocks, thinking, and media/file outputs
    const assistantText = String(t.assistantText || '');
    const visibleTextTok = countTextTokens(assistantText, provider);

    let thinkingTok = countTextTokens(t.thinkingText || '', provider);
    const thinkSec = Number(t.thinkingDurationSec || 0);
    if (thinkSec > 0 && Number.isFinite(thinkSec)) {
      thinkingTok = Math.max(
        thinkingTok,
        Math.round(thinkSec * reasoningTokensPerSec(t.model)),
      );
    }

    let mediaAndArtifactTok = 0;

    const explicitCodeTexts = Array.isArray(t.codeTexts) ? t.codeTexts : [];
    for (const codeStr of explicitCodeTexts) {
      mediaAndArtifactTok += countTextTokens(String(codeStr || ''), provider);
    }
    const mdCodeCount = countMarkdownCodeBlocks(assistantText);
    const explicitCodeCount = Number(
      t.codeBlocksExplicit ?? explicitCodeTexts.length,
    );
    codeBlocksTotal += mdCodeCount + Math.max(0, explicitCodeCount);

    const genImages = Array.isArray(t.generatedImages) ? t.generatedImages : [];
    for (const img of genImages) {
      mediaAndArtifactTok += estimateImageGenTokens(img, provider);
      imagesGenTotal++;
    }

    const genVideos = Array.isArray(t.generatedVideos) ? t.generatedVideos : [];
    for (const vid of genVideos) {
      mediaAndArtifactTok += estimateVideoGenTokens(vid);
      videosGenTotal++;
    }

    const genFiles = Array.isArray(t.generatedFiles) ? t.generatedFiles : [];
    for (const f of genFiles) {
      if (!f?.tokensAlreadyCounted) {
        mediaAndArtifactTok += estimateFileGenTokens(f, provider);
      }
      filesGenTotal++;
    }

    webSearchesTotal += Math.max(0, Number(t.webSearches || 0));
    codeRunsTotal += Math.max(0, Number(t.codeInterpreterRuns || 0));

    // Per Flex T. TokenEvent contract: thinking is informational and INCLUDED inside output
    const totalOutput = visibleTextTok + mediaAndArtifactTok + thinkingTok;

    // 3. Prior branch context re-read from prompt cache
    const priorContext = hasExplicitParent
      ? parentStep && cumulativeByStep.has(parentStep)
        ? cumulativeByStep.get(parentStep)
        : 0
      : linearPrevContext;

    const hasAssistantWork = totalOutput > 0;
    const framingTokens = freshInput > 0 || hasAssistantWork ? 7 : 0;
    const turnFreshInput = freshInput + framingTokens;
    const cacheRead = hasAssistantWork ? Math.min(cap, priorContext) : 0;

    // Context carried forward excludes internal reasoning (not re-fed on subsequent turns)
    const carriedTurnTokens =
      turnFreshInput + visibleTextTok + Math.min(mediaAndArtifactTok, 4096);
    const nextContext = Math.min(cap, priorContext + carriedTurnTokens);
    cumulativeByStep.set(step, nextContext);
    linearPrevContext = nextContext;

    if (turnFreshInput + cacheRead + totalOutput > 0) {
      ledgerTurns.push({
        step,
        ts,
        model: String(t.model || defaultModelFor(provider)),
        ...(t.effort ? { effort: String(t.effort) } : {}),
        input: turnFreshInput,
        cache_read: cacheRead,
        output: totalOutput,
        thinking: thinkingTok,
      });
    }
  }

  const toolCounts = {};
  if (codeBlocksTotal > 0) toolCounts['Code blocks generated'] = codeBlocksTotal;
  if (imagesGenTotal > 0) toolCounts['Images generated'] = imagesGenTotal;
  if (videosGenTotal > 0) toolCounts['Videos generated'] = videosGenTotal;
  if (filesGenTotal > 0) toolCounts['Files generated'] = filesGenTotal;
  if (uploadsTotal > 0) toolCounts['Files & images uploaded'] = uploadsTotal;
  if (webSearchesTotal > 0) toolCounts['Web searches'] = webSearchesTotal;
  if (codeRunsTotal > 0) toolCounts['Code Interpreter runs'] = codeRunsTotal;

  const account = rawConv?.account || {};
  const accKey = String(account.key || account.email || '').trim();
  const accLabel = String(account.label || account.email || '').trim();
  const accEmail = String(account.email || '').trim().toLowerCase();

  const rawTitle = String(rawConv?.title || '').replace(/\s+/g, ' ').trim();
  const safeTitle =
    rawTitle.length > 80 ? rawTitle.slice(0, 80).trimEnd() : rawTitle;

  return {
    conv_id: String(rawConv?.convId || ''),
    title: safeTitle,
    workspace: String(rawConv?.workspace || '').trim(),
    ...(accKey ? { account_key: accKey } : {}),
    ...(accLabel ? { account_label: accLabel } : {}),
    ...(accEmail ? { account_email: accEmail } : {}),
    first_ts: firstTs,
    last_ts: lastTs,
    updated_at: Number(rawConv?.updatedAt || lastTs || 0),
    turns: ledgerTurns,
    tool_counts: toolCounts,
  };
}

function defaultModelFor(provider) {
  if (provider === 'claude_web') return 'Claude Sonnet';
  if (provider === 'gemini_web') return 'Gemini Web';
  return 'GPT-4o';
}
