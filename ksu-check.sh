#!/data/data/com.termux/files/usr/bin/bash
# ksu-check.sh - ringkas cek yml vs BakaSU vs JackA1ltman (output pendek, tanpa ribuan baris)
# Pakai : bash ksu-check.sh [path-yml] [path-kernel-source]
# Butuh : pkg install git curl
# Hasil : ~/ksu-check/report.txt  (paste isinya ke Claude)

YML="${1:-}"
KDIR="${2:-}"
W="$HOME/ksu-check"
mkdir -p "$W" && cd "$W" || exit 1
R="$W/report.txt"
: > "$R"
say() { echo "$*" | tee -a "$R"; }
cap() { head -n "${1:-15}"; }

J="https://raw.githubusercontent.com/JackA1ltman/NonGKI_Kernel_Build_2nd/mainline/Patches"
FNS="sys_read stat faccessat execveat execveat_sucompat post_execveat_sucompat vfs_fstat input_handle_event sys_reboot setresuid"

say "=== 0. Unduh ==="
curl -fsSL "$J/Patch/susfs_patch_to_4.9.patch" -o p49.patch || say "[GAGAL] susfs_patch_to_4.9.patch"
curl -fsSL "$J/susfs_inline_hook_patches.sh" -o inline.sh || say "[GAGAL] susfs_inline_hook_patches.sh"
rm -rf bakasu
git clone -q --depth=1 https://github.com/Baka-SU/BakaSU bakasu || say "[GAGAL] clone BakaSU"
say "BakaSU commit : $(git -C bakasu log -1 --format='%h %ad' --date=short 2>/dev/null)"
for f in Patches/Patch/susfs_patch_to_4.9.patch Patches/susfs_inline_hook_patches.sh; do
  d=$(curl -fsSL "https://api.github.com/repos/JackA1ltman/NonGKI_Kernel_Build_2nd/commits?path=$f&per_page=1" 2>/dev/null | grep -m1 '"date"' | tr -d ' ",')
  say "JackA1ltman $(basename $f) terakhir commit: ${d:-tidak diketahui}"
done

say ""
say "=== 1. JackA1ltman inline script ==="
grep -m2 -E '^PATCH_LEVEL|^# 20' inline.sh | cap 3 | tee -a "$R"
say "-- signature/pemanggilan ksu_handle_* yang dipakai:"
grep -ho 'ksu_handle_[a-z_0-9]*([^)]*)' inline.sh | sort -u | cap 25 | tee -a "$R"

say ""
say "=== 2. susfs_patch_to_4.9.patch (ringkas) ==="
say "baris: $(wc -l < p49.patch)"
say "SUSFS_VERSION: $(grep -m1 -oE 'SUSFS_VERSION[^\n]*"v?[0-9.]+"' p49.patch)"
say "-- file yang disentuh:"
grep -E '^\+\+\+ b/' p49.patch | sed 's#+++ b/##' | cap 60 | tr '\n' ' ' | tee -a "$R"; echo | tee -a "$R"
say "-- simbol yang di-handle yml step 7 (jumlah kemunculan di patch):"
for s in susfs_is_inode_sus_kstat susfs_show_vfsmnt susfs_spoof_cmdline_or_bootconfig "obj-\$(CONFIG_KSU_SUSFS) += susfs.o" susfs_is_current_proc_no_su susfs_is_current_app_uid; do
  say "   $s : $(grep -cF -- "$s" p49.patch)"
done
say "-- apakah patch ikut memasang hook ksu_handle_* di file kernel? (baris +):"
grep -nE '^\+.*ksu_handle_' p49.patch | cap 10 | tee -a "$R"
say "-- hunk fs/stat.c: $(awk '/^\+\+\+ b\/fs\/stat.c/{f=1;next}/^\+\+\+ b\//{f=0}f&&/^@@/' p49.patch | wc -l) hunk"

say ""
say "=== 3. BakaSU: definisi hook vs extern di yml ==="
for fn in $FNS; do
  say "[ksu_handle_$fn]"
  d=$(grep -rnE "ksu_handle_${fn}\(" bakasu/kernel --include=*.c -A2 2>/dev/null | grep -v ';[[:space:]]*$' | cap 3 | tr -s ' \t' ' ')
  say "  BakaSU: ${d:-TIDAK ADA definisi}"
  if [ -n "$YML" ] && [ -f "$YML" ]; then
    y=$(grep -oE "ksu_handle_${fn}\([^\"]*" "$YML" | sort -u | cap 3 | tr '\n' '|')
    say "  YML   : ${y:-tidak ada}"
  fi
done
say "[simbol static_key / helper]"
for s in ksu_su_compat_enabled ksu_is_init_rc_hook_enabled ksu_is_input_hook_enabled susfs_is_sdcard_android_data_not_decrypted __ksu_is_allow_uid_for_current; do
  say "  $s : $(grep -rlw "$s" bakasu/kernel 2>/dev/null | wc -l) file di BakaSU | $( [ -f "$YML" ] && grep -cw "$s" "$YML" || echo -) kali di yml"
done

say ""
say "=== 4. BakaSU Kconfig vs add_config di yml ==="
K=$(find bakasu/kernel -maxdepth 2 -name Kconfig | head -1)
say "Kconfig: $K"
grep -nE '^\s*(config|choice|prompt)\s' "$K" 2>/dev/null | grep -iE 'HOOK|SUSFS' | cap 40 | tee -a "$R"
if [ -f "$YML" ]; then
  say "-- opsi di yml yang TIDAK ada di Kconfig BakaSU:"
  for c in $(grep -oE 'add_config CONFIG_KSU[A-Z_0-9]*' "$YML" | awk '{print $2}' | sed 's/^CONFIG_//' | sort -u); do
    grep -rqE "config $c\b" bakasu/kernel --include=Kconfig* || say "   MISSING: CONFIG_$c"
  done
  say "-- opsi SUSFS di Kconfig BakaSU yang tidak di-set yml:"
  for c in $(grep -hoE '^config KSU_SUSFS[A-Z_0-9]*' "$K" 2>/dev/null | awk '{print $2}' | sort -u); do
    grep -q "CONFIG_$c " "$YML" || say "   belum di-set: CONFIG_$c"
  done
fi

say ""
say "=== 5. Cek hook BakaSU (inline_hook_check) vs loop di yml ==="
grep -rn "susfs_inline" bakasu --include=*.mk --include=Makefile --include=*.sh 2>/dev/null | cap 12 | tr -s ' \t' ' ' | tee -a "$R"
[ -f "$YML" ] && say "yml loop: $(grep -m1 'for h in' "$YML" | sed 's/^ *//')"
say "-- static_export_check / KALLSYMS_ALL:"
grep -rn "KALLSYMS_ALL" bakasu/kernel 2>/dev/null | cap 4 | tr -s ' \t' ' ' | tee -a "$R"

if [ -n "$KDIR" ] && [ -d "$KDIR" ]; then
  say ""
  say "=== 6. Dry-run patch 4.9 di $KDIR ==="
  (cd "$KDIR" && patch -p1 -F3 --dry-run < "$W/p49.patch" 2>&1 | grep -E 'FAILED|with fuzz|^patching file' | awk '/^patching file/{f=$3} /FAILED|fuzz/{print f": "$0}' | cap 30) | tee -a "$R"
fi

say ""
say "Selesai. Paste isi $R ke Claude."
