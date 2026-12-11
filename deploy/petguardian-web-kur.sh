#!/usr/bin/env bash
# ============================================================
# deploy/petguardian-web-kur.sh — PetGuardian Flutter WEB yayını
# ------------------------------------------------------------
# Neden ayrı: t3.micro (1 GB RAM) Flutter SDK derlemesini kaldırmaz.
# Derleme GitHub Actions'ta yapılır (.github/workflows/web.yml) ve
# `web` dalına yazılır. Bu script o dalı sunucuya indirir, atomik olarak
# /opt/gnc/petguardian/build/web'e koyar ve :3006'da servis eder.
#
# Kullanım:
#   sudo bash deploy/petguardian-web-kur.sh            # indir + yayınla + doğrula
#   sudo bash deploy/petguardian-web-kur.sh --kontrol  # sadece durum
#   sudo bash deploy/petguardian-web-kur.sh --force    # aynı commit olsa da yeniden koy
#   sudo bash deploy/petguardian-web-kur.sh --sessiz   # cron modu
#
# Kurduğu cron: her 15 dakikada bir `web` dalını kontrol eder (kendi kendini onarır).
# ============================================================
set -uo pipefail

APP=/opt/gnc/petguardian
WEB="$APP/build/web"
ECOS="$APP/ecosystem.web.cjs"
SHAF=/var/lib/gnc/petguardian-web.sha
LOG=/var/log/gnc-petguardian-web.log
PORT=3006
BRANCH=web
MODE="${1:-}"
# Sunucu Node ile çalışır (bun server.ts pm2 altında 3006'yı dinlemiyordu).
NODE_BIN="$(command -v node || echo /usr/bin/node)"
SERVER_JS="server.mjs"

say() { [[ "$MODE" == "--sessiz" ]] || printf '%s\n' "$*"; }
info() { say "$(printf '\033[36m[+] %s\033[0m' "$*")"; }
ok()   { say "$(printf '\033[32m[+] %s\033[0m' "$*")"; }
warn() { say "$(printf '\033[33m[!] %s\033[0m' "$*")"; }
err()  { printf '\033[31m[x] %s\033[0m\n' "$*" >&2; }

serve_ok() {
  local code body
  code=$(curl -s -o /tmp/pg-web-body -w '%{http_code}' -m 8 "http://127.0.0.1:$PORT/" || echo 000)
  [[ "$code" == "200" ]] || return 1
  body=$(head -c 500 /tmp/pg-web-body 2>/dev/null || true)
  printf '%s' "$body" | grep -qiE 'flutter|main\.dart\.js|flutter_bootstrap'
}

# pm2'deki petguardian süreci bizim Flutter sunucumuz mu?
is_flutter_proc() {
  pm2 jlist 2>/dev/null | grep -q '"name":"petguardian"' || return 1
  pm2 jlist 2>/dev/null | "$NODE_BIN" -e '
    let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{
      try{
        const p=JSON.parse(s).find(x=>x.name==="petguardian");
        const cwd=(p&&p.pm2_env&&p.pm2_env.pm_cwd)||"";
        let args=(p&&p.pm2_env&&p.pm2_env.args)||"";
        if(Array.isArray(args)) args=args.join(" ");
        const good = cwd===process.argv[1] && String(args).includes("server.mjs");
        process.exit(good?0:1);
      }catch{process.exit(1)}
    });' "$APP" >/dev/null 2>&1
}

durum() {
  info "dizin     : $WEB"
  if [[ -f "$WEB/index.html" ]]; then ok "index.html var ($(wc -c <"$WEB/index.html") bayt)"; else warn "index.html YOK (build yayınlanmamış)"; fi
  [[ -f "$SHAF" ]] && info "yayındaki : $(cat "$SHAF")" || warn "yayın kaydı yok"
  if ( cd "$APP" && git fetch --depth 1 -q origin "$BRANCH" 2>/dev/null ); then
    info "web dalı  : $( cd "$APP" && git rev-parse --short FETCH_HEAD 2>/dev/null || echo '?' )"
  else
    warn "web dalı henüz yok — GitHub Actions 'Web Build' bitince oluşur"
  fi
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' -m 8 "http://127.0.0.1:$PORT/" || echo 000)
  if serve_ok; then ok ":$PORT → HTTP $code (Flutter build servis ediliyor)"
  elif [[ "$code" == "503" ]]; then warn ":$PORT → 503 (build yok, yer tutucu sayfa)"
  else warn ":$PORT → HTTP $code"; fi
  if is_flutter_proc; then ok "pm2 süreci: Flutter sunucusu ($APP/$SERVER_JS)"
  else warn "pm2 süreci: Flutter sunucusu DEĞİL (eski mini-landing olabilir)"; fi
}

