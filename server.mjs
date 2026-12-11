/**
 * PetGuardian — build/web için sıfır bağımlılıklı statik sunucu.
 *
 * Neden Bun/TypeScript değil: pm2 altında `bun server.ts` süreci kararlı
 * çalışmadı (3006 dinlemedi, petguardian.gncinc.online 502). Node 20+ her
 * sunucuda var; `node:http` + `node:fs` ile aynı işi yapar, ek bağımlılık yok.
 *
 * Kullanım: node server.mjs        (pm2: script=node, args=server.mjs)
 */
import { createReadStream } from "node:fs";
import { promises as fs } from "node:fs";
import { createServer } from "node:http";
import { dirname, extname, join, normalize, sep } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, "build", "web");
const PORT = Number(process.env.PORT || 3006);
const BIND = process.env.BIND || "0.0.0.0";

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".htm": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".wasm": "application/wasm",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".gif": "image/gif",
  ".svg": "image/svg+xml",
  ".ico": "image/x-icon",
  ".webp": "image/webp",
  ".webmanifest": "application/manifest+json",
  ".ttf": "font/ttf",
  ".otf": "font/otf",
  ".woff": "font/woff",
  ".woff2": "font/woff2",
  ".txt": "text/plain; charset=utf-8",
  ".map": "application/json",
};

/** Flutter giriş noktaları: yeni build çıkınca tarayıcı ASLA eski dosyayı tutmamalı. */
function isEntry(base) {
  return (
    base === "index.html" ||
    base === "flutter_bootstrap.js" ||
    base === "flutter_service_worker.js" ||
    base === "main.dart.js" ||
    base === "version.json" ||
    base === "manifest.json"
  );
}

function headersFor(filePath, stat) {
  const ext = extname(filePath).toLowerCase();
  const base = filePath.slice(filePath.lastIndexOf(sep) + 1);
  const entry = isEntry(base);
  return {
    "content-type": MIME[ext] ?? "application/octet-stream",
    // no-cache = sakla ama her seferinde doğrula; ETag sayesinde 304 döner,
    // yani 10 MB'lık main.dart.js gereksiz yere yeniden indirilmez.
    "cache-control": entry ? "no-cache" : "public, max-age=3600",
    etag: `"${stat.size.toString(16)}-${Math.floor(stat.mtimeMs).toString(16)}"`,
    "last-modified": stat.mtime.toUTCString(),
    "x-content-type-options": "nosniff",
  };
}

/** build/web yokken (ilk derleme öncesi) gösterilen sayfa. */
const PLACEHOLDER = `<!doctype html>
<html lang="tr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>PetGuardian — yakında</title>
<style>
  :root { color-scheme: dark; }
  body { margin:0; min-height:100vh; display:grid; place-items:center; background:#0b1210; color:#f7faf9;
         font-family:Inter,system-ui,-apple-system,Segoe UI,Roboto,sans-serif; padding:24px; }
  .card { max-width:560px; text-align:center; }
  h1 { font-size:clamp(1.6rem,5vw,2.4rem); margin:0 0 12px; }
  p { color:#a9bdb7; line-height:1.6; margin:0 0 20px; }
  a { color:#4ade80; }
  .badge { display:inline-block; font-size:.75rem; letter-spacing:.12em; text-transform:uppercase;
           color:#4ade80; border:1px solid rgba(74,222,128,.35); border-radius:999px; padding:6px 14px; margin-bottom:18px; }
</style></head>
<body><div class="card">
  <div class="badge">PetGuardian</div>
  <h1>Web sürümü hazırlanıyor</h1>
  <p>Uygulamanın web derlemesi henüz yayınlanmadı. Mobil sürümler ve diğer GNC ürünleri
     <a href="https://gncinc.online">gncinc.online</a> üzerinde.</p>
</div></body></html>`;

async function statFile(p) {
  try {
    const st = await fs.stat(p);
    return st.isFile() ? st : null;
  } catch {
    return null;
  }
}

const server = createServer(async (req, res) => {
  if (req.method !== "GET" && req.method !== "HEAD") {
    res.writeHead(405, { allow: "GET, HEAD", "content-type": "text/plain; charset=utf-8" });
    res.end("Method Not Allowed");
    return;
  }

  try {
    const url = new URL(req.url || "/", "http://localhost");
    let pathname;
    try {
      pathname = decodeURIComponent(url.pathname);
    } catch {
      res.writeHead(400).end("Bad Request");
      return;
    }
    if (pathname.endsWith("/")) pathname += "index.html";

    let filePath = normalize(join(ROOT, pathname));
    // Dizin dışına çıkma koruması (../, %2e%2e vb.)
    if (filePath !== ROOT && !filePath.startsWith(ROOT + sep)) {
      res.writeHead(403, { "content-type": "text/plain; charset=utf-8" }).end("Forbidden");
      return;
    }

    let stat = await statFile(filePath);
    if (!stat) {
      // SPA fallback → index.html
      filePath = join(ROOT, "index.html");
      stat = await statFile(filePath);
    }

    if (!stat) {
      res.writeHead(503, {
        "content-type": "text/html; charset=utf-8",
        "cache-control": "no-store",
        "retry-after": "600",
      });
      res.end(PLACEHOLDER);
      return;
    }

    const headers = headersFor(filePath, stat);
    if (req.headers["if-none-match"] === headers.etag) {
      res.writeHead(304, headers);
      res.end();
      return;
    }

    headers["content-length"] = String(stat.size);
    res.writeHead(200, headers);
    if (req.method === "HEAD") {
      res.end();
      return;
    }
    createReadStream(filePath)
      .on("error", () => res.destroy())
      .pipe(res);
  } catch (e) {
    console.error("[petguardian] istek hatası:", e);
    if (!res.headersSent) res.writeHead(500, { "content-type": "text/plain; charset=utf-8" });
    res.end("Internal Server Error");
  }
});

server.on("error", (e) => {
  if (e && e.code === "EADDRINUSE") {
    console.error(`[petguardian] port ${PORT} dolu — eski süreç: sudo ss -ltnp | grep :${PORT}`);
  } else {
    console.error("[petguardian] sunucu hatası:", e);
  }
  process.exit(1);
});

server.listen(PORT, BIND, () => {
  console.log(`[petguardian] ${ROOT} → http://${BIND}:${PORT}`);
});

for (const sig of ["SIGINT", "SIGTERM"]) {
  process.on(sig, () => {
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 3000).unref();
  });
}
