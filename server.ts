/**
 * PetGuardian — static web server for the Flutter web build.
 *
 * Zero dependencies: uses Bun's built-in `Bun.serve` + `Bun.file`.
 * Serves `build/web` (output of `flutter build web --release`) on port 3006.
 *
 * Usage: bun run dev   (hot reload)   |   bun server.ts
 */
import { join, normalize } from "node:path";

const PORT = 3006;
const HOST = "0.0.0.0";
const ROOT = join(import.meta.dir, "build", "web");

const MIME: Record<string, string> = {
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

function headersFor(filePath: string): Record<string, string> {
  const ext = filePath.slice(filePath.lastIndexOf(".")).toLowerCase();
  const base = filePath.slice(filePath.lastIndexOf("/") + 1);
  // Flutter'ın giriş noktaları ASLA uzun önbelleklenmemeli: yeni build
  // yayınlandığında tarayıcı eski index.html / service worker'ı tutarsa
  // kullanıcı güncellemeyi hiç görmez (ve eski asset hash'lerini ister).
  const noCache =
    base === "index.html" || base === "flutter_service_worker.js" || base === "version.json";
  return {
    "content-type": MIME[ext] ?? "application/octet-stream",
    "cache-control": noCache ? "no-cache" : "public, max-age=3600, immutable",
    "x-content-type-options": "nosniff",
  };
}

/** build/web henüz yokken (ilk Flutter derlemesi tamamlanmadan) gösterilen sayfa. */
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

Bun.serve({
  port: PORT,
  hostname: HOST,
  fetch: async (req): Promise<Response> => {
    const url = new URL(req.url);
    let pathname = decodeURIComponent(url.pathname);

    if (pathname.endsWith("/")) pathname += "index.html";

    // normalize + containment check (no path traversal)
    const filePath = normalize(join(ROOT, pathname));
    if (!filePath.startsWith(normalize(ROOT))) {
      return new Response("Forbidden", { status: 403 });
    }

    let file = Bun.file(filePath);
    if (await file.exists()) {
      return new Response(file, { headers: headersFor(filePath) });
    }

    // SPA fallback → index.html (client-side routing)
    const indexPath = join(ROOT, "index.html");
    file = Bun.file(indexPath);
    if (await file.exists()) {
      return new Response(file, { headers: headersFor(indexPath) });
    }

    // Derleme yok: geliştirici hatası yerine kullanıcıya düzgün bir sayfa göster.
    return new Response(PLACEHOLDER, {
      status: 503,
      headers: {
        "content-type": "text/html; charset=utf-8",
        "cache-control": "no-store",
        "retry-after": "600",
      },
    });
  },
});

console.log(`[petguardian] serving build/web on http://localhost:${PORT}`);
