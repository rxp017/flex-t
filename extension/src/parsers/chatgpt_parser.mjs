/**
 * Pure parser converting ChatGPT Web `/backend-api/conversation/<id>` JSON
 * (full `mapping` tree) into a provider-agnostic `rawConv` for BPE tokenization.
 *
 * Handles:
 * - Full branching `mapping` graph (active branch + regenerated side branches,
 *   without cross-polluting parent context)
 * - Per-message `model_slug` & reasoning effort
 * - `thoughts` / `reasoning_recap` & `finished_duration_sec`
 * - Code Interpreter (`code` / `execution_output`) & Canvas (`canmore`)
 * - Generated images (`dalle.text2im`, `image_gen`, `multimodal_text` assistant images)
 * - Generated sandbox files (`sandbox:/mnt/data/...`, tool attachments) & user uploads
 * - Web browsing / search calls
 */
export function parseChatGptConversation(data, account = null) {
  if (!data || typeof data !== 'object' || !data.mapping) return null;
  const mapping = data.mapping;
  const convId = String(data.conversation_id || data.id || '').trim();
  if (!convId) return null;

  // Build topological traversal from root(s) so parent steps always precede children
  const childrenMap = new Map();
  const roots = [];
  for (const [id, node] of Object.entries(mapping)) {
    if (!node || typeof node !== 'object') continue;
    const pid = node.parent;
    if (!pid || !mapping[pid]) {
      roots.push(id);
    } else {
      if (!childrenMap.has(pid)) childrenMap.set(pid, []);
      childrenMap.get(pid).push(id);
    }
  }

  // Track pending user/tool inputs along each node path until an assistant response completes a turn
  const turns = [];
  const lastAssistantStepByNode = new Map();
  const pendingInputByNode = new Map();

  function emptyPending() {
    return {
      userText: [],
      userImages: [],
      userFiles: [],
      toolResultText: [],
      webSearches: 0,
      codeInterpreterRuns: 0,
      generatedImages: [],
      generatedVideos: [],
      generatedFiles: [],
      codeTexts: [],
      thinkingText: [],
      thinkingDurationSec: 0,
    };
  }

  function clonePending(p) {
    return {
      userText: [...p.userText],
      userImages: [...p.userImages],
      userFiles: [...p.userFiles],
      toolResultText: [...p.toolResultText],
      webSearches: p.webSearches,
      codeInterpreterRuns: p.codeInterpreterRuns,
      generatedImages: [...p.generatedImages],
      generatedVideos: [...p.generatedVideos],
      generatedFiles: [...p.generatedFiles],
      codeTexts: [...p.codeTexts],
      thinkingText: [...p.thinkingText],
      thinkingDurationSec: p.thinkingDurationSec,
    };
  }

  function extractParts(msg) {
    const content = msg?.content || {};
    const ctype = String(content.content_type || '');
    const parts = Array.isArray(content.parts) ? content.parts : [];
    const texts = [];
    const images = [];
    const videos = [];

    if (typeof content.text === 'string' && content.text.trim()) {
      texts.push(content.text);
    }
    if (Array.isArray(content.thoughts)) {
      for (const th of content.thoughts) {
        if (typeof th === 'string') texts.push(th);
        else if (th && typeof th === 'object') {
          if (th.summary) texts.push(String(th.summary));
          if (th.content) texts.push(String(th.content));
        }
      }
    }
    if (typeof content.content === 'string' && content.content.trim()) {
      texts.push(content.content);
    }
    for (const part of parts) {
      if (typeof part === 'string') {
        if (part.trim()) texts.push(part);
      } else if (part && typeof part === 'object') {
        const pt = String(part.content_type || '');
        if (pt === 'image_asset_pointer' || part.asset_pointer?.startsWith('file-service://')) {
          images.push({
            width: Number(part.width || 0),
            height: Number(part.height || 0),
            hd: Boolean(part.metadata?.dalle?.quality === 'hd' || (Number(part.width || 0) >= 1536)),
          });
        } else if (pt.includes('video') || part.mime_type?.startsWith('video/')) {
          videos.push({ durationSec: Number(part.duration || part.metadata?.duration || 8) });
        } else if (typeof part.text === 'string' && part.text.trim()) {
          texts.push(part.text);
        }
      }
    }
    return { ctype, text: texts.join('\n'), images, videos };
  }

  function extractAttachments(msg) {
    const atts = Array.isArray(msg?.metadata?.attachments)
      ? msg.metadata.attachments
      : [];
    const files = [];
    const images = [];
    for (const a of atts) {
      if (!a || typeof a !== 'object') continue;
      const mime = String(a.mimeType || a.mime_type || '').toLowerCase();
      if (mime.startsWith('image/')) {
        images.push({ width: Number(a.width || 0), height: Number(a.height || 0) });
      } else {
        files.push({
          name: String(a.name || ''),
          sizeBytes: Number(a.size || a.file_size || 0),
          pageCount: Number(a.page_count || 0),
        });
      }
    }
    return { files, images };
  }

  function extractSandboxGeneratedFiles(msg, text) {
    const out = [];
    const seen = new Set();
    const agg = msg?.metadata?.aggregate_result;
    if (agg && Array.isArray(agg.messages)) {
      for (const m of agg.messages) {
        if (m?.message_type === 'image' && m?.image_url) {
          // handled as generated image
        } else if (m?.file_name || m?.path) {
          const key = String(m.file_name || m.path);
          if (!seen.has(key)) {
            seen.add(key);
            out.push({ name: key, sizeBytes: Number(m.size || 0) });
          }
        }
      }
    }
    if (typeof text === 'string' && text.includes('sandbox:/mnt/data/')) {
      const matches = text.match(/sandbox:\/mnt\/data\/[^\s)"'\]]+/g) || [];
      for (const m of matches) {
        if (!seen.has(m)) {
          seen.add(m);
          out.push({ name: m, sizeBytes: 4096 });
        }
      }
    }
    return out;
  }

  // BFS / DFS walk preserving chronological sibling order
  const stack = [];
  for (const r of roots) {
    pendingInputByNode.set(r, emptyPending());
    lastAssistantStepByNode.set(r, null);
    stack.push(r);
  }

  const visited = new Set();
  while (stack.length > 0) {
    const nodeId = stack.pop();
    if (visited.has(nodeId)) continue;
    visited.add(nodeId);

    const node = mapping[nodeId];
    const msg = node?.message;
    let pending = clonePending(pendingInputByNode.get(nodeId) || emptyPending());
    let prevStep = lastAssistantStepByNode.get(nodeId) || null;

    if (msg && typeof msg === 'object') {
      const role = String(msg.author?.role || '');
      const authorName = String(msg.author?.name || '').toLowerCase();
      const recipient = String(msg.recipient || 'all').toLowerCase();
      const ts = Number(msg.create_time || msg.update_time || 0);
      const { ctype, text, images, videos } = extractParts(msg);
      const att = extractAttachments(msg);

      if (role === 'user') {
        if (text) pending.userText.push(text);
        const uImgs = [...images, ...att.images];
        for (let idx = 0; idx < uImgs.length; idx++) {
          pending.userImages.push({ ...uImgs[idx], sourceKey: `${nodeId}:img:${idx}` });
        }
        for (let idx = 0; idx < att.files.length; idx++) {
          pending.userFiles.push({ ...att.files[idx], sourceKey: `${nodeId}:file:${idx}` });
        }
      } else if (role === 'tool') {
        // Tool execution output: may contain DALL-E / GPT-Image outputs, Python sandbox files, web search results
        if (
          authorName.includes('dalle') ||
          authorName.includes('image') ||
          images.length > 0
        ) {
          for (const img of images) pending.generatedImages.push(img);
        }
        if (videos.length > 0) {
          for (const v of videos) pending.generatedVideos.push(v);
        }
        const sandboxFiles = extractSandboxGeneratedFiles(msg, text);
        if (sandboxFiles.length > 0) {
          pending.generatedFiles.push(...sandboxFiles);
        }
        if (authorName.includes('browser') || authorName.includes('search') || authorName.includes('web')) {
          pending.webSearches++;
        }
        if (authorName.includes('python') || ctype === 'execution_output') {
          pending.codeInterpreterRuns++;
        }
        if (text && ctype !== 'multimodal_text') {
          // Cap gigantic raw scraped web pages in tool outputs to realistic context slice
          pending.toolResultText.push(text.slice(0, 16000));
        }
      } else if (role === 'assistant') {
        const model = String(
          msg.metadata?.model_slug ||
            msg.metadata?.default_model_slug ||
            data.default_model_slug ||
            'gpt-4o',
        );
        const effort = msg.metadata?.reasoning_effort || null;
        const thinkDur = Number(msg.metadata?.finished_duration_sec || 0);

        if (ctype === 'thoughts' || ctype === 'reasoning_recap') {
          if (text) pending.thinkingText.push(text);
          if (thinkDur > 0) {
            pending.thinkingDurationSec = Math.max(pending.thinkingDurationSec, thinkDur);
          }
        } else if (ctype === 'code' || recipient === 'python' || recipient === 'canmore.create_textdoc' || recipient === 'canmore.update_textdoc') {
          if (text) pending.codeTexts.push(text);
          if (recipient === 'python') pending.codeInterpreterRuns++;
          if (recipient.startsWith('canmore.')) {
            pending.generatedFiles.push({ name: 'canvas', textContent: text });
          }
        } else if (recipient.includes('dalle') || recipient.includes('image_gen')) {
          if (text) pending.codeTexts.push(text);
        } else if (recipient.includes('browser') || recipient.includes('web') || recipient.includes('search')) {
          pending.webSearches++;
          if (text) pending.codeTexts.push(text);
        } else {
          // Final user-visible assistant turn (or assistant multimodal reply)
          const sandboxFiles = extractSandboxGeneratedFiles(msg, text);
          const allGenImages = [...pending.generatedImages, ...images];
          const allGenVideos = [...pending.generatedVideos, ...videos];
          const allGenFiles = [...pending.generatedFiles, ...sandboxFiles];
          const allThinkSec = Math.max(pending.thinkingDurationSec, thinkDur);

          const hasContent =
            text.length > 0 ||
            allGenImages.length > 0 ||
            allGenVideos.length > 0 ||
            allGenFiles.length > 0 ||
            pending.codeTexts.length > 0 ||
            pending.thinkingText.length > 0 ||
            allThinkSec > 0;

          if (hasContent) {
            const stepId = `msg-${nodeId}`;
            turns.push({
              step: stepId,
              parentStep: prevStep,
              ts,
              model,
              effort,
              userText: pending.userText.join('\n\n'),
              userImages: pending.userImages,
              userFiles: pending.userFiles,
              toolResultText: pending.toolResultText.join('\n'),
              assistantText: text,
              thinkingText: pending.thinkingText.join('\n'),
              thinkingDurationSec: allThinkSec,
              codeTexts: pending.codeTexts,
              codeBlocksExplicit: pending.codeTexts.length,
              generatedImages: allGenImages,
              generatedVideos: allGenVideos,
              generatedFiles: allGenFiles,
              webSearches: pending.webSearches,
              codeInterpreterRuns: pending.codeInterpreterRuns,
            });
            prevStep = stepId;
            pending = emptyPending();
          }
        }
      }
    }

    const kids = childrenMap.get(nodeId) || [];
    // Push in reverse so first child is popped first (chronological DFS)
    for (let i = kids.length - 1; i >= 0; i--) {
      const k = kids[i];
      pendingInputByNode.set(k, clonePending(pending));
      lastAssistantStepByNode.set(k, prevStep);
      stack.push(k);
    }
  }

  return {
    convId,
    title: String(data.title || 'ChatGPT chat'),
    workspace: String(data.gizmo_id ? 'Custom GPT' : ''),
    account,
    firstTs: Number(data.create_time || 0),
    lastTs: Number(data.update_time || data.create_time || 0),
    updatedAt: Number(data.update_time || data.create_time || 0),
    turns,
  };
}
