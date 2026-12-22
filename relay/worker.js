const CHANNEL_RE = /^\/v1\/s\/([A-Za-z0-9_-]{32})$/;
const MAX_BODY_BYTES = 1_000_000;

async function sha256Hex(text) {
  const bytes = new TextEncoder().encode(text);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function jsonResponse(obj, status, extraHeaders = {}) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...extraHeaders,
    },
  });
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    const method = req.method;
    let route = "other";
    let channel = null;
    let status = 404;
    let bytes = 0;

    try {
      if (url.pathname === "/v1/ping" && method === "GET") {
        route = "/v1/ping";
        status = 200;
        const body = JSON.stringify({ ok: true, app: "flex-t-relay" });
        bytes = body.length;
        return new Response(body, {
          status: 200,
          headers: {
            "Content-Type": "application/json; charset=utf-8",
            "Cache-Control": "no-store",
          },
        });
      }

      const match = CHANNEL_RE.exec(url.pathname);
      if (!match) {
        status = 404;
        return jsonResponse({ error: "not_found" }, 404);
      }

      route = "/v1/s/:channel";
      channel = match[1];

      if (method === "GET") {
        const row = await env.DB.prepare(
          "SELECT data FROM blobs WHERE channel = ?1"
        )
          .bind(channel)
          .first();

        if (!row || typeof row.data !== "string") {
          status = 404;
          return jsonResponse({ error: "not_found" }, 404);
        }

        status = 200;
        bytes = new TextEncoder().encode(row.data).byteLength;
        return new Response(row.data, {
          status: 200,
          headers: {
            "Content-Type": "application/json; charset=utf-8",
            "Cache-Control": "no-store",
          },
        });
      }

      if (method === "PUT") {
        const token = (req.headers.get("X-Write-Token") || "").trim();
        if (!token) {
          status = 401;
          return jsonResponse({ error: "missing_write_token" }, 401);
        }

        const clHeader = req.headers.get("Content-Length");
        if (clHeader !== null) {
          const cl = Number(clHeader);
          if (Number.isFinite(cl) && cl > MAX_BODY_BYTES) {
            status = 413;
            return jsonResponse({ error: "payload_too_large" }, 413);
          }
        }

        const bodyText = await req.text();
        bytes = new TextEncoder().encode(bodyText).byteLength;
        if (bytes > MAX_BODY_BYTES || bodyText.length > MAX_BODY_BYTES) {
          status = 413;
          return jsonResponse({ error: "payload_too_large" }, 413);
        }

        let parsed;
        try {
          parsed = JSON.parse(bodyText);
        } catch {
          status = 400;
          return jsonResponse({ error: "invalid_json" }, 400);
        }

        if (
          !parsed ||
          typeof parsed !== "object" ||
          Array.isArray(parsed) ||
          parsed.v !== 1 ||
          typeof parsed.n !== "string" ||
          typeof parsed.c !== "string"
        ) {
          status = 400;
          return jsonResponse({ error: "invalid_envelope" }, 400);
        }

        const writeHash = await sha256Hex(token);
        const nowSec = Math.floor(Date.now() / 1000);

        const res = await env.DB.prepare(
          "INSERT INTO blobs(channel, write_hash, data, updated_at) VALUES(?1, ?2, ?3, ?4) " +
            "ON CONFLICT(channel) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at " +
            "WHERE blobs.write_hash = excluded.write_hash"
        )
          .bind(channel, writeHash, bodyText, nowSec)
          .run();

        const changes = res?.meta?.changes ?? 0;
        if (changes === 0) {
          status = 403;
          return jsonResponse({ error: "forbidden" }, 403);
        }

        status = 204;
        return new Response(null, {
          status: 204,
          headers: { "Cache-Control": "no-store" },
        });
      }

      if (method === "DELETE") {
        const token = (req.headers.get("X-Write-Token") || "").trim();
        if (!token) {
          status = 401;
          return jsonResponse({ error: "missing_write_token" }, 401);
        }

        const writeHash = await sha256Hex(token);
        await env.DB.prepare(
          "DELETE FROM blobs WHERE channel = ?1 AND write_hash = ?2"
        )
          .bind(channel, writeHash)
          .run();

        status = 204;
        return new Response(null, {
          status: 204,
          headers: { "Cache-Control": "no-store" },
        });
      }

      status = 405;
      return jsonResponse({ error: "method_not_allowed" }, 405);
    } catch (err) {
      status = 500;
      return jsonResponse({ error: "internal_error" }, 500);
    } finally {
      console.log(
        JSON.stringify({
          route,
          method,
          status,
          ch: channel ? channel.slice(0, 6) : null,
          bytes,
        })
      );
    }
  },
};
