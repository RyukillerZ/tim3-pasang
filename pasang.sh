#!/usr/bin/env bash
# ============================================================
# tim3-mula — bootstrap AWAM installer TIM3 (L11-3, docs/l11.md 4.2, keputusan K1: B lalai + C --token).
# TIADA rahsia, TIADA nama repo, TIADA ID admin dalam fail ini: boleh diletak di hos awam dengan sha disemat.
#
#   tim3-mula --repo <pemilik>/<repo> --cawangan <cawangan> [--commit <sha40>] [--token] [-- <arg tim3-pasang>]
#
# Arahan satu baris (docs/shin-s1.md §3; SEMAK sha256 dahulu, kemudian semat commit yang disemak):
#   curl -fsSL <url>/tim3-mula -o /root/tim3-mula && echo "<sha256>  /root/tim3-mula" | sha256sum -c - && \
#     bash /root/tim3-mula --repo <pemilik>/<repo> --cawangan shin --commit <sha40> -- --profil shin --uji
# Bentuk paip juga berfungsi (soalan dibaca dari /dev/tty, bukan stdin):
#   curl -fsSL <url>/tim3-mula | bash -s -- --repo <pemilik>/<repo> --cawangan shin --commit <sha40> -- --profil shin
# Tanpa --profil, tim3-pasang bertanya profil (utama | shin) sebagai soalan pertama.
#
# B (lalai): deploy key ed25519 dijana di VPS (/root/.ssh/tim3_deploy). Kunci awam + cap jari dicetak; tambah di
#   GitHub -> repo -> Settings -> Deploy keys (BACA SAHAJA), kemudian tekan Enter. Kunci hos GitHub DISEMAT (tiada TOFU).
# C (--token): fine-grained PAT (Contents: read, satu repo) ditaip (tidak dipapar). Token hanya dalam ingatan proses
#   git melalui GIT_ASKPASS sementara; tidak ditulis ke .git/config atau cakera. Folder askpass DIPADAM sebelum exec.
#
# --commit: checkout TEPAT commit itu (detached) selepas fetch; ditolak jika tiada dalam cawangan.
# Selepas klon: /opt/tim3-src, kemudian exec /opt/tim3-src/tools/tim3-pasang pasang <arg tim3-pasang>
#
# B8 D1: fail AWAM dijana oleh tools/tim3-terbit <commit> (repo, cawangan, commit 40 aksara diisi dalam MULA_* di
#   bawah) supaya arahan menjadi:  curl -fsSL <url> | bash   (tanpa argumen, sebagai root). Argumen tetap
#   mengatasi nilai terbenam. Salinan dalam repo: MULA_* kosong (argumen --repo/--cawangan wajib seperti dahulu).
# B10 T1/T2: TIADA tmux (`curl | bash` memberi stdin paip dan tmux menolak /dev/tty). Soalan dibaca dari /dev/tty.
#   SSH terputus: ulang arahan yang sama. Kunci /run/tim3-pasang.lock (sama dengan tim3-pasang) memastikan
#   /opt/tim3-src tidak disentuh selagi larian lama masih berjalan; apt/dpkg terganggu dibaiki sendiri.
# B8 D4: pemasangan sedia ada -> tim3-pasang menawarkan Sambung / Semak (TIM3_MULA=1), bukan bermula dari kosong.
# ============================================================
# Seluruh skrip dalam main(), dipanggil pada baris terakhir: bash menghurai keseluruhan fail dahulu, jadi `curl | bash`
# tidak boleh dipotong separuh jalan, dan arahan anak tidak boleh "memakan" baki skrip dari stdin.
set -euo pipefail
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# @terbit: diisi oleh tools/tim3-terbit dalam fail awam SAHAJA (jangan isi dalam repo)
MULA_REPO="RyukillerZ/tim3-vpn"
MULA_CAWANGAN="l11-utama"
MULA_COMMIT="0942c50fa66495626abdf58f9b12e28e9dc4db6c"

SRC=/opt/tim3-src
KUNCI=/root/.ssh/tim3_deploy
KH=/root/.ssh/tim3_github_known_hosts
OS_RELEASE=/etc/os-release
AKAR=""                    # ujian sahaja: awalan laluan sistem (kunci larian, dpkg)
# Ujian (tests/test_l11_b8.py): arahan palsu di hadapan PATH + laluan dalam folder ujian; tiada root diperlukan.
if [[ "${TIM3_MULA_UJI:-0}" == 1 ]]; then
  PATH="$TIM3_MULA_UJI_BIN:$PATH"; SRC="$TIM3_MULA_UJI_AKAR/opt/tim3-src"; KUNCI="$TIM3_MULA_UJI_AKAR/root/.ssh/tim3_deploy"
  KH="$TIM3_MULA_UJI_AKAR/root/.ssh/tim3_github_known_hosts"; OS_RELEASE="$TIM3_MULA_UJI_AKAR/etc/os-release"; AKAR="$TIM3_MULA_UJI_AKAR"