if [[ "$MODE" == "--kontrol" ]]; then durum; exit 0; fi

[[ $EUID -eq 0 ]] || { err "root gerekli: sudo bash $0"; exit 1; }
[[ -d "$APP/.git" ]] || { err "$APP bir git deposu değil"; exit 1; }
[[ -x "$NODE_BIN" ]] || { err "node bulunamadı ($NODE_BIN)"; exit 1; }
# ---------- 1) web dalını getir ----------
cd "$APP" || exit 1
if ! git fetch --depth 1 -q origin "$BRANCH" 2>/dev/null; then
  err "origin/$BRANCH yok. Önce GitHub Actions → 'Web Build' çalışsın:"
  err "  gh workflow run web.yml -R kaancetin3141/petguardian"
  exit 2
fi
REMOTE=$(git rev-parse FETCH_HEAD)
SHORT=$(git rev-parse --short FETCH_HEAD)

# Dosyalar aynı olsa bile pm2 süreci yanlış olabilir (tam kurulum ecosystem'i
# yeniden yazarsa 3006 tekrar mini-landing'e döner). Bu yüzden süreç kontrolü
# HER çalıştırmada yapılır; cron 15 dakikada bir kendini onarır.

deploy_files() {
  info "web dalı $SHORT indiriliyor"
  TMP=$(mktemp -d /tmp/pgweb.XXXXXX) || return 1
  trap 'rm -rf "$TMP"' EXIT
  git archive FETCH_HEAD | tar -x -C "$TMP" || { err "arşiv açılamadı"; return 1; }
  [[ -f "$TMP/index.html" ]] || { err "web dalında index.html yok — derleme bozuk"; return 1; }
  grep -qiE 'flutter|main\.dart\.js' "$TMP/index.html" \
    || { err "index.html Flutter derlemesine benzemiyor — yayınlanmadı"; return 1; }

  mkdir -p "$APP/build"
  rm -rf "$APP/build/web.old"
  [[ -d "$WEB" ]] && mv "$WEB" "$APP/build/web.old"
  mv "$TMP" "$WEB"
  chmod -R a+rX "$WEB"
  mkdir -p "$(dirname "$SHAF")"
  printf '%s' "$REMOTE" >"$SHAF"
  ok "yayınlandı: $WEB ($SHORT)"
}

ensure_proc() {
  # Eski kurulumda bu süreç gnc-inc/mini-landing/petguardian.ts idi (3006'da
  # Flutter yerine tanıtım sayfası dönüyordu). Statik dosyalar diskten okunur;
  # süreç zaten doğruysa restart GEREKMEZ.
  if is_flutter_proc; then
    info "pm2 süreci zaten $APP/$SERVER_JS çalıştırıyor"
    return 0
  fi
  cat >"$ECOS" <<EOF
module.exports = {
  apps: [{
    name: "petguardian",
    cwd: "$APP",
    script: "$NODE_BIN",
    args: "$SERVER_JS",
    interpreter: "none",
    max_memory_restart: "200M",
    env: { NODE_ENV: "production", PORT: "$PORT", HOSTNAME: "0.0.0.0" },
  }],
};
EOF
  chmod 600 "$ECOS"
  pm2 delete petguardian >/dev/null 2>&1 || true
  pm2 start "$ECOS" >/dev/null 2>&1 || { err "pm2 başlatamadı"; pm2 logs petguardian --lines 20 --nostream || true; return 1; }
  pm2 save >/dev/null 2>&1 || true
  ok "pm2 süreci Flutter sunucusuna çevrildi (:$PORT)"
}

if [[ "$MODE" != "--force" && -f "$SHAF" && "$(cat "$SHAF")" == "$REMOTE" && -f "$WEB/index.html" ]]; then
  say "[=] $SHORT zaten yayında — dosyalar değişmedi"
else
  deploy_files || exit 1
fi

ensure_proc || exit 1

# ---------- 4) doğrula ----------
for _ in $(seq 1 15); do serve_ok && break; sleep 1; done
if serve_ok; then
  ok ":$PORT → 200, Flutter build servis ediliyor"
else
  err ":$PORT doğrulanamadı — sudo pm2 logs petguardian --lines 40"
  exit 1
fi

# ---------- 5) otomatik güncelleme (cron) ----------
ME="$(readlink -f "$0")"
if ! crontab -l 2>/dev/null | grep -q 'gnc-pg-web'; then
  if ( crontab -l 2>/dev/null; \
       echo "*/15 * * * * /bin/bash $ME --sessiz >>$LOG 2>&1 # gnc-pg-web" ) | crontab -; then
    ok "cron kuruldu (15 dk'da bir web dalı kontrolü)"
  else
    warn "cron kurulamadı (elle ekleyin)"
  fi
else
  info "cron zaten kurulu"
fi

say ""
durum
