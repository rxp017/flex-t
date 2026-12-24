/**
 * Pure normalizer converting Gemini Web hydrated turn payloads (extracted from
 * full top-to-bottom DOM scroll hydration or live MutationObserver) into a
 * provider-agnostic `rawConv` for BPE tokenization.
 *
 * Captures:
 * - User prompt text, uploaded images & uploaded documents
 * - Assistant visible markdown text & `<pre><code>` blocks
 * - Expanded thinking / `model-thoughts` blocks
 * - Imagen generated images & Veo generated videos (`durationSec`)
 * - Canvas / Docs / exported files
 */
export function normalizeGeminiConversation(data, account = null) {
  if (!data || typeof data !== 'object') return null;
  const convId = String(data.convId || data.id || '').trim();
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
    // If assistantText already includes the code block text, don't double-tokenize codeTexts
    const extraCodeTexts = codeTexts.filter(
      (c) => !assistantText.includes(c.slice(0, 64)),
    );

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

    turns.push({
      step: stepId,
      parentStep: prevStep,
      ts,
      model: normalizeGeminiModelName(t.model || data.model),
      effort: thinkingText.length > 0 ? 'High' : null,
      userText,
      userImages,
      userFiles,
      toolResultText: '',
      assistantText,
      thinkingText,
      thinkingDurationSec: Number(t.thinkingDurationSec || 0),
      codeTexts: extraCodeTexts,
      codeBlocksExplicit: codeTexts.length,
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

function normalizeGeminiModelName(raw) {
  const s = String(raw || '').trim();
  if (!s) return 'Gemini 2.5 Pro';
  if (/^gemini/i.test(s)) return s;
  return `Gemini ${s}`;
}