fi
# Kunci hos github.com (https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints)
# SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU
GITHUB_ED25519='github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl'
ASK=""

die() { echo "tim3-mula: RALAT: $*" >&2; exit 1; }
# Paparan gaya tim3-pasang (B8 C/D2): 60 lajur, tanpa warna, ASCII jika locale bukan UTF-8
UI_GARIS="" UI_OK="OK" UI_X="X"
ui_sedia() {
  local cm; cm="$(locale charmap 2>/dev/null || true)"
  if [[ "$cm" == UTF-8 ]]; then UI_GARIS="$(printf '─%.0s' {1..60})"; UI_OK="✓" UI_X="✗"; else UI_GARIS="$(printf -- '-%.0s' {1..60})"; fi
}
ui_skrin() { printf '\n%s\n%s\n%s\n\n' "$UI_GARIS" "$1" "$UI_GARIS" >&2; }
ui_teks() { printf '%s\n' "$*" | fold -s -w 60 | sed 's/ *$//' >&2; }
bantuan() { sed -n '2,24p' "${BASH_SOURCE[0]}" 2>/dev/null || echo "lihat docs/shin-s1.md §3"; }
tty_baca() {   # tty_baca <pemboleh> <prompt> [s=senyap]
  local __v=""
  { : </dev/tty; } 2>/dev/null || die "tiada terminal (/dev/tty) untuk soalan: jalankan dalam sesi SSH interaktif"
  if [[ "${3:-}" == s ]]; then read -r -s -p "$2" __v </dev/tty || die "input tamat"; echo >&2
  else read -r -p "$2" __v </dev/tty || die "input tamat"; fi
  printf -v "$1" '%s' "$(tty_bersih "$__v")"
}
# B10 T3: terminal yang menghantar ^H untuk Backspace (MobaXterm): kernel hanya mengenal satu aksara padam, jadi ^H / ^?
# dan anak panah masuk ke dalam jawapan. Terapkan padam, buang jujukan ESC dan aksara kawalan.
tty_bersih() {
  local s="$1" o="" c; local re=$'^\e[[O][0-9;]*[A-Za-z~]'
  while [[ -n "$s" ]]; do
    if [[ "$s" =~ $re ]]; then s="${s:${#BASH_REMATCH[0]}}"; continue; fi
    c="${s:0:1}"; s="${s:1}"
    case "$c" in $'\b'|$'\x7f') o="${o%?}" ;; [[:cntrl:]]) ;; *) o+="$c" ;; esac
  done
  printf '%s' "$o"
}
askpass_bersih() {
  unset TIM3_MULA_TOKEN GIT_ASKPASS
  [[ -n "$ASK" && -d "$ASK" ]] || return 0
  rm -f -- "$ASK/askpass"; rmdir -- "$ASK" 2>/dev/null || true; ASK=""
}

