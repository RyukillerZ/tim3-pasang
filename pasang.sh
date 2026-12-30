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
# B8 D3: tim3-pasang dijalankan dalam sesi tmux `tim3-pasang` (SSH putus = kerja diteruskan; sambung semula:
#   tmux attach -t tim3-pasang). Sudah dalam tmux ($TMUX) = tiada sesi bersarang. TIM3_MULA_TMUX=0 = tanpa tmux.
# B8 D4: larian semula arahan sama: sesi tmux masih hidup -> disambung (bukan pemasang kedua); pemasangan sedia
#   ada -> tim3-pasang menawarkan Sambung / Semak (TIM3_MULA=1), bukan bermula dari kosong.
# ============================================================
# Seluruh skrip dalam main(), dipanggil pada baris terakhir: bash menghurai keseluruhan fail dahulu, jadi `curl | bash`
# tidak boleh dipotong separuh jalan, dan arahan anak tidak boleh "memakan" baki skrip dari stdin.
set -euo pipefail
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# @terbit: diisi oleh tools/tim3-terbit dalam fail awam SAHAJA (jangan isi dalam repo)
MULA_REPO="RyukillerZ/tim3-vpn"
MULA_CAWANGAN="l11-utama"
MULA_COMMIT="2069216a1eb09a5da2d3571c0cf89b1919d9646d"

SRC=/opt/tim3-src
KUNCI=/root/.ssh/tim3_deploy
KH=/root/.ssh/tim3_github_known_hosts
OS_RELEASE=/etc/os-release
# Ujian (tests/test_l11_b8.py): arahan palsu di hadapan PATH + laluan dalam folder ujian; tiada root diperlukan.
if [[ "${TIM3_MULA_UJI:-0}" == 1 ]]; then
  PATH="$TIM3_MULA_UJI_BIN:$PATH"; SRC="$TIM3_MULA_UJI_AKAR/opt/tim3-src"; KUNCI="$TIM3_MULA_UJI_AKAR/root/.ssh/tim3_deploy"
  KH="$TIM3_MULA_UJI_AKAR/root/.ssh/tim3_github_known_hosts"; OS_RELEASE="$TIM3_MULA_UJI_AKAR/etc/os-release"
fi
# Kunci hos github.com (https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints)
# SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU
GITHUB_ED25519='github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl'
ASK=""

die() { echo "tim3-mula: RALAT: $*" >&2; exit 1; }
# Paparan gaya tim3-pasang (B8 C/D2): 60 lajur, tanpa warna, ASCII jika locale bukan UTF-8
UI_GARIS="" UI_OK="OK"
ui_sedia() {
  local cm; cm="$(locale charmap 2>/dev/null || true)"
  if [[ "$cm" == UTF-8 ]]; then UI_GARIS="$(printf '─%.0s' {1..60})"; UI_OK="✓"; else UI_GARIS="$(printf -- '-%.0s' {1..60})"; fi
}
ui_skrin() { printf '\n%s\n%s\n%s\n\n' "$UI_GARIS" "$1" "$UI_GARIS" >&2; }
ui_teks() { printf '%s\n' "$*" | fold -s -w 60 | sed 's/ *$//' >&2; }
bantuan() { sed -n '2,24p' "${BASH_SOURCE[0]}" 2>/dev/null || echo "lihat docs/shin-s1.md §3"; }
tty_baca() {   # tty_baca <pemboleh> <prompt> [s=senyap]
  local __v=""
  [[ -r /dev/tty ]] || die "tiada terminal (/dev/tty) untuk soalan: jalankan dalam sesi SSH interaktif"
  if [[ "${3:-}" == s ]]; then read -r -s -p "$2" __v </dev/tty || die "input tamat"; echo >&2
  else read -r -p "$2" __v </dev/tty || die "input tamat"; fi
  printf -v "$1" '%s' "$__v"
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
# B8 D3: jalankan tim3-pasang dalam tmux (kecuali sudah dalam tmux / TIM3_MULA_TMUX=0 / tiada tmux / tiada terminal)
jalan_pasang() {
  export TIM3_MULA=1
  if [[ -z "${TMUX:-}" && "${TIM3_MULA_TMUX:-1}" != 0 && -r /dev/tty ]] && command -v tmux >/dev/null; then
    local c
    printf -v c '%q ' env TIM3_MULA=1 "$SRC/tools/tim3-pasang" pasang "${PASANG[@]}"
    c+="; echo; read -r -p 'Selesai. Tekan Enter untuk menutup sesi tmux... ' _ </dev/tty"
    ui_skrin "Pemasangan dalam tmux"
    ui_teks "Pemasangan berjalan dalam sesi tmux 'tim3-pasang'. Jika SSH terputus, kerja DITERUSKAN."
    ui_teks "Sambung semula: log masuk SSH sebagai root, kemudian taip:"
    ui_teks "  tmux attach -t tim3-pasang"
    ui_teks "(atau ulang arahan curl yang sama)"
    sleep "${TIM3_MULA_JEDA:-3}"
    exec tmux new-session -A -s tim3-pasang "$c" </dev/tty
  fi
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

  # B8 D4: sesi tim3-pasang masih berjalan (SSH terputus tadi) -> sambung semula SAHAJA; /opt/tim3-src TIDAK disentuh
  if [[ -z "${TMUX:-}" && "${TIM3_MULA_TMUX:-1}" != 0 ]] && command -v tmux >/dev/null && tmux has-session -t tim3-pasang 2>/dev/null; then
    ui_teks "Sesi pemasangan tim3-pasang SUDAH berjalan: menyambung semula (tiada pemasang kedua dimulakan)."
    exec tmux attach -t tim3-pasang </dev/tty
  fi
  DEBIAN_FRONTEND=noninteractive apt-get update -qq </dev/null
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends git openssh-client ca-certificates xz-utils tmux </dev/null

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
