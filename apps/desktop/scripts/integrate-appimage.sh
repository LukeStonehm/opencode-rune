#!/usr/bin/env bash
# Opt in to the same desktop entry the DEB and RPM install. Never run on application startup.
set -euo pipefail

image=$(realpath -e -- "${1:?usage: integrate-appimage.sh path/to/OpenCode-Rune.AppImage}")
[[ -f $image && -x $image ]] || { echo "The AppImage must be executable: $image" >&2; exit 1; }
bin=$HOME/.local/bin
data=${XDG_DATA_HOME:-$HOME/.local/share}
[[ $bin = /* && $data = /* ]] || { echo "HOME and the data directory must be absolute paths." >&2; exit 1; }
desktop=applications/opencode-rune.desktop
icon=icons/hicolor/512x512/apps/opencode-rune.png

# Even a Hidden=true entry (or a dangling symlink) may be a deliberate user override.
IFS=: read -ra system_data <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
for dir in "$data" "${system_data[@]}"; do
  if [[ $dir = /* && ( -e $dir/$desktop || -L $dir/$desktop ) ]]; then
    echo "Keeping existing desktop entry: $dir/$desktop. Nothing installed."
    exit 0
  fi
done

# Keep the packaged Exec=opencode-rune %u verbatim. No AppImage paths go through the
# desktop Exec parser; moving or renaming the downloaded image won't break the launcher.
if [[ :$PATH: != *":$bin:"* ]]; then
  echo "Add $bin to your desktop session's PATH before integrating the AppImage." >&2
  exit 1
fi
resolved=$(command -v opencode-rune || true)
if [[ -n $resolved && $resolved != "$bin/opencode-rune" ]]; then
  echo "Keeping existing executable: $resolved. Nothing installed." >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
"$image" --appimage-extract "usr/share/$desktop" >/dev/null
"$image" --appimage-extract "usr/share/$icon" >/dev/null
resources=$work/squashfs-root/usr/share
[[ -f $resources/$desktop && -f $resources/$icon ]] || { echo "Missing Rune launcher or icon in AppImage." >&2; exit 1; }

# Publish complete files without overwriting anything, including a file created concurrently.
# A retry after a partial install can reuse identical files it already installed.
install_once() (
  local src=$1 dest=$2 mode=$3
  mkdir -p -- "$(dirname -- "$dest")"
  local tmp
  tmp=$(mktemp -- "$(dirname -- "$dest")/.opencode-rune.XXXXXXXX")
  trap 'rm -f -- "$tmp"' EXIT
  install -m "$mode" -- "$src" "$tmp"
  if ! ln -T -- "$tmp" "$dest" 2>/dev/null; then
    [[ ! -L $dest && -f $dest && -r $dest ]] && cmp -s -- "$tmp" "$dest" && return 0
    echo "Could not install without overwriting $dest" >&2
    return 1
  fi
)

install_once "$image" "$bin/opencode-rune" 755
[[ -x $bin/opencode-rune ]] || { echo "Existing $bin/opencode-rune is not executable." >&2; exit 1; }
if [[ ! -e $data/$icon && ! -L $data/$icon ]]; then
  install_once "$resources/$icon" "$data/$icon" 644
fi
install_once "$resources/$desktop" "$data/$desktop" 644
echo "Installed $data/$desktop. Launch OpenCode (Rune) from your application menu."