# B8 D2: skrin deploy key (gaya C)
skrin_deploy_key() {
  local repo="$1" fp
  fp="$(ssh-keygen -lf "$KUNCI.pub" | awk '{print $2}')"
  ui_skrin "Deploy key GitHub (baca sahaja)"
  ui_teks "Server ini perlu izin BACA repo $repo untuk memuat turun kod pemasang. Tambah kunci di bawah sebagai deploy key."
  printf '\n' >&2
  ui_teks "Di mana nak cari:"
  ui_teks "  1. Buka pautan ini (log masuk sebagai pemilik repo):"
  printf '     https://github.com/%s/settings/keys/new\n' "$repo" >&2
  ui_teks "  2. Title: tim3-$(hostname -s 2>/dev/null || hostname)"
  ui_teks "  3. Key: salin SATU baris di bawah (bermula ssh-ed25519)."
  ui_teks "  4. JANGAN tanda 'Allow write access'."
  ui_teks "  5. Tekan Add key, kembali ke sini, kemudian Enter."
  printf '\n%s\n\n' "$(cat "$KUNCI.pub")" >&2
  ui_teks "Cap jari: $fp"
}
# B10 T2: kunci larian (fail yang sama dengan tim3-pasang) SEBELUM apt dan /opt/tim3-src disentuh. Fail menyimpan PID.
KUNCI_HAD=180 APT_HAD=300
if [[ "${TIM3_MULA_UJI:-0}" == 1 ]]; then KUNCI_HAD="${TIM3_MULA_UJI_HAD:-180}"; APT_HAD="${TIM3_MULA_UJI_HAD:-300}"; fi
kunci_larian() {
  local f="$AKAR/run/tim3-pasang.lock" p="" n=""
  mkdir -p "$AKAR/run"; exec 9>>"$f"
  if ! flock -n 9; then
    p="$(head -n1 "$f" 2>/dev/null || true)"; [[ "$p" =~ ^[0-9]+$ && -d "/proc/$p" ]] || p=""
    n="${p:+ (PID $p)}"
    ui_teks "Pemasang terdahulu masih berjalan$n. Jika SSH terputus tadi, ia sedang menghabiskan langkah terakhir. Menunggu sehingga $KUNCI_HAD saat..."
    if ! flock -w "$KUNCI_HAD" 9; then
      ui_teks "$UI_X Pemasang lain masih berjalan$n; tiada apa diubah. Jika ia sedang memasang, tunggu kemudian ulang arahan yang sama. Jika sesi lama itu tersekat pada soalan, hentikannya dengan: kill ${p:-<PID>}"
      exit 1
    fi
    ui_teks "$UI_OK Pemasang terdahulu sudah tamat; diteruskan."
  fi
  printf '%s\n' "$$" >"$f"
}
apt_pemegang() {   # PID pemegang kunci apt/dpkg (fcntl, /proc/locks); kosong = bebas
  local f i
  for f in /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock; do
    [[ -e "$AKAR$f" ]] || continue
    i="$(stat -c %i "$AKAR$f")"
    awk -v i="$i" '$2 != "->" && $4 == "WRITE" { n = split($6, a, ":"); if (a[n] == i) { print $5; exit } }' /proc/locks 2>/dev/null || true
  done | head -n1
}
apt_sedia() {      # tunggu kunci apt, baiki dpkg yang terputus di tengah (larian lama)
  local h t0=$SECONDS f rosak=0
  h="$(apt_pemegang)"
  [[ -z "$h" ]] || ui_teks "apt/dpkg sedang digunakan proses lain (PID $h $(cat "/proc/$h/comm" 2>/dev/null || true)). Menunggu sehingga $APT_HAD saat..."
  while [[ -n "$h" ]]; do
    (( SECONDS - t0 < APT_HAD )) || die "apt/dpkg masih digunakan (PID $h) selepas $APT_HAD saat. Tunggu ia selesai, kemudian ulang arahan yang sama"
    sleep 1; h="$(apt_pemegang)"
  done
  for f in "$AKAR"/var/lib/dpkg/updates/[0-9]*; do [[ -e "$f" ]] && rosak=1; done
  [[ -n "$(dpkg --audit 2>/dev/null || true)" ]] && rosak=1
  (( rosak )) || return 0
  ui_teks "Pemasangan pakej terdahulu terganggu; dibaiki (dpkg --configure -a)..."
  DEBIAN_FRONTEND=noninteractive dpkg --force-confdef --force-confold --configure -a >/dev/null </dev/null \
    || DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --fix-broken --no-install-recommends </dev/null \
    || die "dpkg tidak dapat dibaiki. Jalankan: dpkg --configure -a, baca ralatnya, kemudian ulang arahan yang sama"
}
# tim3-pasang membaca soalan dari /dev/tty sendiri; stdin (paip curl) ditutup
jalan_pasang() {
  export TIM3_MULA=1
  printf '\n' >&2
  ui_teks "Pemasangan bermula. Jika SSH terputus, jalankan semula arahan yang sama: peringkat yang siap dilangkau."
  exec "$SRC/tools/tim3-pasang" pasang "${PASANG[@]}" </dev/null
}

