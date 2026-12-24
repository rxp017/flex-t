/**
 * Pure parser converting Claude Web `/api/organizations/<org>/chat_conversations/<uuid>`
 * JSON (`chat_messages`) into a provider-agnostic `rawConv` for BPE tokenization.
 *
 * Handles:
 * - Full conversation tree via `parent_message_uuid`
 * - `content` blocks: `text`, `thinking` (exact Extended Thinking trace!),
 *   `tool_use` (Artifacts, REPL/code execution, `create_file`, `web_search`),
 *   `tool_result`
 * - `attachments` (`extracted_content`, `file_size`) and `files_v2` (images & docs)
 */
export function parseClaudeConversation(data, account = null) {
  if (!data || typeof data !== 'object') return null;
  const convId = String(data.uuid || data.id || '').trim();
  if (!convId) return null;

  const msgs = Array.isArray(data.chat_messages) ? [...data.chat_messages] : [];
  // Sort chronologically by index or created_at so parents always precede children
  msgs.sort((a, b) => {
    const ia = Number(a?.index ?? -1);
    const ib = Number(b?.index ?? -1);
    if (ia >= 0 && ib >= 0 && ia !== ib) return ia - ib;
    return parseIsoSec(a?.created_at) - parseIsoSec(b?.created_at);
  });

  const byUuid = new Map();
  for (const m of msgs) {
    if (m?.uuid) byUuid.set(String(m.uuid), m);
  }

  const turns = [];
  const lastAssistantStepByUuid = new Map();

  // Helper to resolve parent assistant step walking up parent_message_uuid
  function resolveParentAssistantStep(msg) {
    let cur = msg?.parent_message_uuid ? String(msg.parent_message_uuid) : null;
    const seen = new Set();
    while (cur && !seen.has(cur)) {
      seen.add(cur);
      if (lastAssistantStepByUuid.has(cur)) {
        return lastAssistantStepByUuid.get(cur);
      }
      const pMsg = byUuid.get(cur);
      cur = pMsg?.parent_message_uuid ? String(pMsg.parent_message_uuid) : null;
    }
    return msg?.parent_message_uuid
      ? null
      : turns.length > 0
        ? turns[turns.length - 1].step
        : null;
  }

  function extractHumanTurnData(humanMsg) {
    const textParts = [];
    if (typeof humanMsg?.text === 'string' && humanMsg.text.trim()) {
      textParts.push(humanMsg.text);
    }
    if (Array.isArray(humanMsg?.content)) {
      for (const blk of humanMsg.content) {
        if (blk?.type === 'text' && typeof blk.text === 'string' && blk.text.trim()) {
          if (!textParts.includes(blk.text)) textParts.push(blk.text);
        }
      }
    }

    const userImages = [];
    const userFiles = [];
    const atts = Array.isArray(humanMsg?.attachments) ? humanMsg.attachments : [];
    for (const a of atts) {
      if (!a || typeof a !== 'object') continue;
      userFiles.push({
        name: String(a.file_name || ''),
        sizeBytes: Number(a.file_size || 0),
        extractedText: typeof a.extracted_content === 'string' ? a.extracted_content : '',
      });
    }

    const filesList = [
      ...(Array.isArray(humanMsg?.files) ? humanMsg.files : []),
      ...(Array.isArray(humanMsg?.files_v2) ? humanMsg.files_v2 : []),
    ];
    for (const f of filesList) {
      if (!f || typeof f !== 'object') continue;
      const kind = String(f.file_kind || f.file_type || '').toLowerCase();
      if (kind.includes('image')) {
        userImages.push({
          width: Number(f.width || 0),
          height: Number(f.height || 0),
        });
      } else {
        userFiles.push({
          name: String(f.file_name || ''),
          sizeBytes: Number(f.file_size || 0),
        });
      }
    }

    return {
      userText: textParts.join('\n\n'),
      userImages,
      userFiles,
    };
  }

  const defaultModel = String(data.model || 'claude-sonnet-4-5');
  let pendingHuman = null;

  for (let i = 0; i < msgs.length; i++) {
    const m = msgs[i];
    if (!m || typeof m !== 'object') continue;
    const sender = String(m.sender || '').toLowerCase();

    if (sender === 'human') {
      pendingHuman = m;
      continue;
    }

    if (sender !== 'assistant') continue;

    // Pair with parent human message (if linked by parent_message_uuid) or immediate pendingHuman
    const linkedParent =
      m.parent_message_uuid && byUuid.get(String(m.parent_message_uuid));
    const humanMsg =
      linkedParent && String(linkedParent.sender || '').toLowerCase() === 'human'
        ? linkedParent
        : pendingHuman;
    const hData = humanMsg
      ? extractHumanTurnData(humanMsg)
      : { userText: '', userImages: [], userFiles: [] };
    if (humanMsg === pendingHuman) pendingHuman = null;

    const visibleTexts = [];
    const thinkingTexts = [];
    const toolResultTexts = [];
    const codeTexts = [];
    const generatedFiles = [];
    let webSearches = 0;
    let codeRuns = 0;

    if (Array.isArray(m.content) && m.content.length > 0) {
      for (const blk of m.content) {
        if (!blk || typeof blk !== 'object') continue;
        const bt = String(blk.type || '');
        if (bt === 'text' && typeof blk.text === 'string' && blk.text.trim()) {
          visibleTexts.push(blk.text);
        } else if (bt === 'thinking' && typeof blk.thinking === 'string' && blk.thinking.trim()) {
          thinkingTexts.push(blk.thinking);
        } else if (bt === 'tool_use') {
          const tname = String(blk.name || '').toLowerCase();
          const inputObj = blk.input || {};
          if (tname.includes('search') || tname.includes('fetch')) {
            webSearches++;
          } else if (tname === 'repl' || tname.includes('bash') || tname.includes('code')) {
            codeRuns++;
            const src = String(inputObj.code || inputObj.command || '');
            if (src.trim()) codeTexts.push(src);
          } else if (tname === 'artifacts' || tname.includes('artifact') || tname.includes('create_file') || tname.includes('write')) {
            const artContent = String(
              inputObj.content || inputObj.new_str || inputObj.code || '',
            );
            const artType = String(inputObj.type || '').toLowerCase();
            if (artContent.trim()) {
              if (artType.includes('code') || artType.includes('react') || artType.includes('html') || artType.includes('svg')) {
                codeTexts.push(artContent);
              }
              generatedFiles.push({
                name: String(inputObj.title || inputObj.id || inputObj.path || 'artifact'),
                textContent: artContent,
              });
            }
          } else {
            const serialized = JSON.stringify(inputObj);
            if (serialized && serialized.length > 2) {
              codeTexts.push(serialized);
            }
          }
        } else if (bt === 'tool_result') {
          if (typeof blk.content === 'string' && blk.content.trim()) {
            toolResultTexts.push(blk.content.slice(0, 12000));
          } else if (Array.isArray(blk.content)) {
            for (const sub of blk.content) {
              if (typeof sub?.text === 'string' && sub.text.trim()) {
                toolResultTexts.push(sub.text.slice(0, 12000));
              }
            }
          }
        }
      }
    } else if (typeof m.text === 'string' && m.text.trim()) {
      visibleTexts.push(m.text);
    }

    const stepId = `msg-${m.uuid || i}`;
    const parentStep = resolveParentAssistantStep(m);
    const ts = parseIsoSec(m.created_at || m.updated_at);

    // Avoid counting artifact text twice (in both codeTexts and generatedFiles)
    const dedupedGenFiles = generatedFiles.map((gf) =>
      codeTexts.includes(gf.textContent)
        ? { name: gf.name, tokensAlreadyCounted: true }
        : gf,
    );

    turns.push({
      step: stepId,
      parentStep,
      ts,
      model: String(m.model || defaultModel),
      effort: thinkingTexts.length > 0 ? 'High' : null,
      userText: hData.userText,
      userImages: hData.userImages,
      userFiles: hData.userFiles,
      toolResultText: toolResultTexts.join('\n'),
      assistantText: visibleTexts.join('\n\n'),
      thinkingText: thinkingTexts.join('\n'),
      thinkingDurationSec: 0,
      codeTexts,
      codeBlocksExplicit: codeTexts.length,
      generatedImages: [],
      generatedVideos: [],
      generatedFiles: dedupedGenFiles,
      webSearches,
      codeInterpreterRuns: codeRuns,
    });

    if (m.uuid) {
      lastAssistantStepByUuid.set(String(m.uuid), stepId);
    }
  }

  return {
    convId,
    title: String(data.name || 'Claude chat'),
    workspace: String(data.project?.name || ''),
    account,
    firstTs: parseIsoSec(data.created_at),
    lastTs: parseIsoSec(data.updated_at || data.created_at),
    updatedAt: parseIsoSec(data.updated_at || data.created_at),
    turns,
  };
}

function parseIsoSec(val) {
  if (typeof val === 'number' && Number.isFinite(val)) {
    return val > 1e12 ? val / 1000 : val;
  }
  if (typeof val === 'string' && val.trim()) {
    const ms = Date.parse(val);
    if (Number.isFinite(ms)) return ms / 1000;
  }
  return 0;
}
