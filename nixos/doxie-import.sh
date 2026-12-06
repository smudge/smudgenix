# Moves a Doxie Go's scans off its SD card (block device $1, e.g. sdb1) into
# a folder (DOXIE_INBOX, from the unit), each named by when it was scanned.
# A scan's only deleted from the card once its copy is on disk (synced) and
# matches it byte for byte; anything that fails stays on the card, for the
# next time it's plugged in.

dev=/dev/$1
inbox=$DOXIE_INBOX
note() { notify-send -a Doxie -i scanner "$@" || true; }
mountPoint() { { findmnt -nr -o TARGET -S "$dev" || true; } | head -n1; }

# The scans: images and PDFs, outside hidden folders (.Trashes, ...).
scans() {
  find "$mp" -mindepth 1 \
    \( -type d \( -name '.*' -o -name 'System Volume Information' \) -prune \) -o \
    \( -type f ! -name '._*' \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \
       -o -iname '*.pdf' -o -iname '*.tif' -o -iname '*.tiff' \) -print \)
}

mp=$(mountPoint)
mountedHere=false
if [ -z "$mp" ]; then
  # (UDisks may not have the new device yet.)
  for _ in $(seq 20); do
    udisksctl mount -b "$dev" --no-user-interaction >/dev/null 2>&1 && break
    sleep 0.5
  done
  mp=$(mountPoint)
  if [ -z "$mp" ]; then
    note "Couldn't open the Doxie's SD card" "Its scans are still on it."
    exit 1
  fi
  mountedHere=true
fi

done_() {
  # The scanner can't use its card while it's mounted.
  if $mountedHere; then
    sync -f "$mp/." || true
    udisksctl unmount -b "$dev" --no-user-interaction >/dev/null 2>&1 ||
      note "The Doxie's SD card is still in use" "Eject DOXIE before scanning again."
  fi
}

total=$(scans | wc -l)
if [ "$total" -eq 0 ]; then
  done_
  note "No new scans on the Doxie"
  exit 0
fi

mkdir -p "$inbox"
echo "Moving $total scans from $mp to $inbox"

# One scan: copied to a hidden temporary name, synced to disk and compared;
# then given its name with `ln`, which never replaces an existing file; then
# deleted from the card.
move() {
  local file=$1 name=$2 tmp="$inbox/.$2.part"
  cp --preserve=timestamps "$file" "$tmp" &&
    sync "$tmp" &&
    cmp -s "$file" "$tmp" &&
    ln "$tmp" "$inbox/$name" &&
    rm "$tmp" &&
    sync "$inbox" &&
    rm "$file"
}

# Named by when it was scanned (its modification time), e.g.
# 2026-12-06_143005.jpg, then _2, _3, ... for more in the same second. Oldest
# first (by name within a second), so those numbers follow the order of
# scanning.
ok=true
while IFS= read -r -d '' file; do
  ext=${file##*.}
  base=$(date -r "$file" +%Y-%m-%d_%H%M%S)
  name="$base.${ext,,}"
  n=1
  while [ -e "$inbox/$name" ]; do
    n=$((n + 1))
    name="${base}_$n.${ext,,}"
  done
  if ! move "$file" "$name"; then
    echo "Couldn't move $file (to $name): left on the card" >&2
    rm -f "$inbox/.$name.part"
    ok=false
  fi
done < <(scans | while IFS= read -r f; do
           printf '%s\t%s\0' "$(stat -c %Y "$f")" "$f"
         done | sort -z -t "$(printf '\t')" -k1,1n -k2 | cut -z -f2-)

left=$(scans | wc -l)
moved=$((total - left))
done_

shownAs=${inbox/#"$HOME"/\~}
if $ok && [ "$left" -eq 0 ]; then
  note "Moved $moved Doxie scans to $shownAs" \
    "The card's empty: safe to unplug, or scan again."
else
  note -u critical "Moved $moved of $total Doxie scans to $shownAs" \
    "Still on the card: $left (journalctl --user -u 'doxie-import@*' says why). Plug it in again to retry."
  exit 1
fi