main() {
  local REPO="$MULA_REPO" CAW="$MULA_CAWANGAN" COMMIT="$MULA_COMMIT" TOKEN=0 PASANG=()
  ui_sedia
  if (( $# == 0 )) && [[ -z "$REPO" ]]; then bantuan; die "--repo dan --cawangan wajib (atau gunakan fail awam dari tools/tim3-terbit)"; fi
  while (( $# )); do
    case "$1" in
      --repo) REPO="${2:-}"; shift ;;
      --cawangan) CAW="${2:-}"; shift ;;
      --commit) COMMIT="${2:-}"; shift ;;
      --token) TOKEN=1 ;;
      --) shift; PASANG=("$@"); break ;;
      -h|--help) bantuan; exit 0 ;;
      *) die "pilihan tidak dikenali: $1 (arg tim3-pasang selepas --)" ;;
    esac
    shift
  done
  [[ $EUID -eq 0 || "${TIM3_MULA_UJI:-0}" == 1 ]] || die "perlu root (jalankan sebagai root: sudo -i, kemudian ulang arahan)"
  [[ "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "--repo <pemilik>/<repo> wajib"
  [[ "$CAW" =~ ^[A-Za-z0-9_./-]+$ ]] || die "--cawangan wajib"
  [[ -z "$COMMIT" || "$COMMIT" =~ ^[0-9a-f]{40}$ ]] || die "--commit mesti sha 40 aksara"
  [[ -n "$COMMIT" ]] || echo "tim3-mula: AMARAN: tiada --commit; HEAD cawangan $CAW akan digunakan tanpa semakan" >&2
  local ID="" VERSION_ID=""
  . "$OS_RELEASE"
  [[ "$ID" == debian && ( "$VERSION_ID" == 12 || "$VERSION_ID" == 13 ) ]] || die "perlu Debian 12 atau 13 (dikesan $ID $VERSION_ID)"

  kunci_larian
  apt_sedia
  DEBIAN_FRONTEND=noninteractive apt-get update -qq </dev/null
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends git openssh-client ca-certificates xz-utils \
    -o DPkg::Lock::Timeout=$APT_HAD </dev/null

  install -d -m 700 "$(dirname "$KUNCI")"
  printf '%s\n' "$GITHUB_ED25519" >"$KH"; chmod 644 "$KH"

  local URL T
  if (( TOKEN )); then
    URL="https://github.com/$REPO.git"
    tty_baca T "Token GitHub (fine-grained, Contents: read): " s
    [[ "$T" =~ ^(github_pat_|ghp_)[A-Za-z0-9_]{20,}$ ]] || die "bentuk token tidak dikenali"
    ASK="$(mktemp -d)"; chmod 700 "$ASK"
    printf '%s\n' '#!/bin/sh' 'case "$1" in Username*) echo x-access-token ;; *) printf "%s\n" "$TIM3_MULA_TOKEN" ;; esac' >"$ASK/askpass"
    chmod 700 "$ASK/askpass"
    export GIT_ASKPASS="$ASK/askpass" TIM3_MULA_TOKEN="$T" GIT_TERMINAL_PROMPT=0
    T=""
    trap askpass_bersih EXIT
  else
    URL="git@github.com:$REPO.git"
    [[ -f "$KUNCI" ]] || ssh-keygen -q -t ed25519 -N '' -C "tim3-deploy@$(hostname)" -f "$KUNCI" </dev/null
    export GIT_SSH_COMMAND="ssh -i $KUNCI -o IdentitiesOnly=yes -o UserKnownHostsFile=$KH -o GlobalKnownHostsFile=/dev/null -o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519"
    local n=0 _
    until git ls-remote -q "$URL" "refs/heads/$CAW" >/dev/null 2>&1 </dev/null; do
      n=$((n + 1)); (( n <= 10 )) || die "repo tidak dapat dicapai dengan deploy key (semak langkah di atas)"
      (( n == 1 )) && skrin_deploy_key "$REPO"
      (( n > 1 )) && ui_teks "Repo belum dapat dicapai. Pastikan kunci ditambah pada repo $REPO, kemudian cuba lagi."
      tty_baca _ "Tekan Enter selepas deploy key ditambah (cubaan $n/10)... "
    done
    printf '%s Repo %s dapat dicapai\n' "$UI_OK" "$REPO" >&2
  fi

  if [[ -d "$SRC/.git" ]]; then
    git -C "$SRC" fetch -q origin "+refs/heads/$CAW:refs/remotes/origin/$CAW" </dev/null
    git -C "$SRC" checkout -q -B "$CAW" "origin/$CAW"
  else
    [[ -e "$SRC" ]] && die "$SRC wujud tetapi bukan repo git"
    git clone -q --branch "$CAW" "$URL" "$SRC" </dev/null
  fi
  (( TOKEN )) || git -C "$SRC" config core.sshCommand "$GIT_SSH_COMMAND"
  # rilis-xray (binari Xray, peringkat 5) diambil sekarang: mod C tidak menyimpan token
  git -C "$SRC" fetch -q --depth 1 origin "+refs/heads/rilis-xray:refs/remotes/origin/rilis-xray" </dev/null \
    || die "gagal mengambil cawangan rilis-xray"
  if [[ -n "$COMMIT" ]]; then
    git -C "$SRC" merge-base --is-ancestor "$COMMIT" "origin/$CAW" 2>/dev/null \
      || die "commit $COMMIT tiada dalam cawangan $CAW"
    git -C "$SRC" checkout -q --detach "$COMMIT"
  fi
  local H; H="$(git -C "$SRC" rev-parse HEAD)"
  [[ -z "$COMMIT" || "$H" == "$COMMIT" ]] || die "HEAD $H != --commit $COMMIT"
  printf '%s Kod pemasang: %s\n  cawangan %s\n  commit %s\n' "$UI_OK" "$SRC" "$CAW" "$H" >&2
  askpass_bersih; trap - EXIT
  jalan_pasang
}

main "$@"
