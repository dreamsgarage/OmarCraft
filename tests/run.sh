#!/bin/bash

# Offline tests for bin/omarcraft. Nothing here touches the network, the package database or the real
# Omarchy config: HOME and the XDG dirs point at a temporary folder, and every external command the
# script calls is a stub on PATH that records what it was asked to do.
#
#   bash tests/run.sh

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The real node binary, found before HOME and the XDG dirs point at the test folder: on Omarchy `node` is a
# mise shim, which refuses to run without the user's mise trust records (2026-11-10).
NODE_BIN=$(mise which node 2>/dev/null || command -v node 2>/dev/null || true)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CACHE_HOME="$TMP/cache" XDG_STATE_HOME="$TMP/state" XDG_DATA_HOME="$TMP/data"
export XDG_CONFIG_HOME="$TMP/config"
mkdir -p "$HOME" "$TMP/bin" "$TMP/log"

# --- stubs --------------------------------------------------------------------------------------

stub() {
  # stub <name> <exit code> [stdout]: records its argv to $TMP/log/<name>
  printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"%s/log/%s"\n%s\nexit %s\n' "$TMP" "$1" "${3:+printf '%s\\n' \"$3\"}" "$2" >"$TMP/bin/$1"
  chmod +x "$TMP/bin/$1"
}
stub curl 7                                   # any network call fails loudly
# omarchy-shell: records its calls; `shell listShellConfig` answers with the config file, as the shell
# does once it applied a change. $TMP/shell-lag N makes it answer the previous content N times first.
cat >"$TMP/bin/omarchy-shell" <<STUB
#!/bin/bash
printf '%s\\n' "\$*" >>"$TMP/log/omarchy-shell"
if [[ \$1 == shell && \$2 == listShellConfig ]]; then
  lag=\$(cat "$TMP/shell-lag" 2>/dev/null || echo 0)
  if (( lag > 0 )); then echo \$(( lag - 1 )) >"$TMP/shell-lag"; cat "$TMP/shell-previous" 2>/dev/null; exit 0; fi
  cat "$TMP/config/omarchy/shell.json" 2>/dev/null
fi
exit 0
STUB
chmod +x "$TMP/bin/omarchy-shell"
stub omarchy-menu 0
stub omarchy-notification-send 0
stub omarchy-pkg-aur-add 0
stub omarchy-pkg-drop 0
stub yay 0
stub omarchy-launch-floating-terminal-with-presentation 0
stub setsid 0                                 # detached refreshes are recorded, never run
# gsettings, for Planify's one setting: its value is $TMP/planify-setting; without that file Planify's settings
# are not on the system. $TMP/gsettings-deaf: writes are lost and still exit 0, as without a session bus. The
# real one is never reached: it would write the settings of whoever runs the tests, HOME or not.
cat >"$TMP/bin/gsettings" <<STUB
#!/bin/bash
printf '%s\\n' "\$*" >>"$TMP/log/gsettings"
[[ \$2 == io.github.alainm23.planify && \$3 == dismissed-update-version && -f "$TMP/planify-setting" ]] || { echo "No such schema" >&2; exit 1; }
case "\$1" in
  get) printf "'%s'\\n" "\$(cat "$TMP/planify-setting")" ;;
  set) [[ -f "$TMP/gsettings-deaf" ]] || { v=\${4#\\'}; printf '%s' "\${v%\\'}" >"$TMP/planify-setting"; } ;;
  reset) [[ -f "$TMP/gsettings-deaf" ]] || : >"$TMP/planify-setting" ;;
esac
exit 0
STUB
chmod +x "$TMP/bin/gsettings"
# pacman, answering the way the real one does (a fake that answers differently once hid a bug: 0.5.3), from
# two files the tests edit: $TMP/installed, what -Q prints ("name version"), and $TMP/sync-db, the
# configured repos' packages in repo order ("repo name version"). -Si takes any number of names and
# prints an entry for each repo that ships one, Repository first; for a name no repo ships it prints
# "error: package 'x' was not found" on stderr and exits 1. Field names are translated unless LC_ALL=C,
# as pacman's are. -Qm prints the installed packages no repo ships, with their versions. Anything else
# lists the installed packages. Typesetter and Planify come from the Arch repos, wordcraft-bin from
# Omarchy's repo; the other Craft apps are AUR packages.
cat >"$TMP/bin/pacman" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/pacman"
case "\$1" in
  -Si)
    shift; db="$TMP/sync-db"
    if [[ \${1:-} == --dbpath ]]; then db="\$2/fake-sync-db"; shift 2; fi
    [[ \${1:-} == -- ]] && shift
    if [[ \${LC_ALL:-} == C ]]; then r=Repository n=Name v=Version; else r=Repositorio n=Nombre v=Versión; fi
    rc=0
    for pkg in "\$@"; do
      found=0
      while read -r repo name version; do
        [[ \$name == "\$pkg" ]] || continue
        found=1
        printf '%-15s : %s\n%-15s : %s\n%-15s : %s\n%-15s : %s\n\n' "\$r" "\$repo" "\$n" "\$name" "\$v" "\$version" \
          Description "An app: with a colon"
      done < <(cat "\$db" 2>/dev/null)
      (( found )) || { echo "error: package '\$pkg' was not found" >&2; rc=1; }
    done
    exit \$rc ;;
  -Sp)
    # What installing the named packages would download, as pacman prints it with --print-format '%n %l':
    # from the private copy with --dbpath, skipping current ones with --needed, plus what $TMP/fresh-deps
    # ("pkg dep") says the install would also need. Addresses: https://pkgs.example/<repo>, or \$FAKE_PKG_URL.
    shift; db="$TMP/sync-db"; needed=0
    while (( \$# > 0 )); do
      case "\$1" in
        --dbpath) db="\$2/fake-sync-db"; shift 2 ;;
        --cachedir|--print-format) shift 2 ;;
        --needed) needed=1; shift ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    for pkg in "\$@"; do
      line=\$(awk -v p="\$pkg" '\$2 == p { print; exit }' "\$db" 2>/dev/null)
      [[ -n \$line ]] || { echo "error: target not found: \$pkg" >&2; exit 1; }
      read -r repo name version <<<"\$line"
      inst=\$(awk -v p="\$pkg" '\$1 == p { print \$2 }' "$TMP/installed")
      if (( needed )) && [[ -n \$inst ]] && (( \$(vercmp "\$inst" "\$version") >= 0 )); then continue; fi
      echo "\$name \${FAKE_PKG_URL:-https://pkgs.example/\$repo}/\$name-\$version-x86_64.pkg.tar.zst"
      awk -v p="\$pkg" '\$1 == p { print \$2 " https://pkgs.example/extra/" \$2 "-1-1-x86_64.pkg.tar.zst" }' "$TMP/fresh-deps" 2>/dev/null
    done
    exit 0 ;;
  -Q)
    # -Q with names: "name version" for each installed one; "error: package 'x' was not found" on stderr
    # and exit 1 for any other. Without names it lists every installed package, like the default below.
    shift; [[ \${1:-} == -- ]] && shift
    (( \$# == 0 )) && { cat "$TMP/installed"; exit 0; }
    rc=0
    for pkg in "\$@"; do
      line=\$(awk -v p="\$pkg" '\$1 == p { print; exit }' "$TMP/installed")
      if [[ -n \$line ]]; then echo "\$line"; else echo "error: package '\$pkg' was not found" >&2; rc=1; fi
    done
    exit \$rc ;;
  -Qm)
    while read -r name version; do
      awk -v p="\$name" '\$2 == p { f = 1 } END { exit !f }' "$TMP/sync-db" || echo "\$name \$version"
    done <"$TMP/installed"
    exit 0 ;;
esac
cat "$TMP/installed"
STUB
chmod +x "$TMP/bin/pacman"
printf 'photocraft-bin 0.8.0-1\nwordcraft-bin 1.0.0-1\nfilmcraft 1.0.0-1\ntypesetter 0.15.2-1\nother 1.0-1\n' >"$TMP/installed"
printf 'omarchy wordcraft-bin 1.0.0-1\nextra typesetter 0.16-1\nextra planify 1.0.0-1\n' >"$TMP/sync-db"
cp "$TMP/sync-db" "$TMP/fresh-db"
# checkupdates, as pacman-contrib's: it refreshes a private copy of the package lists in $CHECKUPDATES_DB
# (here: copies $TMP/fresh-db, the repos as they are now, into it), prints "name old -> new" for each
# installed package with a newer build, exits 0 when it listed any and 2 when none, and 1 when it failed
# ($TMP/checkupdates-fail). The real one is never reached: this stub comes first on PATH.
cat >"$TMP/bin/checkupdates" <<STUB
#!/bin/bash
printf '%s|%s\n' "\$*" "\${CHECKUPDATES_DB:-}" >>"$TMP/log/checkupdates"
# A failed refresh can leave the copy broken: here it is emptied, so whatever reads it after a failure
# reads nothing.
# A mirror that keeps a transfer alive for ever ($TMP/checkupdates-slow): the run only ends when stopped.
[[ -f "$TMP/checkupdates-slow" ]] && sleep 60
[[ -f "$TMP/checkupdates-fail" ]] && { [[ -d \${CHECKUPDATES_DB:-/nonexistent} ]] && : >"\$CHECKUPDATES_DB/fake-sync-db"; exit 1; }
mkdir -p "\$CHECKUPDATES_DB" && cp "$TMP/fresh-db" "\$CHECKUPDATES_DB/fake-sync-db" || exit 1
n=0
while read -r name version; do
  new=\$(awk -v p="\$name" '\$2 == p { print \$3; exit }' "$TMP/fresh-db")
  if [[ -n \$new && \$new != "\$version" ]] && (( \$(vercmp "\$version" "\$new") < 0 )); then echo "\$name \$version -> \$new"; n=\$((n + 1)); fi
done <"$TMP/installed"
(( n > 0 )) && exit 0 || exit 2
STUB
chmod +x "$TMP/bin/checkupdates"
# pacman-conf, with the signature levels of a stock Omarchy pacman.conf (SigLevel Required; RemoteFileSigLevel
# unset, so it defaults to SigLevel); $TMP/remote-siglevel sets RemoteFileSigLevel.
cat >"$TMP/bin/pacman-conf" <<STUB
#!/bin/bash
case "\$1" in
  SigLevel) printf 'PackageRequired\nPackageTrustedOnly\nDatabaseOptional\nDatabaseTrustedOnly\n' ;;
  RemoteFileSigLevel) cat "$TMP/remote-siglevel" 2>/dev/null ;;
esac
exit 0
STUB
chmod +x "$TMP/bin/pacman-conf"
: >"$TMP/fresh-deps"
# The sync databases and pacman.conf the script stats to know whether the repos changed.
mkdir -p "$TMP/sync"; : >"$TMP/sync/omarchy.db"; : >"$TMP/sync/extra.db"; : >"$TMP/pacman.conf"
stub omarchy-pkg-add 0
stub omarchy-update 0
export PATH="$TMP/bin:$PATH"

calls() { cat "$TMP/log/$1" 2>/dev/null; }
reset_log() { rm -f "$TMP/log/$1"; }
# A new run's view of the repos (what a fresh process would load).
resync_memo() { SYNC_LOADED=0; SYNC_REPO=(); SYNC_VERSION=(); LATEST_LOADED=0; LATEST_VERSION=(); }
# The repos now ship exactly these ("repo name version"), as after a sync: the system's lists change on
# disk, and a check of the repos as they are now (checkupdates) would see the same. Tests that need the
# repos ahead of the system's lists write $TMP/fresh-db after this.
sync_db() { printf '%s\n' "$@" >"$TMP/sync-db"; cp "$TMP/sync-db" "$TMP/fresh-db"; printf x >>"$TMP/sync/omarchy.db"; resync_memo; }
# These packages are installed now ("name version").
installed_now() { printf '%s\n' "$@" >"$TMP/installed"; INSTALLED_LOADED=0; INSTALLED=(); }

# shellcheck source=../bin/omarcraft
source "$ROOT/bin/omarcraft"
PACMAN_SYNC_DIR="$TMP/sync"
PACMAN_CONF="$TMP/pacman.conf"
# The tests up to the 0.5.7 section describe 0.5.4 to 0.5.6, where an app a repo ships follows the repo:
# they run with that code switched on, to show it is kept unchanged. The 0.5.7 section switches it off,
# as the release ships.
FOLLOW_APP_REPOS=1

# Nothing the script touches may be real: every path it writes or deletes must point into the test
# folder, or the suite stops before any test.
for var in CACHE_DIR STATE_DIR DATA_HOME MENU_FILE LEGACY_VIKUNJA_DIR LEGACY_VIKUNJA_ENTRY LEGACY_VIKUNJA_PID \
  SYNC_CACHE CATALOG_FORMAT_FILE PACMAN_SYNC_DIR PACMAN_CONF REPO_DB REPO_LATEST LIST_PROBLEM LIST_READ \
  LEGACY_PARSE_FAILED QUIET_FILE QUIET_LOCK QUIET_PLANIFY; do
  [[ ${!var} == "$TMP"/* ]] || { echo "refusing to run: $var=${!var} is outside $TMP" >&2; exit 2; }
done
set +e

# ArtCraft's list is used only when ArtCraft's key signed it (0.7). The suite has a key of its own, made here
# and gone with the test folder, in place of the pinned one: sign_list FILE writes FILE.sig the way ArtCraft
# publishes it (base64 of the 64 bytes, one line). A curl stub then serves both, at the list's two addresses.
ARTCRAFT_PUBLIC_KEY=$CATALOG_PUBLIC_KEY
openssl genpkey -algorithm ed25519 -out "$TMP/list-key.pem" 2>/dev/null
CATALOG_PUBLIC_KEY=$(openssl pkey -in "$TMP/list-key.pem" -pubout 2>/dev/null)
sign_list() {
  openssl pkeyutl -sign -inkey "$TMP/list-key.pem" -rawin -in "$1" -out "$1.rawsig" 2>/dev/null
  { base64 -w0 "$1.rawsig"; echo; } >"$1.sig"
  rm -f "$1.rawsig"
}
# A curl that serves ArtCraft's list from $TMP/upstream.toml and its signature from $TMP/upstream.toml.sig,
# and the AUR's answer from $TMP/aur.json. $TMP/list-rc, sig-rc and aur-rc, when they hold a number other
# than 0, make that download end with it instead, as curl does (22: the server answered with an error; 7 and
# 28: no answer).
serve_list() {
  cat >"$TMP/bin/curl" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/curl"
part=aur file="$TMP/aur.json"
case "\$*" in
  *launcher-catalog.toml.sig*) part=sig file="$TMP/upstream.toml.sig" ;;
  *launcher-catalog.toml*) part=list file="$TMP/upstream.toml" ;;
esac
rc=\$(cat "$TMP/\$part-rc" 2>/dev/null || echo 0)
(( rc == 0 )) || exit "\$rc"
cat "\$file"
STUB
  chmod +x "$TMP/bin/curl"
  rm -f "$TMP/list-rc" "$TMP/sig-rc" "$TMP/aur-rc"
}
# The next check reads ArtCraft's list, whenever it was last read (it is read once a day): its last read is
# made old. The file stays: it is what says the cache holds a list ArtCraft signed (0.7.1).
list_due() { if [[ -f $LIST_READ ]]; then touch -d '-2 days' "$LIST_READ"; fi; }
# The cache holds a list ArtCraft signed, as a read of one leaves it: what an app that does not come with
# OmarCraft needs to stay in it. never_signed: no such list was ever read (0.6.7 and earlier, a first run).
signed_cache() { touch "$LIST_READ"; }
never_signed() { rm -f "$LIST_READ"; }
problem() { cut -f1 "$LIST_PROBLEM" 2>/dev/null; }

passed=0
failed=0
ok() { passed=$((passed + 1)); echo "ok   $1"; }
fail() { failed=$((failed + 1)); echo "FAIL $1${2:+: $2}"; }
expect_eq() { if [[ $2 == "$3" ]]; then ok "$1"; else fail "$1" "expected [$3], got [$2]"; fi; }
expect_true() { if eval "$2"; then ok "$1"; else fail "$1" "$2"; fi; }

parse_menu_jsonc() {
  sed -E '/^[[:space:]]*\/\//d' "$1" | perl -0pe 's/,(\s*[}\]])/$1/g' | jq -e . >/dev/null
}

# --- catalog parser: ArtCraft's catalog.toml (2026-11-11 on) ----------------------------------------

parsed=$(parse_upstream_catalog <"$ROOT/tests/fixtures/catalog-2026-11-22.toml")
expect_eq "parser reads ArtCraft's list: all 19 apps" "$(wc -l <<<"$parsed")" "19"
expect_eq "an app with its colours, group suite" "$(head -1 <<<"$parsed")" \
  $'photocraft\tPhotoCraft\tImage editing\tsuite\t#2f7bf5\t#1a5bc4\t#7fb0ff'
expect_eq "an id with a hyphen (Craft Anything)" "$(grep '^craft-anything' <<<"$parsed")" \
  $'craft-anything\tCraft Anything\tFind out how any software works, then craft your own\tsuite\t#4e7bfb\t#1659c4\t#74aaff'
expect_eq "the community apps (SolidCraft, MailCraft)" "$(awk -F'\t' '$4 == "community" { print $1 }' <<<"$parsed" | tr '\n' ' ')" \
  "solidcraft mailcraft "
expect_eq "the apps of 2026-11-10 are read (AniCraft, MailCraft)" "$(grep '^anicraft\|^mailcraft' <<<"$parsed" | cut -f1-4 | tr '\t\n' '| ')" \
  "anicraft|AniCraft|2D vector animation|suite mailcraft|MailCraft|Mail, calendar and contacts|community "
# 0.7: the list as getartcraft.com serves it since 2026-11-27 (same entries, with release tables after them).
parsed07=$(parse_upstream_catalog <"$ROOT/tests/fixtures/launcher-catalog-2026-12-06.toml")
expect_eq "0.7: parser reads the list of 2026-12-06: all 22 apps" "$(wc -l <<<"$parsed07")" "22"
expect_eq "0.7: the three apps ArtCraft added (StencilCraft, LoopCraft; NoteCraft, a community app)" \
  "$(grep '^stencilcraft\|^loopcraft\|^notecraft' <<<"$parsed07" | cut -f1,2,4 | tr '\t\n' '| ')" \
  "stencilcraft|StencilCraft|suite loopcraft|LoopCraft|suite notecraft|NoteCraft|community "
expect_eq "parser matches the built-in catalog" "$parsed07" "$BUILTIN_CATALOG"
expect_eq "0.7: the list of 2026-11-22 holds nothing the built-in list lacks or says otherwise" \
  "$(grep -vxF -f <(printf '%s\n' "$BUILTIN_CATALOG") <<<"$parsed" | wc -l)" "0"
toml_app() { printf '[[apps]]\nid = "%s"\nname = "%s"\ntagline = "%s"\nkind = "%s"\ncolor = [1, 2, 3]\nink_light = [4, 5, 6]\nink_dark = [7, 8, 9]\n' "$@"; }
expect_eq "only an entry's own keys count, never its sub-tables', which come after them" \
  "$( { toml_app x-craft X Tag official; printf '[apps.details]\nname = "Not this"\n[[apps.details.features]]\ntitle = "t"\nid = "nope"\n'; } | parse_upstream_catalog)" \
  $'x-craft\tX\tTag\tsuite\t#010203\t#040506\t#070809'
expect_eq "escaped quotes and backslashes are read; a comment may follow a value" \
  "$(printf '[[apps]]\nid = "y-craft" # the id\nname = "Y \\"Pro\\""\ntagline = "A\\\\B"\nkind = "official"\ncolor = [1, 2, 3] # rgb\nink_light = [4,5,6]\nink_dark = [ 7, 8, 9 ]\n' | parse_upstream_catalog | cut -f1-3)" \
  $'y-craft\tY "Pro"\tA\\B'
expect_eq "an entry of another kind is left out" "$(toml_app z-craft Z Tag partner | parse_upstream_catalog | wc -l)" "0"
expect_eq "so is one missing a colour, or with a number over 255" \
  "$( { toml_app a-craft A Tag official | grep -v '^ink_dark'; toml_app b-craft B Tag official | sed 's/\[7, 8, 9\]/[7, 8, 256]/'; } | parse_upstream_catalog | wc -l)" "0"
expect_eq "and one with a value written another way (a literal string)" \
  "$(toml_app c-craft C Tag official | sed "s/^name = \"C\"/name = 'C'/" | parse_upstream_catalog | wc -l)" "0"
expect_eq "the Rust list of before 2026-11-11 reads as no app (so it is reported, not used)" \
  "$(printf 'pub const SUITE: [CraftApp; 1] = [\n    app("x-craft", "X", "T", [[0x01, 0x02, 0x03], [0x04, 0x05, 0x06], [0x07, 0x08, 0x09]], "a/b"),\n];\n' | parse_upstream_catalog | wc -l)" "0"

# --- first run: no cache, no network ------------------------------------------------------------

ensure_cache
expect_true "first run writes the built-in catalog without versions" "[[ \$(cut -f5 '$CATALOG' | sort -u) == '' ]]"
expect_eq "cache has the full column set" "$(awk -F'\t' '{print NF}' "$CATALOG" | sort -u)" "8"
expect_eq "first run marks every app as seen" "$(wc -l <"$SEEN")" "25"
expect_true "built-in catalog carries the extras" "grep -q '^memospot' \"$CATALOG\""
expect_eq "first run made no network call" "$(calls curl | wc -l)" "0"
catalog_fresh && fail "first-run cache is stale so versions are fetched at once" || ok "first-run cache is stale so versions are fetched at once"
expect_eq "first-run state keeps empty AUR versions empty (no column shift)" "$(state | jq -r '[.apps[] | select(.kind == "aur") | .aurVersion] | unique | join(",")')" ""
expect_eq "while a repo tool shows its repo's version at once" "$(state | jq -r '.apps[] | select(.id=="typesetter") | .aurVersion')" "0.16-1"
expect_eq "first-run state carries the colours" "$(state | jq -r '.apps[] | select(.id=="photocraft") | .color')" "#2f7bf5"

# --- groups and ids ----------------------------------------------------------------------------

expect_eq "office group" "$(for i in wordcraft deckcraft gridcraft pdfcraft photocraft; do group_for $i; echo; done | tr '\n' ' ')" "office office office office creative "
expect_eq "Memospot is in Office now (Notes merged)" "$(group_for memospot)" "office"
expect_eq "3D Art group" "$(for i in cadcraft solidcraft texturecraft materialcraft; do group_for $i; echo; done | tr '\n' ' ')" "3d 3d 3d 3d "
expect_eq "Craft Anything stands alone" "$(group_for craft-anything)" "solo"
expect_eq "MailCraft is Office (the author, 2026-11-10)" "$(group_for mailcraft)" "office"
expect_eq "0.7: NoteCraft is Office; StencilCraft and LoopCraft are Creative, like any new ArtCraft app" \
  "$(for i in notecraft stencilcraft loopcraft; do group_for $i; echo; done | tr '\n' ' ')" "office creative creative "
expect_eq "0.7: each has a glyph of its own; NoteCraft's desktop id is its publisher's" \
  "$(for i in notecraft stencilcraft loopcraft; do [[ $(app_icon $i) != "$ICON_ARTCRAFT" ]] && printf y; done)|$(desktop_id_for stencilcraft)|$(desktop_id_for notecraft)" \
  "yyy|ai.storyteller.stencilcraft|com.alientechsoftware.notecraft"
expect_eq "a Craft app no list names is Creative" "$(group_for brushcraft)" "creative"
expect_eq "desktop ids of the new apps (SolidCraft has its own publisher)" \
  "$(for i in solidcraft texturecraft materialcraft craft-anything; do desktop_id_for $i; echo; done | tr '\n' ' ')" \
  "io.tangencylabs.solidcraft ai.storyteller.texturecraft ai.storyteller.materialcraft ai.storyteller.craft-anything "
expect_eq "0.5.9: AniCraft, which no list names, is Creative" "$(group_for anicraft)" "creative"
expect_eq "0.5.9: desktop ids of MailCraft (its own publisher) and AniCraft" \
  "$(for i in mailcraft anicraft; do desktop_id_for $i; echo; done | tr '\n' ' ')" "io.github.billsecond.mailcraft ai.storyteller.anicraft "
( valid_id "photocraft" ) 2>/dev/null && ok "valid id accepted" || fail "valid id accepted"
( valid_id 'x;rm -rf' ) 2>/dev/null && fail "unsafe id rejected" || ok "unsafe id rejected"
( known_id 'photocraft-git' ) 2>/dev/null && fail "id outside the catalog rejected" || ok "id outside the catalog rejected"
( group_ids bogus ) 2>/dev/null && fail "unknown group rejected" || ok "unknown group rejected"

# An older cache layout (five columns) is migrated and keeps its versions.
printf 'photocraft\tPhotoCraft\tImage editing\tclassic\t0.5.0-1\n' >"$CATALOG"
ensure_cache
expect_eq "old cache layout is migrated" "$(awk -F'\t' '{print NF}' "$CATALOG" | sort -u)" "8"
expect_eq "migration keeps known versions" "$(awk -F'\t' '$1=="photocraft"{print $5}' "$CATALOG")" "0.5.0-1"

# A cache from an older version lacks a tool this version knows: it is added and the cache made stale.
grep -v "^memospot" "$CATALOG" >"$CATALOG.tmp" && mv "$CATALOG.tmp" "$CATALOG" && touch "$CATALOG"
ensure_cache
expect_true "a missing built-in tool is added to an existing cache" "grep -q '^memospot' \"$CATALOG\""
catalog_fresh && fail "the cache is made stale so the version is fetched soon" || ok "the cache is made stale so the version is fetched soon"

# A cache that still lists a tool this version dropped (e.g. KolourPaint): it is pruned, keeping other
# versions, and a prune alone does not make a fresh cache stale.
printf 'kolourpaint	KolourPaint	Quick paint	extra	26.08.2-1	#ac4b37	#8a3626	#e9806a
' >>"$CATALOG"
touch "$CATALOG"
before_photo=$(awk -F'	' '$1=="photocraft"{print $5}' "$CATALOG")
ensure_cache
expect_true "a tool this version no longer knows is pruned from the cache" "! grep -q '^kolourpaint' \"$CATALOG\""
expect_eq "pruning keeps the other tools' versions" "$(awk -F'\t' '$1=="photocraft"{print $5}' "$CATALOG")" "$before_photo"
expect_true "a prune alone leaves a fresh cache fresh" "catalog_fresh"
# An unknown Craft app (upstream group classic/new) must be kept: upstream may list more than the
# built-in fallback, and only tools beyond ArtCraft (group extra) are ever dropped here.
printf 'brushcraft	BrushCraft	Future Craft app	new	1.2.3-1	#111111	#222222	#333333
' >>"$CATALOG"
touch "$CATALOG"
# 0.7.1 (the marketplace review of 0.7.0, #17199): no list ArtCraft signed was ever read here, so nothing vouches
# for that row. The cache is brought back to the list that comes with OmarCraft, and the app reaches no command.
never_signed
ensure_cache
expect_true "0.7.1: without a signed list in the cache, an app OmarCraft does not come with is dropped" "! grep -q '^brushcraft' \"$CATALOG\""
expect_eq "0.7.1: the cache is then the bundled list, row for row" "$(cut -f1-4,6-8 "$CATALOG")" "$(builtin_rows)"
expect_true "0.7.1: that alone leaves a fresh cache fresh" "catalog_fresh"
( known_id brushcraft ) 2>/dev/null && fail "0.7.1: and the app is unknown to every command" || ok "0.7.1: and the app is unknown to every command"
awk -F'\t' -v OFS='\t' '$1 == "photocraft" { $2 = "Not PhotoCraft"; $6 = "#000000" } { print }' "$CATALOG" >"$CATALOG.t" && mv "$CATALOG.t" "$CATALOG"
ensure_cache
expect_eq "0.7.1: a name or a colour an unsigned list left goes back to the bundled one, the version stays" \
  "$(awk -F'\t' '$1 == "photocraft" { print $2 "|" $5 "|" $6 }' "$CATALOG")" "PhotoCraft|$before_photo|#2f7bf5"
# With a list ArtCraft signed in the cache, the app that list named stays.
signed_cache
printf 'brushcraft	BrushCraft	Future Craft app	new	1.2.3-1	#111111	#222222	#333333
' >>"$CATALOG"
touch "$CATALOG"
ensure_cache
expect_true "an unknown upstream Craft app is kept, not pruned (a list ArtCraft signed named it)" "grep -q '^brushcraft' \"$CATALOG\""
grep -v '^brushcraft' "$CATALOG" >"$CATALOG.t" && mv "$CATALOG.t" "$CATALOG"; touch "$CATALOG"

# Give the cache versions, as a successful refresh would. The three apps ArtCraft listed in 2026-12 have no
# release and no package (0.7), so no version: hidden, like "unpackaged" below.
while IFS=$'\t' read -r id name tagline group color inkl inkd; do
  version=1.0.0-1
  [[ $id =~ ^(stencilcraft|loopcraft|notecraft)$ ]] && version=""
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$name" "$tagline" "$group" "$version" "$color" "$inkl" "$inkd"
done < <(builtin_rows) >"$CATALOG"
printf 'unpackaged\tUnpackaged\tNo AUR build yet\tnew\t\t\t\t\n' >>"$CATALOG"
touch "$CATALOG"

expect_eq "group all skips apps without an AUR build" "$(group_ids all | wc -l)" "22"
expect_eq "group office" "$(group_ids office | tr '\n' ' ')" "pdfcraft wordcraft deckcraft gridcraft mailcraft memospot typesetter planify "
expect_eq "group notes is another name for office (an older menu entry)" "$(group_ids notes | tr '\n' ' ')" "$(group_ids office | tr '\n' ' ')"
expect_eq "group 3d" "$(group_ids 3d | tr '\n' ' ')" "cadcraft texturecraft materialcraft solidcraft "
expect_eq "group creative (AniCraft included)" "$(group_ids creative | wc -l)" "9"

# --- installed state (pacman stubbed) -----------------------------------------------------------

reset_log pacman   # the first-run checks above ran state in subshells
is_installed photocraft && ok "-bin package counts as installed" || fail "-bin package counts as installed"
is_installed filmcraft && ok "source build counts as installed" || fail "source build counts as installed"
is_installed gridcraft && fail "missing app is not installed" || ok "missing app is not installed"
expect_eq "install source bin / source / none" "$(install_source photocraft)/$(install_source filmcraft)/$(install_source gridcraft)" "bin/source/"
expect_eq "installed version through a subshell" "$(installed_version photocraft)" "0.8.0-1"
expect_eq "outdated: only older -bin builds" "$(outdated_ids)" "photocraft"
expect_eq "missing office excludes installed apps" "$(missing_ids office | wc -l)" "6"
expect_eq "missing notes is missing office" "$(missing_ids notes | tr '\n' ' ')" "pdfcraft deckcraft gridcraft mailcraft memospot planify "
( resync_memo; load_sync )
reset_log pacman
( INSTALLED_LOADED=0; load_installed; load_installed; resync_memo; load_sync; load_sync )
expect_eq "a run reads the installed packages once, and the repos not at all while they are unchanged" "$(calls pacman | tr '\n' ' ')" "-Q "
printf x >>"$TMP/sync/omarchy.db"
reset_log pacman
( resync_memo; load_sync; load_sync )
expect_eq "after a sync the repos are asked again, once" "$(calls pacman | cut -d' ' -f1-2 | tr '\n' ' ')" "-Si -- "
expect_true "in one query naming every tool's package" "calls pacman | grep -q -- '-Si -- photocraft-bin .* memospot-bin typesetter planify'"

# --- package kinds ------------------------------------------------------------------------------

expect_eq "kinds: Craft app, repo tool" "$(kind_for photocraft)/$(kind_for typesetter)" "aur/repo"
expect_eq "a package no repo ships is an AUR app, installed or not" "$(kind_for photocraft)/$(kind_for deckcraft)" "aur/aur"
expect_eq "a package Omarchy's repo ships is a repo app that updates alone, like an AUR one" "$(kind_for wordcraft)/$(install_source wordcraft)" "repo/bin"
expect_eq "packages of a tool" "$(pkgs_for typesetter)|$(pkg_for typesetter)|$(pkg_for memospot)|$(pkg_for photocraft)" \
  "typesetter|typesetter|memospot-bin|photocraft-bin"
expect_eq "a repo tool is installed from the repo" "$(install_source typesetter)" "repo"
expect_eq "Update all takes only AUR apps" "$(outdated_ids | tr '\n' ' ')" "photocraft "
expect_eq "repo apps behind the sync database are listed apart" "$(outdated_ids repo | tr '\n' ' ')" "typesetter "
expect_eq "a repo tool's version is its repo's, whatever the catalog column says" "$(version_var typesetter 9.9-1; echo "$VERSION")" "0.16-1"
expect_eq "an AUR tool's version is the catalog's, the AUR's" "$(version_var photocraft 1.1.0-1; echo "$VERSION")" "1.1.0-1"
expect_eq "the repos are read with pacman's field names untranslated, whatever the locale" \
  "$(LC_ALL=C.UTF-8 sync_table typesetter wordcraft-bin nope-bin 2>/dev/null | tr '\t\n' ',;')" "typesetter,extra,0.16-1;wordcraft-bin,omarchy,1.0.0-1;"
sync_table typesetter nope-bin >/dev/null
expect_eq "a package no repo ships is not an error" "$?" "0"
cat >"$TMP/bin/curl" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/curl"
echo '{"results":[{"Name":"photocraft-bin","Version":"1.1.0-1"},{"Name":"memospot-bin","Version":"1.0.5-1"},{"Name":"unrelated-bin","Version":"9"}]}'
STUB
expect_eq "AUR names map back to ids; pinned repo tools are not asked" "$(aur_versions photocraft memospot typesetter wordcraft | tr '\t\n' '= ')" \
  "photocraft=1.1.0-1 memospot=1.0.5-1 "
expect_true "the AUR is asked for -bin packages, one a repo ships too, never a pinned repo tool" \
  "calls curl | grep -q 'arg\[\]=memospot-bin' && calls curl | grep -q 'arg\[\]=wordcraft-bin' && ! calls curl | grep -q typesetter"
# curl answering with fixed JSON (stub cannot carry double quotes).
fake_aur() { printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"%s/log/curl"\ncat <<"JSON"\n%s\nJSON\n' "$TMP" "$1" >"$TMP/bin/curl"; chmod +x "$TMP/bin/curl"; }
fake_aur '{"version":5,"type":"multiinfo","resultcount":0,"results":[]}'
expect_eq "an AUR answer without the packages is an answer: no versions, no failure" "$(aur_versions photocraft; echo "rc=$?")" "rc=0"
fake_aur '{"version":5,"type":"error","resultcount":0,"results":[],"error":"Too many package names."}'
aur_versions photocraft >/dev/null
expect_eq "an AUR error is a failure, even with an empty results list" "$?" "1"
fake_aur '{"version":5,"type":"error","error":"Incorrect request type specified."}'
aur_versions photocraft >/dev/null
expect_eq "an AUR error is a failure" "$?" "1"
stub curl 7
aur_versions photocraft >/dev/null
expect_eq "so is an AUR that cannot be reached" "$?" "1"
reset_log curl

# --- state JSON --------------------------------------------------------------------------------

reset_log curl
st=$(state)
jq -e . <<<"$st" >/dev/null && ok "state is valid JSON" || fail "state is valid JSON"
expect_eq "state counts" "$(jq -c .counts <<<"$st")" '{"installed":4,"available":18,"updates":2,"unpackaged":4}'
expect_eq "state: a repo tool" "$(jq -c '.apps[] | select(.id=="typesetter") | [.group,.kind,.source,.installedVersion,.updateReady,.desktopId]' <<<"$st")" \
  '["office","repo","repo","0.15.2-1",true,"net.trowell.typesetter"]'
jq -e '.apps[] | select(.id=="vikunja")' <<<"$st" >/dev/null && fail "no app is Vikunja any more" || ok "no app is Vikunja any more"
expect_eq "state: Planify is an Office tool from the Arch repos, with its own desktop id and colours" "$(jq -c '.apps[] | select(.id=="planify") | [.group,.upstreamGroup,.kind,.installed,.desktopId,.color,.inkLight,.inkDark]' <<<"$st")" \
  '["office","extra","repo",false,"io.github.alainm23.planify","#3571e4","#2968e0","#7aa8ff"]'
expect_eq "Planify installs as the repo package planify" "$(pkgs_for planify)" "planify"
expect_eq "state app shape" "$(jq -c '.apps[] | select(.id=="photocraft") | [.group,.upstreamGroup,.installed,.source,.installedVersion,.aurVersion,.updateReady,.new,.desktopId]' <<<"$st")" \
  '["creative","suite",true,"bin","0.8.0-1","1.0.0-1",true,false,"ai.storyteller.photocraft"]'
expect_eq "state carries the extra tool with its own group, glyph and desktop id" "$(jq -c '.apps[] | select(.id=="memospot") | [.group,.upstreamGroup,.installed,.aurVersion,.desktopId,.color]' <<<"$st")" '["office","extra",false,"1.0.0-1","memospot","#f6b028"]'
expect_eq "state: source build is installed, never update-ready" "$(jq -c '.apps[] | select(.id=="filmcraft") | [.installed,.source,.updateReady]' <<<"$st")" '[true,"source",false]'
expect_eq "state: unpackaged app has null source and no version" "$(jq -c '.apps[] | select(.id=="unpackaged") | [.installed,.source,.aurVersion]' <<<"$st")" '[false,null,""]'
expect_eq "state office group list" "$(jq -c .groups.office <<<"$st")" '["pdfcraft","wordcraft","deckcraft","gridcraft","mailcraft","memospot","typesetter","planify"]'
expect_eq "state: no job, no last job" "$(jq -c '[.job,.lastJob,.offline,.refreshing]' <<<"$st")" '[null,null,false,false]'
expect_eq "state carries the brand colours" "$(jq -c '.apps[] | select(.id=="wordcraft") | [.color,.inkLight,.inkDark]' <<<"$st")" '["#3f5fe0","#2a44b8","#8ea2ff"]'
expect_eq "state: wordcraft-bin comes from Omarchy's repo and updates alone" "$(jq -c '.apps[] | select(.id=="wordcraft") | [.group,.kind,.repo,.source,.installedVersion,.updateReady]' <<<"$st")" \
  '["office","repo","omarchy","bin","1.0.0-1",false]'
expect_eq "state names the repo of a repo tool, none for an AUR app" "$(jq -c '[.apps[] | select(.id=="typesetter" or .id=="photocraft") | .repo]' <<<"$st")" '["","extra"]'
expect_eq "state glyph is the verified codepoint" "$(printf '%s' "$(jq -r '.apps[] | select(.id=="wordcraft") | .glyph' <<<"$st")" | od -An -tx1 | tr -d ' \n')" "f3b08899"
expect_eq "state made no network call itself" "$(calls curl | wc -l)" "0"
expect_true "state is fast" "[[ \$( { TIMEFORMAT=%R; time state >/dev/null; } 2>&1 ) < 1.0 ]]"

# --- new-app detection -------------------------------------------------------------------------

grep -v figcraft "$SEEN" >"$SEEN.tmp" && mv "$SEEN.tmp" "$SEEN"
is_new figcraft && ok "unseen app is new" || fail "unseen app is new"
is_new photocraft && fail "seen app is not new" || ok "seen app is not new"
mark_seen figcraft
is_new figcraft && fail "mark_seen clears new" || ok "mark_seen clears new"
grep -v -e figcraft -e cadcraft "$SEEN" >"$SEEN.tmp" && mv "$SEEN.tmp" "$SEEN"
expect_eq "state reports the unseen packaged apps as new" "$(state | jq -r '[.apps[] | select(.new and .aurVersion != "")] | length')" "2"
mark_all_seen
expect_eq "seen clears every new mark the panel shows" "$(state | jq -r '[.apps[] | select(.new and (.installed or .aurVersion != ""))] | length')" "0"
expect_eq "seen does not duplicate ids" "$(sort "$SEEN" | uniq -d | wc -l)" "0"
# 0.5.9: an app nobody packaged yet is hidden, so it is not recorded as seen (MailCraft and AniCraft were, on
# 2026-11-10, and never showed as New). The command runs as the panel runs it, with set -e: the hidden app is
# the last row of the list, which an && in the loop would have turned into a failed run.
expect_eq "0.5.9: the hidden app is the list's last row (this test needs it there)" "$(tail -1 "$CATALOG" | cut -f1)" "unpackaged"
"$ROOT/bin/omarcraft" seen >/dev/null 2>&1
expect_eq "0.5.9: seen finishes when the last app is hidden" "$?" "0"
expect_true "0.5.9: an app nobody packaged is not recorded as seen" "! grep -qx unpackaged '$SEEN' && is_new unpackaged"
cp "$SEEN" "$TMP/seen.before059"
cp "$CATALOG" "$TMP/catalog.before059"
printf 'unpackaged\nkolourpaint\n' >>"$SEEN"
printf '6\n' >"$CATALOG_FORMAT_FILE"
"$ROOT/bin/omarcraft" list >/dev/null 2>&1
expect_eq "0.5.9: the update from an older format forgets the hidden app it had recorded, keeps the rest" \
  "$(grep -c -x -e unpackaged -e kolourpaint "$SEEN")|$(grep -cx photocraft "$SEEN")|$(grep -cx kolourpaint "$SEEN")|$(cat "$CATALOG_FORMAT_FILE")" "1|1|1|8"
# 0.7.1: a cache 0.6.7 or earlier wrote never held a list ArtCraft signed, whatever it holds: the update
# brings it back to the bundled list, after the forgetting above (which needs the hidden app still listed).
expect_eq "0.7.1: the update from 0.6.7 or earlier drops an app only its unsigned list named, and no signed list is on record" \
  "$(grep -c '^unpackaged' "$CATALOG")|$([[ -e $LIST_READ ]] && echo signed)|$(cut -f1-4,6-8 "$CATALOG" | cmp -s - <(builtin_rows) && echo bundled)" "0||bundled"
printf 'unpackaged\n' >>"$SEEN"
"$ROOT/bin/omarcraft" list >/dev/null 2>&1
expect_eq "0.5.9: once only: the same format again leaves the record alone" "$(grep -cx unpackaged "$SEEN")" "1"
# The author's machine, as 0.5.8 left it: the built-in list without MailCraft and AniCraft (ArtCraft's list
# unread since 2026-11-11), both recorded as seen on 2026-11-10 while hidden.
cp "$CATALOG" "$TMP/catalog.before059seen"
grep -v -e '^mailcraft	' -e '^anicraft	' -e '^unpackaged	' "$TMP/catalog.before059seen" >"$CATALOG"
printf 'mailcraft\nanicraft\n' >>"$SEEN"
printf '6\n' >"$CATALOG_FORMAT_FILE"
"$ROOT/bin/omarcraft" list >/dev/null 2>&1
expect_eq "0.5.9: from 0.5.8, MailCraft and AniCraft (seen while hidden) are forgotten, the rest kept" \
  "$(grep -c -x -e mailcraft -e anicraft "$SEEN")|$(grep -cx photocraft "$SEEN")" "0|1"
expect_eq "0.5.9: and both are back in the list, without a version until the next check" \
  "$(awk -F'\t' '$1 == "mailcraft" || $1 == "anicraft" { print $1 "=" $5 }' "$CATALOG" | sort | tr '\n' ' ')" "anicraft= mailcraft= "
cp "$TMP/catalog.before059" "$CATALOG"; signed_cache
cp "$TMP/seen.before059" "$SEEN"

# --- refresh: failure keeps the old data -------------------------------------------------------

cp "$CATALOG" "$TMP/catalog.before"
refresh -f >/dev/null 2>&1
expect_eq "refresh returns failure when the AUR is unreachable" "$?" "1"
cmp -s "$CATALOG" "$TMP/catalog.before" && ok "failed refresh leaves the catalog untouched" || fail "failed refresh leaves the catalog untouched"
expect_true "failed refresh leaves a marker" "[[ -f '$REFRESH_FAILED' ]]"
expect_eq "state reports offline after a failed refresh" "$(state | jq -c .offline)" "true"
reset_log setsid
state >/dev/null
state >/dev/null
expect_eq "state does not retry a check that failed moments ago" "$(calls setsid | grep -c '^bash -c')" "0"
touch -d '-11 minutes' "$REFRESH_FAILED"
state >/dev/null
expect_eq "state retries once the failure is older than the backoff" "$(calls setsid | grep -c '^bash -c')" "1"
touch "$REFRESH_FAILED"
refresh_due && fail "refresh_due is false right after a failure" || ok "refresh_due is false right after a failure"
rm -f "$REFRESH_FAILED"
refresh_due && ok "refresh_due is true with no failure recorded" || fail "refresh_due is true with no failure recorded"

# --- jobs --------------------------------------------------------------------------------------

reset_log omarchy-pkg-add; reset_log omarchy-pkg-aur-add; reset_log omarchy-shell
( job install wordcraft deckcraft ) >/dev/null 2>&1
expect_eq "job install exits with the package command's status" "$?" "0"
expect_eq "a package a repo ships installs through omarchy-pkg-add" "$(calls omarchy-pkg-add)" "wordcraft-bin"
expect_eq "and an AUR package through omarchy-pkg-aur-add" "$(calls omarchy-pkg-aur-add)" "deckcraft-bin"
expect_true "job file is gone after the job" "[[ ! -f '$JOB_FILE' ]]"
expect_eq "last job records verb, ids and exit" "$(jq -c '[.verb,.ids,.exit]' "$LAST_JOB_FILE")" '["install",["wordcraft","deckcraft"],0]'
expect_eq "job pokes the panel when it ends" "$(calls omarchy-shell | grep -c 'omarcraft.productivity refresh')" "1"

stub omarchy-pkg-aur-add 1
( job install gridcraft ) >/dev/null 2>&1
expect_eq "failed job exits non-zero" "$?" "1"
expect_eq "failed job is recorded" "$(jq -c '[.verb,.exit]' "$LAST_JOB_FILE")" '["install",1]'
expect_true "failed job leaves no job file" "[[ ! -f '$JOB_FILE' ]]"
stub omarchy-pkg-aur-add 0

( job install photocraft-git ) >/dev/null 2>&1 && fail "job refuses an id outside the catalog" || ok "job refuses an id outside the catalog"
( job install 'x;rm' ) >/dev/null 2>&1 && fail "job refuses an unsafe id" || ok "job refuses an unsafe id"
expect_eq "refused jobs never reach the package command" "$(calls omarchy-pkg-aur-add | wc -l)" "2"

reset_log yay
( job update ) >/dev/null 2>&1
expect_eq "job update with no ids takes every outdated app, through the helper" "$(calls yay)" "-S --noconfirm photocraft-bin"
expect_eq "job update records the outdated ids" "$(jq -c '[.verb,.ids]' "$LAST_JOB_FILE")" '["update",["photocraft"]]'
reset_log yay
( job update wordcraft ) >/dev/null 2>&1
expect_eq "an Omarchy repo package already at its repo's build: nothing to do, and the AUR helper is never asked" \
  "$?|$(calls yay | wc -l)" "0|0"
( job update photocraft ) >/dev/null 2>&1
expect_eq "job update <id> is package-exact" "$(calls yay)" "-S --noconfirm photocraft-bin"
( job update 'x;rm' ) >/dev/null 2>&1 && fail "job update refuses an unsafe id" || ok "job update refuses an unsafe id"
expect_eq "the single-app update was the only helper call since the reset" "$(calls yay | wc -l)" "1"

reset_log omarchy-pkg-drop
( job remove photocraft wordcraft ) >/dev/null 2>&1
expect_eq "job remove exits with the command's status" "$?" "0"
expect_eq "job remove delegates to omarchy-pkg-drop with -bin names" "$(calls omarchy-pkg-drop)" "photocraft-bin wordcraft-bin"
expect_eq "last job records the remove verb" "$(jq -c '[.verb,.ids,.exit]' "$LAST_JOB_FILE")" '["remove",["photocraft","wordcraft"],0]'
( job remove 'x;rm' ) >/dev/null 2>&1 && fail "job remove refuses an unsafe id" || ok "job remove refuses an unsafe id"
expect_eq "a refused removal never reaches the command" "$(calls omarchy-pkg-drop | wc -l)" "1"

# Repo tools install through omarchy-pkg-add, AUR tools through omarchy-pkg-aur-add, in one job.
reset_log omarchy-pkg-add; reset_log omarchy-pkg-aur-add
( job install typesetter memospot ) >/dev/null 2>&1
expect_eq "mixed install exits 0" "$?" "0"
expect_eq "repo packages go to omarchy-pkg-add" "$(calls omarchy-pkg-add)" "typesetter"
expect_eq "AUR packages go to omarchy-pkg-aur-add" "$(calls omarchy-pkg-aur-add)" "memospot-bin"
stub omarchy-pkg-add 1
reset_log omarchy-pkg-aur-add
( job install typesetter memospot ) >/dev/null 2>&1
expect_eq "a failed repo install fails the job" "$(jq -c '[.verb,.exit]' "$LAST_JOB_FILE")" '["install",1]'
expect_eq "and stops before the AUR part" "$(calls omarchy-pkg-aur-add | wc -l)" "0"
stub omarchy-pkg-add 0

reset_log omarchy-pkg-drop
( job remove memospot typesetter ) >/dev/null 2>&1
expect_eq "remove drops the packages, repo tools too" "$(calls omarchy-pkg-drop)" "memospot-bin typesetter"

reset_log yay
( job update typesetter ) >/dev/null 2>&1 && fail "a repo tool is never updated alone" || ok "a repo tool is never updated alone"
expect_eq "so the helper is not called for it" "$(calls yay | wc -l)" "0"
reset_log omarchy-update
( job system-update typesetter ) >/dev/null 2>&1
expect_eq "system-update runs Omarchy's update" "$(calls omarchy-update | wc -l)" "1"
expect_eq "and is recorded like any job" "$(jq -c '[.verb,.ids,.exit]' "$LAST_JOB_FILE")" '["system-update",["typesetter"],0]'

# An AUR package whose declared dependency is neither installed nor in the Arch repos would make the AUR
# helper compile it: the job refuses before anything is installed. Here the package declares libsoup 2,
# as kanri-bin did in 2026-10.
cat >"$TMP/bin/curl" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/curl"
echo '{"results":[{"Name":"memospot-bin","Version":"1.0.6-1","Depends":["gtk3","libsoup","webkit2gtk-4.1>=2.40"]}]}'
STUB
chmod +x "$TMP/bin/curl"
cp "$TMP/bin/pacman" "$TMP/pacman.real"
cat >"$TMP/bin/pacman" <<STUB
#!/bin/bash
case "\$1" in
  -T) [[ \$3 == libsoup ]] && { echo libsoup; exit 127; }; exit 0 ;;
  -Si) [[ \$3 == libsoup ]] && exit 1; exec "$TMP/pacman.real" "\$@" ;;
esac
exec "$TMP/pacman.real" "\$@"
STUB
chmod +x "$TMP/bin/pacman"
reset_log omarchy-pkg-aur-add; reset_log omarchy-notification-send
out=$( ( job install memospot ) 2>&1 )
expect_eq "a package that would compile a dependency is refused" "$(jq -c '[.verb,.ids,.exit]' "$LAST_JOB_FILE")" '["install",["memospot"],3]'
expect_eq "before the AUR helper runs" "$(calls omarchy-pkg-aur-add | wc -l)" "0"
expect_true "the terminal names the dependency" "grep -q 'needs libsoup' <<<'$out'"
expect_true "and so does a notification" "calls omarchy-notification-send | grep -q libsoup"
( job update photocraft ) >/dev/null 2>&1
expect_eq "an update is checked the same way" "$(jq -c '[.verb,.exit]' "$LAST_JOB_FILE")" '["update",3]'
cat >"$TMP/bin/curl" <<STUB
#!/bin/bash
echo '{"results":[{"Name":"memospot-bin","Version":"1.0.6-1","Depends":["gtk3","libsoup3","webkit2gtk-4.1"]}]}'
STUB
( job install memospot ) >/dev/null 2>&1
expect_eq "with every dependency installed or in the repos, it installs" "$(calls omarchy-pkg-aur-add)" "memospot-bin"
stub curl 7
reset_log omarchy-pkg-aur-add
( job install memospot ) >/dev/null 2>&1
expect_eq "when the AUR cannot be asked, the install goes ahead as before" "$(calls omarchy-pkg-aur-add)" "memospot-bin"
mv "$TMP/pacman.real" "$TMP/bin/pacman"

# Closing a job's terminal mid-job (a hangup) records it as interrupted, not with the status of the last
# step that had finished: here the package command is cut off by the hangup.
cat >"$TMP/bin/omarchy-pkg-drop" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/omarchy-pkg-drop"
kill -HUP "\$PPID"
exit 1
STUB
chmod +x "$TMP/bin/omarchy-pkg-drop"
( job remove memospot ) >/dev/null 2>&1
expect_eq "a job whose terminal closes is recorded as interrupted" "$(jq -c '[.verb,.exit,.interrupted]' "$LAST_JOB_FILE")" '["remove",130,true]'
expect_true "and leaves no job file" "[[ ! -f '$JOB_FILE' ]]"
stub omarchy-pkg-drop 0

# Closing the panel acknowledges a failed job it showed; a new failure is flagged again.
stub omarchy-pkg-aur-add 1
( job install gridcraft ) >/dev/null 2>&1
expect_eq "a failed job is not yet acknowledged" "$(state | jq -c '[.lastJob.exit, (.lastJob.seen // false)]')" '[1,false]'
mark_all_seen
expect_eq "closing the panel acknowledges it" "$(state | jq -c '[.lastJob.exit, .lastJob.seen]')" '[1,true]'
( job install gridcraft ) >/dev/null 2>&1
expect_eq "the next failure is flagged again" "$(state | jq -c '(.lastJob.seen // false)')" 'false'
stub omarchy-pkg-aur-add 0
( job install gridcraft ) >/dev/null 2>&1
mark_all_seen
expect_eq "a successful job is acknowledged too (0.5.8: the panel's summary line goes)" "$(jq -c '[.exit, .seen]' "$LAST_JOB_FILE")" '[0,true]'

# A job whose process died without end_job (terminal killed) is reported as interrupted, not running.
jq -nc '{verb:"install", ids:["soundcraft"], startedAt:"x", pid: 2147483000}' >"$JOB_FILE"
st=$(state)
expect_eq "stale job is not reported as running" "$(jq -c .job <<<"$st")" "null"
expect_eq "stale job is recorded as interrupted" "$(jq -c '[.lastJob.verb,.lastJob.exit,.lastJob.interrupted]' <<<"$st")" '["install",130,true]'

# A live job (our own pid) is reported as running.
jq -nc --argjson pid "$$" '{verb:"install", ids:["soundcraft"], startedAt:"x", pid:$pid}' >"$JOB_FILE"
expect_eq "live job is reported" "$(state | jq -c '[.job.verb,.job.ids]')" '["install",["soundcraft"]]'
( run_job install "" soundcraft ) >/dev/null 2>&1 && fail "second job refused while one runs" || ok "second job refused while one runs"
rm -f "$JOB_FILE"

# --- install / update front doors -------------------------------------------------------------

reset_log omarchy-launch-floating-terminal-with-presentation
( install_apps soundcraft ) >/dev/null 2>&1
term=$(calls omarchy-launch-floating-terminal-with-presentation)
expect_true "install opens one floating terminal running job install" "[[ \$(wc -l <<<'$term') == 1 && '$term' == *'job install soundcraft'* ]]"
expect_true "single install launches the app afterwards" "[[ '$term' == *'launch soundcraft'* ]]"
expect_true "the terminal command carries no helper string" "[[ '$term' != *yay* && '$term' != *sudo* ]]"
reset_log omarchy-launch-floating-terminal-with-presentation
( install_group office ) >/dev/null 2>&1
term=$(calls omarchy-launch-floating-terminal-with-presentation)
expect_true "group install lists only the missing apps" "[[ '$term' == *'job install pdfcraft deckcraft gridcraft'* && '$term' != *'launch '* ]]"
reset_log omarchy-launch-floating-terminal-with-presentation
( install_group notes ) >/dev/null 2>&1
term=$(calls omarchy-launch-floating-terminal-with-presentation)
expect_true "an older menu entry for notes installs Office's missing apps in one job" "[[ '$term' == *'job install pdfcraft deckcraft gridcraft mailcraft memospot planify'* ]]"
reset_log setsid
( install_apps photocraft ) >/dev/null 2>&1
expect_true "installing an installed app launches it instead" "calls setsid | grep -q 'gtk-launch ai.storyteller.photocraft'"

# Launch focuses the app's own window by class; a window that only has the name in its title is not it.
fake_clients() {
  printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"%s/log/hyprctl"\n[[ $1 == clients ]] && echo %q\nexit 0\n' "$TMP" "$1" >"$TMP/bin/hyprctl"
  chmod +x "$TMP/bin/hyprctl"
}
fake_clients '[{"class":"org.omarchy.agent","title":"SoundCraft testing session","address":"0xa"},{"class":"firefox","title":"PhotoCraft docs","address":"0xb"}]'
reset_log setsid; reset_log hyprctl
( launch_or_focus soundcraft "uwsm-app -- gtk-launch ai.storyteller.soundcraft" ) >/dev/null 2>&1
expect_true "a terminal titled SoundCraft does not stop SoundCraft from launching" "calls setsid | grep -q 'gtk-launch ai.storyteller.soundcraft'"
( launch photocraft ) >/dev/null 2>&1
expect_true "nor does a browser tab titled PhotoCraft" "calls setsid | grep -q 'gtk-launch ai.storyteller.photocraft'"
expect_true "and neither window is focused" "! calls hyprctl | grep -q address"
fake_clients '[{"class":"ai.storyteller.photocraft","title":"untitled","address":"0xc"}]'
reset_log setsid; reset_log hyprctl
( launch photocraft ) >/dev/null 2>&1
expect_true "an open window of the app is focused" "calls hyprctl | grep -q 'address:0xc'"
expect_eq "and not launched again" "$(calls setsid | grep -c gtk-launch)" "0"
rm -f "$TMP/bin/hyprctl"
reset_log omarchy-launch-floating-terminal-with-presentation
( remove_apps photocraft ) >/dev/null 2>&1
term=$(calls omarchy-launch-floating-terminal-with-presentation)
expect_true "remove opens one floating terminal running job remove, no launch" "[[ \$(wc -l <<<'$term') == 1 && '$term' == *'job remove photocraft'* && '$term' != *'launch '* ]]"
reset_log omarchy-launch-floating-terminal-with-presentation
( remove_apps typesetter ) >/dev/null 2>&1
expect_true "a repo tool can be removed" "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job remove typesetter'"
reset_log omarchy-launch-floating-terminal-with-presentation
( update typesetter ) >/dev/null 2>&1
expect_true "updating a repo tool opens the system update" "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job system-update typesetter'"
reset_log omarchy-launch-floating-terminal-with-presentation
( update wordcraft ) >/dev/null 2>&1
expect_true "an Omarchy repo app updates alone, like an AUR one" "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job update wordcraft$'"
reset_log omarchy-launch-floating-terminal-with-presentation
( update ) >/dev/null 2>&1
expect_true "Update all updates the apps that update alone and leaves an Arch repo tool to the system" \
  "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job update photocraft$'"
reset_log omarchy-launch-floating-terminal-with-presentation
( update wordcraft photocraft ) >/dev/null 2>&1
expect_true "an Omarchy repo app and an AUR app update together, each alone" \
  "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job update wordcraft photocraft$'"
reset_log omarchy-launch-floating-terminal-with-presentation
( update typesetter photocraft ) >/dev/null 2>&1
expect_true "asked with an AUR app, an Arch repo tool is left to the system, as before 0.5.6" \
  "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job update photocraft$'"
reset_log omarchy-launch-floating-terminal-with-presentation
( update photocraft ) >/dev/null 2>&1
expect_true "while AUR apps alone still update one package each through the helper" \
  "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job update photocraft$'"
( remove_apps figcraft ) >/dev/null 2>&1 && fail "remove refuses an app that is not installed" || ok "remove refuses an app that is not installed"
( remove_apps filmcraft ) >/dev/null 2>&1 && fail "remove refuses a source build" || ok "remove refuses a source build"
expect_eq "refused removals open no terminal" "$(calls omarchy-launch-floating-terminal-with-presentation | wc -l)" "1"

# --- what 0.5.0 left for Vikunja ---------------------------------------------------------------
# 0.5.1 removes the desktop entry and launcher OmarCraft wrote, once, and leaves the data, the packages, a
# running server and the user's own files alone.
mkdir -p "$LEGACY_VIKUNJA_DIR" "$(dirname "$LEGACY_VIKUNJA_ENTRY")" "$STATE_DIR"
printf '[Desktop Entry]\nX-OmarCraft=true\nName=Vikunja Desktop\nExec="%s/launch" %%U\n' "$LEGACY_VIKUNJA_DIR" >"$LEGACY_VIKUNJA_ENTRY"
printf '#!/bin/bash\n' >"$LEGACY_VIKUNJA_DIR/launch"; echo data >"$LEGACY_VIKUNJA_DIR/vikunja.db"
echo 2147483000 >"$LEGACY_VIKUNJA_PID"
reset_log omarchy-notification-send
state >/dev/null
expect_true "0.5.0's Vikunja entry and launcher are removed" "[[ ! -e '$LEGACY_VIKUNJA_ENTRY' && ! -e '$LEGACY_VIKUNJA_DIR/launch' ]]"
expect_true "its data is kept" "[[ -f '$LEGACY_VIKUNJA_DIR/vikunja.db' ]]"
expect_true "a stale server pid file is cleared" "[[ ! -e '$LEGACY_VIKUNJA_PID' ]]"
expect_eq "the user is told where the data is" "$(calls omarchy-notification-send | grep -c 'omarcraft/vikunja')" "1"
state >/dev/null
expect_eq "once" "$(calls omarchy-notification-send | grep -c 'omarcraft/vikunja')" "1"
echo "$$" >"$LEGACY_VIKUNJA_PID"; state >/dev/null
expect_true "the pid file of a live process is left alone" "[[ -f '$LEGACY_VIKUNJA_PID' ]] && kill -0 $$"
rm -f "$LEGACY_VIKUNJA_PID"
printf '[Desktop Entry]\nName=My Vikunja\n' >"$LEGACY_VIKUNJA_ENTRY"; state >/dev/null
expect_true "an entry the user wrote is left alone" "grep -q 'My Vikunja' '$LEGACY_VIKUNJA_ENTRY'"
rm -f "$LEGACY_VIKUNJA_ENTRY"
# 0.5.0's launcher entry and panel may call its old commands once more after the update.
for old in vikunja-session vikunja-stop tray-sync; do
  "$ROOT/bin/omarcraft" "$old" >/dev/null 2>&1; expect_eq "the old command $old exits cleanly" "$?" "0"
done

# --- an app's source, whichever installed it -----------------------------------------------------
# Omarchy's own repo ships some Craft apps under their AUR names (wordcraft-bin and gridcraft-bin since
# 2026-11). The package manager and the AUR helper both take a name from a repo when one ships it, so for
# those the panel follows the repo, installed or not, and only offers what its action then delivers.

cp "$TMP/installed" "$TMP/installed.baseline"; cp "$TMP/sync-db" "$TMP/sync-db.baseline"; cp "$CATALOG" "$TMP/catalog.baseline"
# These cases predate the check of the repos as they are now: start without one (jobs above ran it).
rm -f "$REPO_LATEST"; resync_memo
aur_has() { awk -F'\t' -v OFS='\t' -v id="$1" -v v="$2" '$1 == id { $5 = v } { print }' "$CATALOG" >"$CATALOG.t" && mv "$CATALOG.t" "$CATALOG"; }
app() { state | jq -c --arg id "$1" ".apps[] | select(.id == \$id) | $2"; }

# The machine of the 0.5.3 report: Omarchy's builds installed, the AUR a release ahead.
installed_now "photocraft-bin 0.21.0-1" "wordcraft-bin 0.15.2-1" "gridcraft-bin 0.16.1-1" "typesetter 0.16-1"
sync_db "omarchy wordcraft-bin 0.15.2-1" "omarchy gridcraft-bin 0.16.1-1" "extra typesetter 0.16-1" "extra planify 4.20.0-2"
aur_has photocraft 0.21.0-1; aur_has wordcraft 0.16.0-1; aur_has gridcraft 0.17.0-1
expect_eq "Omarchy's build is measured against Omarchy's repo, never the newer AUR build (0.5.3's stuck badge)" \
  "$(app gridcraft '[.kind,.repo,.source,.installedVersion,.aurVersion,.updateReady]')" '["repo","omarchy","bin","0.16.1-1","0.16.1-1",false]'
expect_eq "so no badge waits for an update the system cannot bring" "$(state | jq -c '[.apps[] | select(.updateReady) | .id]')" '[]'
expect_eq "and Update all has nothing to hand the AUR helper" "$(outdated_ids | wc -l)" "0"

sync_db "omarchy wordcraft-bin 0.16.0-1" "omarchy gridcraft-bin 0.16.1-1" "extra typesetter 0.16-1" "extra planify 4.20.0-2"
expect_eq "a newer build in Omarchy's repo shows a badge" "$(app wordcraft '[.source,.aurVersion,.updateReady]')" '["bin","0.16.0-1",true]'
reset_log omarchy-launch-floating-terminal-with-presentation
( update wordcraft ) >/dev/null 2>&1
expect_true "which updates it alone" "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job update wordcraft$'"
installed_now "photocraft-bin 0.21.0-1" "wordcraft-bin 0.16.0-1" "gridcraft-bin 0.16.1-1" "typesetter 0.16-1"
expect_eq "and once the system is updated the badge is gone" "$(app wordcraft '.updateReady')" "false"

# Installed from the AUR while a repo ships the same name: the repo's build is the one that updates.
installed_now "photocraft-bin 0.21.0-1" "wordcraft-bin 0.17.0-1" "gridcraft-bin 0.16.1-1"
expect_eq "an AUR build newer than the repo's: a repo app, no badge" "$(app wordcraft '[.kind,.source,.installedVersion,.updateReady]')" '["repo","bin","0.17.0-1",false]'
reset_log yay
( job update wordcraft ) >/dev/null 2>&1
expect_eq "updating it finds nothing newer in its repo, and the AUR helper is not asked for it" "$?|$(calls yay | grep -c -- '-S ')" "0|0"
expect_eq "so nothing is reinstalled or downgraded (0.5.2 downgraded WordCraft that way)" "$(calls yay | wc -l)" "0"
installed_now "photocraft-bin 0.21.0-1" "wordcraft-bin 0.15.1-1" "gridcraft-bin 0.16.1-1"
expect_eq "an AUR build older than the repo's: the repo's build is offered" "$(app wordcraft '[.source,.aurVersion,.updateReady]')" '["bin","0.16.0-1",true]'

# Not installed, a repo ships it.
installed_now "photocraft-bin 0.21.0-1"
expect_eq "not installed: offered at the repo's version, from the repo" "$(app gridcraft '[.installed,.kind,.repo,.aurVersion]')" '[false,"repo","omarchy","0.16.1-1"]'
reset_log omarchy-pkg-add; reset_log omarchy-pkg-aur-add
( job install gridcraft ) >/dev/null 2>&1
expect_eq "installed with Omarchy's repo command" "$(calls omarchy-pkg-add)|$(calls omarchy-pkg-aur-add | wc -l)" "gridcraft-bin|0"
installed_now "photocraft-bin 0.21.0-1" "gridcraft-bin 0.16.1-1"
expect_eq "and no badge right after the install" "$(app gridcraft '[.source,.updateReady]')" '["bin",false]'

# A repo stops shipping an app, or starts: the app follows at the next sync, without waiting for a check.
sync_db "omarchy gridcraft-bin 0.16.1-1" "extra typesetter 0.16-1" "extra planify 4.20.0-2"
installed_now "photocraft-bin 0.21.0-1" "wordcraft-bin 0.15.2-1" "gridcraft-bin 0.16.1-1"
expect_eq "a repo that stops shipping an app hands it back to the AUR, with the AUR's version" \
  "$(app wordcraft '[.kind,.repo,.source,.aurVersion,.updateReady]')" '["aur","","bin","0.16.0-1",true]'
reset_log yay
( job update wordcraft ) >/dev/null 2>&1
expect_eq "which updates it package-exact through the AUR helper" "$(calls yay)" "-S --noconfirm wordcraft-bin"
sync_db "omarchy gridcraft-bin 0.16.1-1" "omarchy deckcraft-bin 0.15.0-1" "extra typesetter 0.16-1" "extra planify 4.20.0-2"
expect_eq "a repo that starts shipping an app takes it over" "$(app deckcraft '[.kind,.repo,.aurVersion]')" '["repo","omarchy","0.15.0-1"]'

# A source build stays one when a repo ships the -bin package.
sync_db "omarchy filmcraft-bin 1.0.0-1" "extra typesetter 0.16-1" "extra planify 4.20.0-2"
installed_now "filmcraft 0.9.0-1"
expect_eq "a source build stays a source build, never update-ready, whatever ships the -bin" \
  "$(install_source filmcraft)|$(app filmcraft '[.source,.updateReady]')" 'source|["source",false]'
( remove_apps filmcraft ) >/dev/null 2>&1 && fail "and is not removed as a package" || ok "and is not removed as a package"

# A failed read of the repos is not cached: the next run asks again.
cp "$SYNC_CACHE" "$TMP/sync.before"
printf x >>"$TMP/sync/omarchy.db"
mv "$TMP/bin/pacman" "$TMP/pacman.fake"
cat >"$TMP/bin/pacman" <<STUB
#!/bin/bash
[[ \$1 == -Si ]] && { printf '%s\n' "\$*" >>"$TMP/log/pacman"; echo "error: could not read db 'omarchy' (Unrecognized archive format)" >&2; exit 1; }
exec "$TMP/pacman.fake" "\$@"
STUB
chmod +x "$TMP/bin/pacman"
( resync_memo; load_sync )
cmp -s "$SYNC_CACHE" "$TMP/sync.before" && ok "a database pacman cannot read is not cached" || fail "a database pacman cannot read is not cached"
mv "$TMP/pacman.fake" "$TMP/bin/pacman"
reset_log pacman
( resync_memo; load_sync )
expect_eq "the next run asks again" "$(calls pacman | cut -d' ' -f1 | tr '\n' ' ')" "-Si "
mkdir -p "$TMP/no-sync"; cp "$SYNC_CACHE" "$TMP/sync.before"
reset_log pacman
( PACMAN_SYNC_DIR="$TMP/no-sync"; resync_memo; load_sync; resync_memo; load_sync )
expect_eq "with no sync database where expected, every run asks and the answer still counts" "$(calls pacman | cut -d' ' -f1 | tr '\n' ' ')|$(PACMAN_SYNC_DIR="$TMP/no-sync"; resync_memo; kind_for filmcraft)" "-Si -Si |repo"
cmp -s "$SYNC_CACHE" "$TMP/sync.before" && ok "and nothing is kept" || fail "and nothing is kept"

# --- checks: the AUR's version for every tool; a failure only when the AUR does not answer ---------
cat >"$TMP/bin/curl" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/curl"
[[ "\$*" == *aur.archlinux.org* ]] || exit 22
printf '{"version":5,"type":"multiinfo","results":['
sep=""
for a in "\$@"; do
  [[ \$a == 'arg[]='* ]] || continue
  printf '%s{"Name":"%s","Version":"2.0.0-1"}' "\$sep" "\${a#'arg[]='}"; sep=,
done
printf ']}\n'
STUB
chmod +x "$TMP/bin/curl"
for id in photocraft vectorcraft filmcraft lightcraft pdfcraft effectcraft designcraft wordcraft deckcraft gridcraft \
  cadcraft soundcraft figcraft memospot; do echo "$id-bin 1.0.0-1"; done >"$TMP/installed"
printf 'typesetter 0.16-1\nplanify 4.20.0-2\n' >>"$TMP/installed"; INSTALLED_LOADED=0; INSTALLED=()
sync_db "omarchy wordcraft-bin 1.0.0-1" "omarchy gridcraft-bin 1.0.0-1" "extra typesetter 0.16-1" "extra planify 4.20.0-2"
rm -f "$REFRESH_FAILED"
refresh -f >/dev/null 2>&1
expect_eq "with every tool installed a check still asks the AUR, and succeeds (0.5.3 said OFFLINE)" "$?" "0"
expect_eq "so the panel is online" "$(state | jq -c .offline)" "false"
expect_eq "the version column holds the AUR's version of every tool not pinned to a repo" \
  "$(awk -F'\t' '$1 == "photocraft" || $1 == "gridcraft" || $1 == "typesetter" { print $1 "=" $5 }' "$CATALOG" | tr '\n' ' ')" \
  "photocraft=2.0.0-1 gridcraft=2.0.0-1 typesetter= "
expect_eq "an installed AUR app gets its badge from it, Omarchy's build does not" \
  "$(state | jq -c '[.apps[] | select(.id == "photocraft" or .id == "gridcraft") | [.id,.aurVersion,.updateReady]]')" \
  '[["photocraft","2.0.0-1",true],["gridcraft","1.0.0-1",false]]'
sync_db "omarchy wordcraft-bin 1.0.0-1" "omarchy gridcraft-bin 1.0.0-1" "extra typesetter 0.17-1" "extra planify 4.20.0-2"
out=$(check 2>/dev/null)
expect_true "check names an AUR update with the AUR's version" "grep -qx 'PhotoCraft 1.0.0-1 → 2.0.0-1' <<<'$out'"
expect_true "and a repo update with the repo's" "grep -qx 'Typesetter 0.16-1 → 0.17-1' <<<'$out'"
expect_true "never an AUR version for an app a repo ships" "! grep -q GridCraft <<<'$out'"
for cmd in state list check; do
  reset_log pacman
  ( INSTALLED_LOADED=0; INSTALLED=(); resync_memo; "$cmd" >/dev/null 2>&1 )
  expect_eq "$cmd reads the installed packages once and the unchanged repos not at all" "$(calls pacman | tr '\n' ' ')" "-Q "
done

# --- upgrade from an older version -----------------------------------------------------------------
rm -f "$CATALOG_FORMAT_FILE"; touch "$CATALOG"; now_iso >"$REFRESH_FAILED"
ensure_cache
catalog_fresh && fail "a cache an older version wrote is refreshed at once" || ok "a cache an older version wrote is refreshed at once"
expect_true "the old failure's retry wait goes with it" "[[ ! -f '$REFRESH_FAILED' ]]"
expect_eq "this version's format is recorded" "$(cat "$CATALOG_FORMAT_FILE")" "8"
touch "$CATALOG"; ensure_cache
expect_true "once: the next read leaves a fresh cache fresh" "catalog_fresh"

cp "$TMP/installed.baseline" "$TMP/installed"; INSTALLED_LOADED=0; INSTALLED=()
cp "$TMP/sync-db.baseline" "$TMP/sync-db"; printf x >>"$TMP/sync/omarchy.db"; resync_memo
cp "$TMP/catalog.baseline" "$CATALOG"; signed_cache
stub curl 7

# --- what comes from the network is bounded (marketplace review of 0.5.4, #14311) -----------------
# A hostile or broken answer can neither fill memory nor reach the panel: downloads stop at a size, every
# field kept from them is checked, and state bounds again whatever the cache holds.
fx="$ROOT/tests/fixtures/catalog-2026-11-22.toml"
long=$(printf '%5000s' '' | tr ' ' x)
name60=$(printf '%60s' '' | tr ' ' n)
expect_eq "an app whose name is too long is dropped, the others kept" \
  "$(sed "s/^name = \"PhotoCraft\"\$/name = \"$name60\"/" "$fx" | parse_upstream_catalog | cut -f1 | tr '\n' ' ')" \
  "$(parse_upstream_catalog <"$fx" | cut -f1 | grep -v photocraft | tr '\n' ' ')"
expect_eq "so is one whose name line is overlong (5000 characters)" \
  "$(sed "s/^name = \"PhotoCraft\"\$/name = \"$long\"/" "$fx" | parse_upstream_catalog | grep -c '^photocraft')" "0"
expect_eq "so is one whose tagline holds a control character" \
  "$(sed 's/^tagline = "Image editing"$/tagline = "Image\x01editing"/' "$fx" | parse_upstream_catalog | grep -c '^photocraft')" "0"
expect_eq "and one whose id is not a plain id" "$(sed 's/^id = "photocraft"$/id = "photo craft;x"/' "$fx" | parse_upstream_catalog | grep -c photo)" "0"
expect_eq "at most MAX_APPS apps are kept" "$(MAX_APPS=5 parse_upstream_catalog <"$fx" | wc -l)" "5"

cat >"$TMP/bin/curl" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/curl"
case "\$*" in
  *small*) printf 'hello\n' ;;
  *exact*) head -c 1000 /dev/zero | tr '\0' a ;;
  *over*) head -c 1001 /dev/zero | tr '\0' a ;;
  *endless*) exec yes ;;
esac
STUB
chmod +x "$TMP/bin/curl"; reset_log curl
expect_eq "a download within its limit comes through whole" "$(fetch_bounded 1000 https://x/small)" "hello"
fetch_bounded 1000 https://x/exact >/dev/null
expect_eq "one exactly at its limit too" "$?" "0"
fetch_bounded 1000 https://x/over >/dev/null
expect_eq "one byte over is refused" "$?" "1"
expect_eq "and nothing of it is printed" "$(fetch_bounded 1000 https://x/over | wc -c)" "0"
fetch_bounded 1000 https://x/endless >/dev/null
expect_eq "an endless answer is cut off and refused" "$?" "1"
expect_true "curl is told the limit as well" "calls curl | grep -q -- '--max-filesize 1000'"

# A hostile catalog during a real check: an endless download, then AUR versions that are not versions.
cat >"$TMP/bin/curl" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/curl"
[[ "\$*" == *launcher-catalog.toml* ]] && { yes "[[apps]]" | head -c 30000000; exit 0; }
printf '{"version":5,"type":"multiinfo","results":[{"Name":"photocraft-bin","Version":"9.0.0-1"},'
printf '{"Name":"vectorcraft-bin","Version":"9.0.0-1; rm -rf x"},{"Name":"filmcraft-bin","Version":"$long"}]}\n'
STUB
chmod +x "$TMP/bin/curl"; rm -f "$REFRESH_FAILED" "$LIST_PROBLEM"; list_due
rows_before=$(cut -f1 "$CATALOG" | sort | tr '\n' ' ')
refresh -f >/dev/null 2>&1
expect_eq "a 30 MB list is cut off and refused, the last list read stays, and the check succeeds" \
  "$?|$(problem)|$(cut -f1 "$CATALOG" | sort | tr '\n' ' ')" "0|moved|$rows_before"
expect_eq "a well-formed AUR version is kept, a malformed or overlong one is not" \
  "$(awk -F'\t' '$1 == "photocraft" || $1 == "vectorcraft" || $1 == "filmcraft" { print $1 "=" $5 }' "$CATALOG" | tr '\n' ' ')" \
  "photocraft=9.0.0-1 vectorcraft= filmcraft= "
# A well-formed, signed list padded past its limit is refused whole, not read up to the limit: the last list
# read stays (the padded copy says "Image editing, padded"). Within the limit the same file is read.
{ for i in $(seq 1 48); do printf '# %s\n' "$long"; done
  sed 's/^tagline = "Image editing"$/tagline = "Image editing, padded"/' "$ROOT/tests/fixtures/launcher-catalog-2026-12-06.toml"; } >"$TMP/upstream.toml"
sign_list "$TMP/upstream.toml"
serve_list
printf '{"version":5,"type":"multiinfo","results":[{"Name":"photocraft-bin","Version":"9.0.0-1"}]}\n' >"$TMP/aur.json"
cp "$CATALOG" "$TMP/catalog.before-padded"
list_due
CATALOG_MAX_BYTES=200000 refresh -f >/dev/null 2>&1
expect_eq "a list over its limit is refused whole: the last list read stays" \
  "$(wc -c <"$TMP/upstream.toml" | awk '{ print ($1 > 200000) }')|$(problem)|$(awk -F'\t' '$1 == "photocraft" { print $3 }' "$CATALOG")" "1|moved|Image editing"
refresh -f >/dev/null 2>&1
expect_eq "0.7: the same list within the limit (1 MiB, the launcher's own) is read, and nothing stays on record" \
  "$(awk -F'\t' '$1 == "photocraft" { print $3 }' "$CATALOG")|$(problem)|$(( CATALOG_MAX_BYTES ))" "Image editing, padded||1048576"
cp "$TMP/catalog.before-padded" "$CATALOG"
printf '{"version":5,"type":"multiinfo","results":[' >"$TMP/aur.json"; head -c 1100000 /dev/zero | tr '\0' ' ' >>"$TMP/aur.json"; printf ']}\n' >>"$TMP/aur.json"
echo 22 >"$TMP/list-rc"
cp "$CATALOG" "$TMP/catalog.before"
refresh -f >/dev/null 2>&1
expect_eq "an AUR answer over its limit fails the check and keeps the list" "$?|$(cmp -s "$CATALOG" "$TMP/catalog.before" && echo kept)" "1|kept"
fake_aur '{"results":[{"Name":"memospot-bin","Version":"1.0.5-1","Depends":["gtk3","a;b","$(x)","ok-dep>=1"]}]}'
reset_log pacman
aur_source_deps memospot-bin >/dev/null
expect_true "a declared dependency that is not a package name never reaches pacman" \
  "calls pacman | grep -q -- '-T -- ok-dep' && ! calls pacman | grep -q -e 'a;b' -e 'x)'"

# A cache written before 0.5.5 may hold anything: state bounds it on the way out.
awk -F'\t' -v OFS='\t' -v long="$long" '$1 == "photocraft" { $2 = long; $3 = long; $5 = "1.0;x"; $6 = "red" } { print }' \
  "$TMP/catalog.baseline" >"$CATALOG"
for i in $(seq 1 200); do printf 'zz%s\tZz\tZz\tnew\t1.0-1\t#111111\t#222222\t#333333\n' "$i"; done >>"$CATALOG"
touch "$CATALOG"
st=$(state)
expect_eq "state bounds a name and a tagline, and drops a colour or a version that is not one" \
  "$(jq -c '.apps[] | select(.id=="photocraft") | [(.name | length), (.tagline | length), .color, .aurVersion]' <<<"$st")" '[48,96,"",""]'
expect_eq "and lists at most MAX_APPS + 8 tools" "$(jq '.apps | length' <<<"$st")" "$((MAX_APPS + 8))"
size=$(wc -c <<<"$st")
expect_true "so its whole answer stays small ($size bytes)" "(( $size < 100000 ))"
cp "$TMP/catalog.baseline" "$CATALOG"
stub curl 7
rm -f "$LIST_PROBLEM" "$TMP/upstream.toml" "$TMP/upstream.toml.sig" "$TMP/aur.json"

# --- the repos as they are now (0.5.6) -------------------------------------------------------------
# The system's lists are as old as its last update: on 2026-11-08 they said GridCraft 0.16.1 while
# Omarchy's repo shipped 0.17.0, so 0.5.5 showed no update. A check now reads the repos as they are
# through checkupdates, into a private copy in the cache.
cp "$TMP/installed" "$TMP/installed.b6"; cp "$TMP/sync-db" "$TMP/sync-db.b6"; cp "$TMP/fresh-db" "$TMP/fresh-db.b6"
cp "$CATALOG" "$TMP/catalog.b6"
fake_aur '{"version":5,"type":"multiinfo","resultcount":0,"results":[]}'
installed_now "gridcraft-bin 0.16.1-1" "wordcraft-bin 0.15.2-1" "photocraft-bin 1.0.0-1"
sync_db "omarchy gridcraft-bin 0.16.1-1" "omarchy wordcraft-bin 0.15.2-1" "extra typesetter 0.16-1" "extra planify 1.0.0-1"
printf 'omarchy gridcraft-bin 0.17.0-1\nomarchy wordcraft-bin 0.16.0-1\nextra typesetter 0.16-1\nextra planify 1.0.0-1\n' >"$TMP/fresh-db"
reset_log checkupdates; rm -f "$REFRESH_FAILED" "$REPO_LATEST"
refresh -f >/dev/null 2>&1
expect_eq "a check reads the repos as they are now, into a private copy in the cache" "$?|$(calls checkupdates)" "0|--nocolor|$REPO_DB"
expect_eq "an installed app whose repo has a newer build than the stale lists shows a badge" \
  "$(app gridcraft '[.kind,.repo,.source,.installedVersion,.aurVersion,.updateReady]')" '["repo","omarchy","bin","0.16.1-1","0.17.0-1",true]'
expect_eq "so does the other one" "$(app wordcraft '[.aurVersion,.updateReady]')" '["0.16.0-1",true]'
reset_log omarchy-launch-floating-terminal-with-presentation
( update gridcraft ) >/dev/null 2>&1
expect_true "Enter on it updates it alone" "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job update gridcraft$'"
out=$(check 2>/dev/null)
expect_true "the six-hourly check names the repo's build" "grep -qx 'GridCraft 0.16.1-1 → 0.17.0-1' <<<'$out'"
expect_eq "and Update all takes them" "$(outdated_ids | tr '\n' ' ')" "wordcraft gridcraft "
installed_now "gridcraft-bin 0.17.0-1" "wordcraft-bin 0.16.0-1" "photocraft-bin 1.0.0-1"
sync_db "omarchy gridcraft-bin 0.17.0-1" "omarchy wordcraft-bin 0.16.0-1" "extra typesetter 0.16-1" "extra planify 1.0.0-1"
expect_eq "after Omarchy's update both badges are gone" "$(state | jq -c '[.apps[] | select(.updateReady) | .id]')" '[]'

# Not installed: an install brings the system lists' build, so the tile offers that one; once it is
# installed, the repo's newer build shows as a system update.
installed_now "photocraft-bin 1.0.0-1"
sync_db "omarchy gridcraft-bin 0.16.1-1" "omarchy wordcraft-bin 0.15.2-1" "extra typesetter 0.16-1" "extra planify 1.0.0-1"
expect_eq "not installed: offered at what an install brings now" "$(app gridcraft '[.installed,.aurVersion,.updateReady]')" '[false,"0.16.1-1",false]'
installed_now "photocraft-bin 1.0.0-1" "gridcraft-bin 0.16.1-1"
expect_eq "installed: the repo's newer build as a system update" "$(app gridcraft '[.aurVersion,.updateReady]')" '["0.17.0-1",true]'

cp "$REPO_LATEST" "$TMP/latest.before"; touch "$TMP/checkupdates-fail"
refresh -f >/dev/null 2>&1
expect_eq "a failed repo check keeps the previous answer, and the check itself succeeds" \
  "$?|$(cmp -s "$REPO_LATEST" "$TMP/latest.before" && echo kept)" "0|kept"
rm -f "$TMP/checkupdates-fail"
printf 'gridcraft-bin\tomarchy\t9.9.9;rm\n' >"$REPO_LATEST"; resync_memo
expect_eq "a malformed version in the copy is ignored" "$(app gridcraft '.aurVersion')" '"0.16.1-1"'
expect_eq "a check every six hours, like the panel's timer" "$CATALOG_MAX_AGE_MINUTES" "360"
touch -d '-7 hours' "$CATALOG"
catalog_fresh && fail "a list older than six hours is checked again" || ok "a list older than six hours is checked again"

cp "$TMP/installed.b6" "$TMP/installed"; INSTALLED_LOADED=0; INSTALLED=()
cp "$TMP/sync-db.b6" "$TMP/sync-db"; cp "$TMP/fresh-db.b6" "$TMP/fresh-db"; printf x >>"$TMP/sync/omarchy.db"; resync_memo
cp "$TMP/catalog.b6" "$CATALOG"; rm -f "$REPO_LATEST"
stub curl 7

# --- an app from Omarchy's repo updates alone (0.5.6) ------------------------------------------------
# Like an AUR app, without Omarchy's whole update (the author's decision): the private copy of the repos is
# refreshed, pacman resolves the update against it, and the app is installed alone from its repo's https
# address, pacman checking its signature. When the update needs anything else, nothing is installed.
cp "$TMP/installed" "$TMP/installed.b7"; cp "$TMP/sync-db" "$TMP/sync-db.b7"; cp "$TMP/fresh-db" "$TMP/fresh-db.b7"
installed_now "gridcraft-bin 0.16.1-1" "wordcraft-bin 0.15.2-1" "photocraft-bin 1.0.0-1" "typesetter 0.15.2-1"
sync_db "omarchy gridcraft-bin 0.16.1-1" "omarchy wordcraft-bin 0.15.2-1" "extra typesetter 0.15.2-1" "extra planify 1.0.0-1"
printf 'omarchy gridcraft-bin 0.17.0-1\nomarchy wordcraft-bin 0.16.0-1\nextra typesetter 0.16-1\nextra planify 1.0.0-1\n' >"$TMP/fresh-db"
want_sp="-Sp --needed --dbpath $REPO_DB --cachedir $REPO_DB/no-cache --print-format %n %l -- gridcraft-bin"
reset_log yay; reset_log checkupdates; reset_log omarchy-update; reset_log pacman
( job update gridcraft ) >/dev/null 2>&1
expect_eq "an app from Omarchy's repo updates alone: the job succeeds" "$?" "0"
expect_eq "after refreshing the private copy of the repos" "$(calls checkupdates | wc -l)" "1"
expect_true "pacman resolves it against that copy and prints the repo's address" "calls pacman | grep -qxF -- \"\$want_sp\""
expect_eq "the helper installs that one package from its https address" "$(calls yay)" \
  "-U --noconfirm https://pkgs.example/omarchy/gridcraft-bin-0.17.0-1-x86_64.pkg.tar.zst"
expect_eq "Omarchy's whole update is not run" "$(calls omarchy-update | wc -l)" "0"
expect_eq "and the job is recorded as an update" "$(jq -c '[.verb,.ids,.exit]' "$LAST_JOB_FILE")" '["update",["gridcraft"],0]'

echo "gridcraft-bin libfoo" >"$TMP/fresh-deps"
reset_log yay; reset_log omarchy-notification-send
out=$( ( job update gridcraft ) 2>&1 )
expect_eq "when the update needs another package too, nothing is installed" \
  "$(jq -c '[.verb,.exit]' "$LAST_JOB_FILE")|$(calls yay | wc -l)" '["update",4]|0'
expect_true "the terminal names it, and Omarchy's update as the way" "grep -q 'also needs libfoo' <<<\"\$out\" && grep -q 'omarchy update' <<<\"\$out\""
expect_true "and so does a notification" "calls omarchy-notification-send | grep -q libfoo"
: >"$TMP/fresh-deps"

reset_log yay
( FAKE_PKG_URL=http://pkgs.example/omarchy; export FAKE_PKG_URL; job update gridcraft ) >/dev/null 2>&1
expect_eq "an address that is not https is refused" "$(jq -c '.exit' "$LAST_JOB_FILE")|$(calls yay | wc -l)" "1|0"
printf 'PackageOptional\nPackageTrustedOnly\n' >"$TMP/remote-siglevel"; reset_log yay
( job update gridcraft ) >/dev/null 2>&1
expect_eq "nothing is installed from an address where pacman would not require its signature" \
  "$(jq -c '.exit' "$LAST_JOB_FILE")|$(calls yay | wc -l)" "1|0"
rm -f "$TMP/remote-siglevel"
touch "$TMP/checkupdates-fail"; reset_log yay
( job update gridcraft ) >/dev/null 2>&1
expect_eq "nor when the repos cannot be read just then" "$(jq -c '.exit' "$LAST_JOB_FILE")|$(calls yay | wc -l)" "1|0"
rm -f "$TMP/checkupdates-fail"

reset_log yay
( job update gridcraft photocraft ) >/dev/null 2>&1
expect_eq "an Omarchy repo app and an AUR app in one job: each alone" "$(calls yay | tr '\n' '|')" \
  "-U --noconfirm https://pkgs.example/omarchy/gridcraft-bin-0.17.0-1-x86_64.pkg.tar.zst|-S --noconfirm photocraft-bin|"
installed_now "gridcraft-bin 0.17.0-1" "wordcraft-bin 0.15.2-1" "photocraft-bin 1.0.0-1" "typesetter 0.15.2-1"
reset_log yay
( job update gridcraft ) >/dev/null 2>&1
expect_eq "an app already at its repo's newest build is left alone" "$(jq -c '.exit' "$LAST_JOB_FILE")|$(calls yay | wc -l)" "0|0"
( job update typesetter ) >/dev/null 2>&1 && fail "a tool from the Arch repos never updates alone" || ok "a tool from the Arch repos never updates alone"

installed_now "gridcraft-bin 0.16.1-1" "wordcraft-bin 0.15.2-1" "photocraft-bin 1.0.0-1" "typesetter 0.15.2-1"
reset_log omarchy-launch-floating-terminal-with-presentation
( update ) >/dev/null 2>&1
expect_true "Update all updates the Omarchy repo apps alone and leaves the Arch repo tool to the system" \
  "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job update wordcraft gridcraft$'"
installed_now "gridcraft-bin 0.17.0-1" "wordcraft-bin 0.16.0-1" "photocraft-bin 1.0.0-1" "typesetter 0.15.2-1"
reset_log omarchy-launch-floating-terminal-with-presentation
( update ) >/dev/null 2>&1
expect_true "with only an Arch repo tool pending, Update all runs Omarchy's update rather than nothing" \
  "calls omarchy-launch-floating-terminal-with-presentation | grep -q 'job system-update typesetter$'"

cp "$TMP/installed.b7" "$TMP/installed"; INSTALLED_LOADED=0; INSTALLED=()
cp "$TMP/sync-db.b7" "$TMP/sync-db"; cp "$TMP/fresh-db.b7" "$TMP/fresh-db"; printf x >>"$TMP/sync/omarchy.db"; resync_memo
rm -f "$REPO_LATEST"

# --- 0.5.7: a Craft app a repo also ships comes from the AUR (FOLLOW_APP_REPOS=0) -----------------
# The author's machine on 2026-11-09: Omarchy's builds of WordCraft and GridCraft installed, ArtCraft's
# newer releases in the AUR; WordCraft's own prompt offered 0.17.0 while OmarCraft showed nothing.

FOLLOW_APP_REPOS=0
for f in installed sync-db fresh-db; do cp "$TMP/$f" "$TMP/$f.before057"; done
cp "$CATALOG" "$TMP/catalog.before057"
aur_now() { aur_has "$@"; AUR_LOADED=0; AUR_OF=(); }
rm -f "$REPO_LATEST"
installed_now "photocraft-bin 0.21.0-1" "wordcraft-bin 0.16.0-1" "gridcraft-bin 0.17.0-1" "typesetter 0.16-1"
sync_db "omarchy wordcraft-bin 0.16.0-1" "omarchy gridcraft-bin 0.17.0-1" "extra typesetter 0.16-1" "extra planify 4.20.0-2"
aur_now photocraft 0.21.0-1; aur_now wordcraft 0.17.0-1; aur_now gridcraft 0.18.0-1

expect_eq "0.5.7: Omarchy's WordCraft installed, the AUR newer: an AUR app with a badge (the author's report)" \
  "$(app wordcraft '[.kind,.repo,.source,.installedVersion,.aurVersion,.updateReady]')" '["aur","","bin","0.16.0-1","0.17.0-1",true]'
expect_eq "0.5.7: GridCraft the same, at the AUR's 0.18.0" "$(app gridcraft '[.kind,.aurVersion,.updateReady]')" '["aur","0.18.0-1",true]'
expect_eq "0.5.7: Typesetter, pinned to the Arch repos, is not affected" "$(app typesetter '[.kind,.repo]')" '["repo","extra"]'
expect_eq "0.5.7: both are what Update all updates, none goes to the system update" \
  "$(outdated_ids | tr '\n' ' ')|$(outdated_ids repo | tr '\n' ' ')" "wordcraft gridcraft |"
expect_true "0.5.7: list shows the AUR's build ready, not Omarchy's repo" \
  "list | grep '^wordcraft' | grep -q 'update ready 0.17.0-1' && ! list | grep '^wordcraft' | grep -q 'omarchy repo'"

reset_log yay; reset_log checkupdates; reset_log omarchy-update
( job update wordcraft ) >/dev/null 2>&1
expect_eq "0.5.7: its update names the AUR, or yay would take Omarchy's build" "$?|$(calls yay)" "0|-S --noconfirm aur/wordcraft-bin"
expect_eq "0.5.7: and runs neither the repo update nor Omarchy's update" "$(calls checkupdates | wc -l)|$(calls omarchy-update | wc -l)" "0|0"

aur_now photocraft 0.22.0-1
reset_log yay
( job update ) >/dev/null 2>&1
expect_eq "0.5.7: Update all: one helper call, the AUR prefix only where a repo ships the name" \
  "$(calls yay)" "-S --noconfirm photocraft-bin aur/wordcraft-bin aur/gridcraft-bin"
aur_now photocraft 0.21.0-1

# Install from the tile. The fake yay installs nothing, so the package is put in place first where the
# install is meant to succeed.
reset_log yay; reset_log omarchy-pkg-aur-add; reset_log omarchy-pkg-add
installed_now "photocraft-bin 0.21.0-1"
expect_eq "0.5.7: not installed: offered at the AUR's version, not as from Omarchy's repo" \
  "$(app gridcraft '[.installed,.kind,.repo,.aurVersion]')" '[false,"aur","","0.18.0-1"]'
installed_now "photocraft-bin 0.21.0-1" "gridcraft-bin 0.18.0-1"
( job install gridcraft ) >/dev/null 2>&1
expect_eq "0.5.7: installed from the AUR by its aur/ name, --needed" "$?|$(calls yay)" "0|-S --noconfirm --needed -- aur/gridcraft-bin"
expect_eq "0.5.7: not through omarchy-pkg-aur-add (its own check cannot take aur/) nor Omarchy's repo" \
  "$(calls omarchy-pkg-aur-add | wc -l)|$(calls omarchy-pkg-add | wc -l)" "0|0"
installed_now "photocraft-bin 0.21.0-1"
out=$( ( job install gridcraft ) 2>&1 )
expect_eq "0.5.7: an install that leaves no package fails, checked on the plain name" \
  "$(jq -c '[.verb,.exit]' "$LAST_JOB_FILE")|$(grep -c 'gridcraft-bin did not install' <<<"$out")" '["install",1]|1'
reset_log yay; reset_log omarchy-pkg-aur-add
installed_now "photocraft-bin 0.21.0-1" "gridcraft-bin 0.18.0-1" "deckcraft-bin 1.0.0-1"
( job install deckcraft gridcraft ) >/dev/null 2>&1
expect_eq "0.5.7: an AUR app no repo ships still installs through omarchy-pkg-aur-add, in the same job" \
  "$?|$(calls omarchy-pkg-aur-add)|$(calls yay)" "0|deckcraft-bin|-S --noconfirm --needed -- aur/gridcraft-bin"

# Omarchy's update brought Omarchy's build, newer than the AUR's (or a higher pkgrel of the same version).
installed_now "wordcraft-bin 0.18.0-1"
expect_eq "0.5.7: installed newer than the AUR: no badge, no error" "$(app wordcraft '[.kind,.source,.updateReady]')" '["aur","bin",false]'
installed_now "wordcraft-bin 0.17.0-2"
expect_eq "0.5.7: a higher pkgrel of the AUR's version: no badge" "$(app wordcraft '.updateReady')" 'false'
aur_now wordcraft 0.19.0-1
expect_eq "0.5.7: the AUR's next release is offered again" "$(app wordcraft '[.aurVersion,.updateReady]')" '["0.19.0-1",true]'

# The AUR has no build of it (removed there, or no check yet): it follows its repo, as in 0.5.6.
installed_now "wordcraft-bin 0.16.0-1"
aur_now wordcraft ""
expect_eq "0.5.7: no AUR build: the app follows Omarchy's repo, as in 0.5.6" \
  "$(app wordcraft '[.kind,.repo,.source,.aurVersion]')" '["repo","omarchy","bin","0.16.0-1"]'
aur_now wordcraft 0.17.0-1

# The switch: on, the same machine behaves exactly as under 0.5.6.
FOLLOW_APP_REPOS=1; resync_memo
expect_eq "0.5.7: with FOLLOW_APP_REPOS on, Omarchy's build follows Omarchy's repo again, no badge" \
  "$(app wordcraft '[.kind,.repo,.aurVersion,.updateReady]')" '["repo","omarchy","0.16.0-1",false]'
FOLLOW_APP_REPOS=0; resync_memo

# The AUR versions are read again after the catalog is rewritten.
AUR_LOADED=1; AUR_OF=()
grep -v "^memospot" "$CATALOG" >"$CATALOG.tmp" && mv "$CATALOG.tmp" "$CATALOG"
reconcile_cache
expect_eq "0.5.7: a rewritten catalog is read again for the AUR's versions" "$AUR_LOADED" "0"
expect_eq "0.5.7: and the AUR's version decides again" "$(app wordcraft '.kind')" '"aur"'

FOLLOW_APP_REPOS=1
for f in installed sync-db fresh-db; do cp "$TMP/$f.before057" "$TMP/$f"; done
cp "$TMP/catalog.before057" "$CATALOG"; INSTALLED_LOADED=0; INSTALLED=(); resync_memo; AUR_LOADED=0; AUR_OF=()
rm -f "$REPO_LATEST"

# --- 0.5.8, 0.5.9 and 0.7: ArtCraft's list cannot be read; names only in the notification ----------

for f in installed sync-db fresh-db; do cp "$TMP/$f" "$TMP/$f.before058"; done
cp "$CATALOG" "$TMP/catalog.before058"
serve_list
printf '{"version":5,"type":"multiinfo","results":[{"Name":"photocraft-bin","Version":"2.0.0-1"}]}\n' >"$TMP/aur.json"
ids() { cut -f1 "$CATALOG" | sort | tr '\n' ' '; }
# An app only ArtCraft's list named, as a read of that list, signed, left it in the cache.
printf 'brushcraft\tBrushCraft\tFuture Craft app\tsuite\t1.2.3-1\t#111111\t#222222\t#333333\n' >>"$CATALOG"
signed_cache
ids_before=$(ids)
# A list in a layout this version does not know (here: the table renamed), signed by ArtCraft all the same.
printf 'schema = 3\n[[app]]\nid = "photocraft"\nname = "PhotoCraft"\n' >"$TMP/upstream.toml"
sign_list "$TMP/upstream.toml"
rm -f "$LIST_PROBLEM" "$REFRESH_FAILED"; list_due
refresh -f >/dev/null 2>&1
expect_eq "0.5.8: a list that downloads but holds no readable app is recorded" "$(problem)" "layout"
expect_eq "0.7: the last list read is used meanwhile, an app only ArtCraft's list named included" "$(ids)" "$ids_before"
expect_true "0.5.8: list says so, on stderr" "list 2>&1 >/dev/null | grep -q 'could not be read since .* (its layout changed?): using the last list read'"
expect_true "0.5.8: and so does check" "check 2>&1 >/dev/null | grep -q 'could not be read'"
expect_eq "0.7: the panel's state has the reason at once, and waits for the failure to last before it says so" \
  "$(state | jq -c '[.listProblem, .listUnreadable]')" '["layout",false]'
now=$(date +%s)
printf 'layout\t2026-11-11T08:45:32-03:00\t%s\t%s\n' "$((now - 90000))" "$((now - 60))" >"$LIST_PROBLEM"
expect_eq "0.5.9: once checks have failed for a day the panel's state says so" "$(state | jq -c '[.listProblem, .listUnreadable]')" '["layout",true]'
refresh -f >/dev/null 2>&1
expect_eq "0.5.9: a later check keeps the first failure's time, so 'since' stays true, and renews the latest" \
  "$(cut -f1-3 "$LIST_PROBLEM" | tr '\t' '|')|$(( $(cut -f4 "$LIST_PROBLEM") >= now ))" "layout|2026-11-11T08:45:32-03:00|$((now - 90000))|1"
expect_true "0.5.9: and list names it" "list 2>&1 >/dev/null | grep -q 'since 2026-11-11T08:45:32-03:00'"
# A check failed two days ago and none since (a notebook that slept): nothing lasted, the panel says nothing.
printf 'unreachable\t2026-11-11T08:45:32-03:00\t%s\t%s\n' "$((now - 200000))" "$((now - 199000))" >"$LIST_PROBLEM"
expect_eq "0.7: one failed check long ago is not a failure that lasts" "$(state | jq -c '[.listProblem, .listUnreadable]')" '["unreachable",false]'
printf 'whatever $(x)\tthen\n' >"$LIST_PROBLEM"
expect_eq "0.7: a marker that is not one of ours says nothing, in the panel or on the command line" \
  "$(state | jq -c '[.listProblem, .listUnreadable]')|$(list 2>&1 >/dev/null | wc -c)" '["",false]|0'
rm -f "$LIST_PROBLEM"

# 0.7: every way the list can fail is on record, each with its reason; the last list read stays.
cp "$ROOT/tests/fixtures/launcher-catalog-2026-12-06.toml" "$TMP/upstream.toml"
sign_list "$TMP/upstream.toml"
cp "$TMP/upstream.toml.sig" "$TMP/good.sig"
echo 22 >"$TMP/list-rc"; list_due
refresh -f >/dev/null 2>&1
expect_eq "0.7: the server answers with an error (the list of 0.6.7, gone on 2026-11-27, left no trace): moved" \
  "$?|$(problem)|$(ids)" "0|moved|$ids_before"
expect_true "0.7: list says the server answers with an error" "list 2>&1 >/dev/null | grep -q 'has the list moved?'"
rm -f "$LIST_PROBLEM"; echo 7 >"$TMP/list-rc"
refresh -f >/dev/null 2>&1
expect_eq "0.7: no answer from the list's server: unreachable, and the check itself succeeds" "$?|$(problem)|$(ids)" "0|unreachable|$ids_before"
rm -f "$LIST_PROBLEM"; echo 28 >"$TMP/list-rc"
refresh -f >/dev/null 2>&1
expect_eq "0.7: a time-out is no answer either" "$(problem)" "unreachable"
rm -f "$LIST_PROBLEM" "$TMP/list-rc"; echo 22 >"$TMP/sig-rc"
refresh -f >/dev/null 2>&1
expect_eq "0.7: a list without its signature is not used" "$(problem)|$(ids)" "signature|$ids_before"
expect_true "0.7: list says the signature is missing or wrong" "list 2>&1 >/dev/null | grep -q 'its signature is missing or wrong'"
rm -f "$LIST_PROBLEM"; echo 28 >"$TMP/sig-rc"
refresh -f >/dev/null 2>&1
expect_eq "0.7: a signature that did not arrive (no answer) is the server not answering" "$(problem)" "unreachable"
rm -f "$LIST_PROBLEM" "$TMP/sig-rc"
sed -i 's/^tagline = "Image editing"$/tagline = "Image editinG"/' "$TMP/upstream.toml"
refresh -f >/dev/null 2>&1
expect_eq "0.7: one byte changed after ArtCraft signed: refused, nothing of it is used" \
  "$(problem)|$(awk -F'\t' '$1 == "photocraft" { print $3 }' "$CATALOG")" "signature|Image editing"
cp "$ROOT/tests/fixtures/launcher-catalog-2026-12-06.toml" "$TMP/upstream.toml"
rm -f "$LIST_PROBLEM"; { head -c 150 /dev/zero | base64 -w0; echo; } >"$TMP/upstream.toml.sig"
refresh -f >/dev/null 2>&1
expect_eq "0.7: a signature over its bound is refused" "$(wc -c <"$TMP/upstream.toml.sig" | awk '{ print ($1 > 128) }')|$(problem)" "1|signature"
rm -f "$LIST_PROBLEM"; printf 'not base64 at all!\n' >"$TMP/upstream.toml.sig"
refresh -f >/dev/null 2>&1
expect_eq "0.7: so is one that is not a signature" "$(problem)" "signature"
rm -f "$LIST_PROBLEM"; { head -c 64 /dev/zero | base64 -w0; echo; } >"$TMP/upstream.toml.sig"
refresh -f >/dev/null 2>&1
expect_eq "0.7: and 64 bytes that are not ArtCraft's signature of this list" "$(problem)" "signature"
openssl genpkey -algorithm ed25519 -out "$TMP/other-key.pem" 2>/dev/null
openssl pkeyutl -sign -inkey "$TMP/other-key.pem" -rawin -in "$TMP/upstream.toml" 2>/dev/null | base64 -w0 >"$TMP/upstream.toml.sig"
rm -f "$LIST_PROBLEM"
refresh -f >/dev/null 2>&1
expect_eq "0.7: a list signed with another key is refused" "$(problem)" "signature"
expect_eq "0.7: the pinned key is an Ed25519 public key, and the suite's signatures do not pass it" \
  "$(openssl pkey -pubin -in <(printf '%s\n' "$ARTCRAFT_PUBLIC_KEY") -noout -text 2>/dev/null | head -1)|$(CATALOG_PUBLIC_KEY=$ARTCRAFT_PUBLIC_KEY verify_list "$TMP/upstream.toml" "$TMP/good.sig"; echo $?)" \
  "ED25519 Public-Key:|1"
expect_eq "0.7: nothing of a refused download is left in the cache folder" "$(find "$CACHE_DIR" -maxdepth 1 -name 'list.*' | wc -l)" "0"

# 0.7.1, the marketplace review of 0.7.0 (omacom/omarchy-plugin-marketplace#17199): 0.7.0 kept, after a
# signature check that failed, whatever the cache held, and a cache from 0.6.7 or earlier came from lists
# nobody signed. Until a signed list is read the choice is the list that comes with OmarCraft, nothing else.
cp "$CATALOG" "$TMP/catalog.signed"
never_signed                                   # the same cache, as 0.6.7 left it: no signed list behind it
rm -f "$LIST_PROBLEM"
refresh -f >/dev/null 2>&1                     # the list is served with another key's signature
expect_eq "0.7.1: a signature check that fails with no signed list ever read leaves the bundled list only" \
  "$?|$(problem)|$(grep -c '^brushcraft' "$CATALOG")|$(cut -f1 "$CATALOG" | cmp -s - <(builtin_rows | cut -f1) && echo bundled)" "0|signature|0|bundled"
expect_true "0.7.1: list says which list it uses then" "list 2>&1 >/dev/null | grep -q 'its signature is missing or wrong): using the list that comes with OmarCraft'"
reset_log omarchy-pkg-aur-add; reset_log yay; reset_log omarchy-launch-floating-terminal-with-presentation
"$ROOT/bin/omarcraft" install brushcraft >/dev/null 2>&1; rc_front=$?
"$ROOT/bin/omarcraft" job install brushcraft >/dev/null 2>&1; rc_job=$?
expect_eq "0.7.1: the app an unsigned list named installs neither from the panel's command nor from the job's" \
  "$rc_front|$rc_job|$(calls omarchy-pkg-aur-add | wc -l)|$(calls yay | wc -l)|$(calls omarchy-launch-floating-terminal-with-presentation | wc -l)" "1|1|0|0|0"
expect_eq "0.7.1: the panel's state does not offer it" "$(state | jq -c '[.apps[] | select(.id == "brushcraft")] | length')" "0"
# And the cache alone, read again by any command, never brings it back.
cp "$TMP/catalog.signed" "$CATALOG"
state >/dev/null
expect_eq "0.7.1: nor does a cache that names it, while no signed list is on record" "$(grep -c '^brushcraft' "$CATALOG")" "0"
# A cache a version of the signed era wrote (format 8 on) keeps its list through an update: the read is due
# again, and the app the signed list named stays meanwhile.
cp "$TMP/catalog.signed" "$CATALOG"; signed_cache
printf '9\n' >"$CATALOG_FORMAT_FILE"
ensure_cache
expect_eq "0.7.1: a cache with a signed list keeps it over an update, and the list is read again at the next check" \
  "$(grep -c '^brushcraft' "$CATALOG")|$([[ -n $(find "$LIST_READ" -mmin +"$LIST_MAX_AGE_MINUTES" 2>/dev/null) ]] && echo due)|$(cat "$CATALOG_FORMAT_FILE")" "1|due|8"
rm -f "$LIST_PROBLEM"

# A list that reads, with ArtCraft's signature: used, and everything on record is cleared.
cp "$TMP/good.sig" "$TMP/upstream.toml.sig"
refresh -f >/dev/null 2>&1
expect_true "0.5.8: a readable list clears it" "[[ ! -e '$LIST_PROBLEM' ]]"
expect_eq "0.5.8: and nothing is said any more" "$(list 2>&1 >/dev/null | wc -c)" "0"
expect_eq "0.5.9: nor in the panel's state" "$(state | jq -c '[.listProblem, .listUnreadable]')" '["",false]'
expect_eq "0.7: the list's 22 apps and the 3 tools beyond ArtCraft; an app the list no longer names is gone" \
  "$(wc -l <"$CATALOG")|$(grep -c '^brushcraft' "$CATALOG")" "25|0"
expect_eq "0.5.9: MailCraft and AniCraft come from the list" "$(cut -f1,4 "$CATALOG" | grep -E '^(anicraft|mailcraft)	' | tr '\t\n' ': ')" \
  "anicraft:suite mailcraft:community "
st=$(state)
expect_eq "0.5.9: MailCraft is an Office app with its own desktop id and glyph" \
  "$(jq -c '.apps[] | select(.id=="mailcraft") | [.group,.upstreamGroup,.desktopId,.glyph,.color]' <<<"$st")" \
  "[\"office\",\"community\",\"io.github.billsecond.mailcraft\",\"$(printf '\U000f01ee')\",\"#0f68f0\"]"
expect_eq "0.5.9: AniCraft is a Creative app" \
  "$(jq -c '.apps[] | select(.id=="anicraft") | [.group,.upstreamGroup,.desktopId,.glyph,.color]' <<<"$st")" \
  "[\"creative\",\"suite\",\"ai.storyteller.anicraft\",\"$(printf '\U000f0937')\",\"#dac604\"]"
expect_eq "0.7: NoteCraft is an Office app from the community, hidden while nobody packaged it" \
  "$(jq -c '.apps[] | select(.id=="notecraft") | [.group,.upstreamGroup,.desktopId,.glyph,.aurVersion,.installed]' <<<"$st")" \
  "[\"office\",\"community\",\"com.alientechsoftware.notecraft\",\"$(printf '\U000f082e')\",\"\",false]"
expect_eq "0.7: StencilCraft and LoopCraft are Creative apps with their glyphs" \
  "$(jq -c '[.apps[] | select(.id=="stencilcraft" or .id=="loopcraft") | [.group,.glyph]]' <<<"$st")" \
  "[[\"creative\",\"$(printf '\U000f0a6b')\"],[\"creative\",\"$(printf '\U000f07da')\"]]"

# The signature covers the file's exact bytes: a list ending in two more newlines, signed as it is, reads (a
# shell variable would have dropped them, and the check with them).
{ cat "$ROOT/tests/fixtures/launcher-catalog-2026-12-06.toml"; printf '\n\n'; } >"$TMP/upstream.toml"
sign_list "$TMP/upstream.toml"
list_due
refresh -f >/dev/null 2>&1
expect_eq "0.7: the signature is checked over the downloaded bytes, trailing newlines included" "$(problem)|$(wc -l <"$CATALOG")" "|25"

# Read once a day: the list is 644 KB and changes when ArtCraft adds an app; the versions are asked at every check.
expect_true "0.7: a list that was read is on record as read" "[[ -f '$LIST_READ' ]]"
reset_log curl
refresh -f >/dev/null 2>&1
expect_eq "0.7: the next check asks the AUR and leaves the list alone, keeping what it read" \
  "$(calls curl | grep -c launcher-catalog)|$(calls curl | grep -c aur.archlinux.org)|$(wc -l <"$CATALOG")" "0|1|25"
touch -d '-21 hours' "$LIST_READ"; reset_log curl
refresh -f >/dev/null 2>&1
expect_eq "0.7: a day later the list and its signature are read again" "$(calls curl | grep -c launcher-catalog)" "2"
echo 22 >"$TMP/list-rc"; touch -d '-21 hours' "$LIST_READ"
refresh -f >/dev/null 2>&1
rm -f "$TMP/list-rc"; reset_log curl
refresh -f >/dev/null 2>&1
expect_eq "0.7: while the list cannot be read every check tries again, and the first good one clears the record" \
  "$(calls curl | grep -c launcher-catalog)|$(problem)" "2|"
# The list read, the AUR silent: the check failed and kept the old cache, so the list is still due.
list_due; echo 7 >"$TMP/aur-rc"
refresh -f >/dev/null 2>&1
expect_eq "0.7: a check the AUR failed does not count as a read of the list" \
  "$?|$([[ -n $(find "$LIST_READ" -mmin +"$LIST_MAX_AGE_MINUTES" 2>/dev/null) ]] && echo due)" "1|due"
rm -f "$TMP/aur-rc" "$REFRESH_FAILED"
refresh -f >/dev/null 2>&1

# The update from 0.5.8 to 0.6.7: their marker for an unreadable list goes, and the list is read at once.
# (0.5.8 wrote it at every check from 2026-11-11 on; after 2026-11-27 no 0.6.7 could clear it, so an install
# updated from 0.5.8 said "Could not read ArtCraft's app list" for good.)
printf '2026-11-28T12:22:22-03:00\n' >"$LEGACY_PARSE_FAILED"
printf '7\n' >"$CATALOG_FORMAT_FILE"
ensure_cache
expect_eq "0.7: the update removes the marker 0.5.8 left, and reads the list at its first check" \
  "$([[ -e $LEGACY_PARSE_FAILED ]] && echo kept)|$([[ -e $LIST_READ ]] && echo read)|$(cat "$CATALOG_FORMAT_FILE")|$(state | jq -c .listUnreadable)" "||8|false"
refresh -f >/dev/null 2>&1

installed_now "photocraft-bin 1.0.0-1"
rm -f "$NOTIFIED"; reset_log omarchy-notification-send
out=$(check --notify 2>/dev/null)
expect_eq "0.5.8: check still prints the versions" "$out" "PhotoCraft 1.0.0-1 → 2.0.0-1"
expect_true "0.5.8: the notification names the app, without versions" \
  "calls omarchy-notification-send | grep -q PhotoCraft && ! calls omarchy-notification-send | grep -q '→'"

stub curl 7
for f in installed sync-db fresh-db; do cp "$TMP/$f.before058" "$TMP/$f"; done
cp "$TMP/catalog.before058" "$CATALOG"; INSTALLED_LOADED=0; INSTALLED=(); resync_memo; AUR_LOADED=0; AUR_OF=()
rm -f "$NOTIFIED" "$LIST_PROBLEM" "$REFRESH_FAILED" "$TMP/upstream.toml" "$TMP/upstream.toml.sig" "$TMP/good.sig" "$TMP/aur.json"
touch "$LIST_READ"

# --- 0.5.7: deadlines (the marketplace review of 0.5.6, #14528) ---------------------------------------

cp "$REPO_LATEST" "$TMP/repo-latest.before-deadline" 2>/dev/null || : >"$TMP/repo-latest.before-deadline"
touch "$TMP/checkupdates-slow"
saved_deadline=$REPO_CHECK_SECONDS; REPO_CHECK_SECONDS=1
started=$SECONDS
repo_check; rc=$?
elapsed=$(( SECONDS - started ))
REPO_CHECK_SECONDS=$saved_deadline
rm -f "$TMP/checkupdates-slow"
expect_eq "0.5.7: a checkupdates run that never ends is stopped at its deadline and counts as a failed check" "$rc" "1"
expect_true "0.5.7: and within seconds, not when the mirror stops ($elapsed s)" "(( $elapsed <= 4 ))"
expect_true "0.5.7: the previous answer is kept" "cmp -s '$TMP/repo-latest.before-deadline' '$REPO_LATEST' || [[ ! -s '$TMP/repo-latest.before-deadline' && ! -s '$REPO_LATEST' ]]"
expect_true "0.5.7: no checkupdates is left running" "! pgrep -f -- '$TMP/bin/checkupdates' >/dev/null"
expect_true "0.5.7: checkupdates has a total deadline in the script" "grep -q 'timeout --kill-after=10 \"\$REPO_CHECK_SECONDS\" checkupdates' '$ROOT/bin/omarcraft'"
reset_log setsid; rm -f "$REFRESH_LOCK"
refresh_detached
for _ in $(seq 40); do calls setsid | grep -q ' poke' && break; read -rt 0.05 <> <(:) || true; done   # it starts in the background
expect_true "0.5.7: a background refresh runs under its own deadline" \
  "calls setsid | grep -q 'timeout --kill-after=10' && calls setsid | grep -q ' $REFRESH_DEADLINE_SECONDS'"
expect_true "0.5.7: the panel ends a check or a catalog refresh that outlives its watchdog" \
  "grep -q 'catalogProc.running && now - root.catalogStartedAt > root.watchdogMs) catalogProc.running = false' '$ROOT/Service.qml' && grep -q 'checkProc.running && now - root.checkStartedAt > root.watchdogMs) checkProc.running = false' '$ROOT/Service.qml'"

# --- hygiene -----------------------------------------------------------------------------------

expect_eq "no privilege strings in the script" \
  "$(grep -cE '(^|[^a-z-])(sudo|pkexec)([^a-z-]|$)|pacman -R|pacman -S([^ip]|$)' "$ROOT/bin/omarcraft")" "0"
expect_eq "the helper is called in three places: installing an AUR package a repo also ships, and for the update job AUR packages and one repo package" \
  "$(grep -E '(^|[^a-z-])yay ' "$ROOT/bin/omarcraft" | grep -oE 'yay -[SU] --noconfirm' | tr '\n' '|')" "yay -S --noconfirm|yay -U --noconfirm|yay -S --noconfirm|"
expect_eq "manifest id" "$(jq -r .id "$ROOT/manifest.json")" "omarcraft.productivity"
expect_eq "IPC target matches the manifest id" "$IPC_TARGET" "$(jq -r .id "$ROOT/manifest.json")"
[[ -x $ROOT/bin/omarcraft ]] && ok "bin/omarcraft is executable" || fail "bin/omarcraft is executable"

# --- optional Omarchy menu section -------------------------------------------------------------

mkdir -p "$(dirname "$MENU_FILE")"
printf '{\n  // user comment\n  "personal": {"icon":"x","label":"Personal"},\n}\n' >"$MENU_FILE"
cp "$MENU_FILE" "$TMP/original.jsonc"
setup_menu >/dev/null
parse_menu_jsonc "$MENU_FILE" && ok "menu section parses as Omarchy JSONC" || fail "menu section parses as Omarchy JSONC"
grep -q '"personal"' "$MENU_FILE" && ok "user entries kept" || fail "user entries kept"
expect_eq "menu section has 8 entries" "$(grep -c '^  "\(install\.\)\{0,1\}omarcraft' "$MENU_FILE")" "8"
cp "$MENU_FILE" "$TMP/once.jsonc"
setup_menu >/dev/null
cmp -s "$MENU_FILE" "$TMP/once.jsonc" && ok "setup-menu is idempotent" || fail "setup-menu is idempotent"
remove_menu
cmp -s "$MENU_FILE" "$TMP/original.jsonc" && ok "remove-menu restores the file" || fail "remove-menu restores the file"

# --- 0.6.7: quiet updates, opt-in: ArtCraft's apps leave their updates to OmarCraft and Omarchy ----------
# The apps read the ArtCraft Launcher's version file; an entry other than "Stable" makes an app offer no update
# itself (craft-update's pins.rs). OmarCraft writes it only when asked, and only its own entries.

VF="$XDG_DATA_HOME/ArtCraft/versions/versions.json"
expect_true "0.6.7: no command so far wrote ArtCraft's version file (quiet updates are off by default)" "[[ ! -e '$VF' ]]"
expect_eq "0.6.7: status says off" "$("$ROOT/bin/omarcraft" quiet-updates status)" "Quiet updates are off: ArtCraft's apps offer their own updates."
installed_now "photocraft-bin 1.0.0-1" "wordcraft-bin 1.0.0-1" "solidcraft-bin 1.0.0-1" "mailcraft-bin 1.0.0-1" "typesetter 0.15.2-1"
"$ROOT/bin/omarcraft" quiet-updates on >/dev/null
expect_eq "0.6.7: on lists the installed ArtCraft apps only: no community app with an updater of its own, no tool beyond ArtCraft" \
  "$(jq -c .apps "$VF")" '{"photocraft":{"ManagedBy":"OmarCraft"},"wordcraft":{"ManagedBy":"OmarCraft"}}'
expect_eq "0.6.7: and records them as its own" "$(tr '\n' ' ' <"$QUIET_FILE")" "photocraft wordcraft "
expect_true "0.6.7: status names them" "\"\$ROOT/bin/omarcraft\" quiet-updates status | grep -q 'on for PhotoCraft, WordCraft:'"
cp "$VF" "$TMP/vf.once"
"$ROOT/bin/omarcraft" quiet-updates on >/dev/null
expect_true "0.6.7: on again changes nothing" "cmp -s '$VF' '$TMP/vf.once'"

rm -f "$QUIET_FILE"
printf '{"apps":{"wordcraft":{"Pinned":"v0.1.0"},"x-craft":"Nightly"},"future":1}\n' >"$VF"
"$ROOT/bin/omarcraft" quiet-updates on >/dev/null
expect_eq "0.6.7: an app pinned in the launcher, another app's entry and keys it does not know are kept" \
  "$(jq -c . "$VF")" '{"apps":{"wordcraft":{"Pinned":"v0.1.0"},"x-craft":"Nightly","photocraft":{"ManagedBy":"OmarCraft"}},"future":1}'
expect_eq "0.6.7: only its own entry is recorded" "$(tr '\n' ' ' <"$QUIET_FILE")" "photocraft "

installed_now "photocraft-bin 1.0.0-1" "wordcraft-bin 1.0.0-1" "deckcraft-bin 1.0.0-1"
write_job install deckcraft; end_job 0
expect_eq "0.6.7: after an install, the new app is listed" "$(jq -c .apps.deckcraft "$VF")" '{"ManagedBy":"OmarCraft"}'
installed_now "wordcraft-bin 1.0.0-1" "deckcraft-bin 1.0.0-1"
write_job remove photocraft; end_job 0
expect_eq "0.6.7: after a removal its entry goes; the launcher's pin stays" "$(jq -c '[.apps.photocraft, .apps.wordcraft]' "$VF")" '[null,{"Pinned":"v0.1.0"}]'
printf 'not json\n' >"$VF"
write_job update wordcraft; end_job 0
expect_eq "0.6.7: a version file that is not the launcher's never changes how a job ended, and is left as it is" \
  "$(jq -c .exit "$LAST_JOB_FILE")|$(cat "$VF")" "0|not json"
rm -f "$QUIET_FILE"
"$ROOT/bin/omarcraft" quiet-updates on >/dev/null 2>&1
expect_eq "0.6.7: on refuses such a file and stays off" "$?|$(cat "$VF")|$([[ -e $QUIET_FILE ]] && echo on || echo off)" "1|not json|off"

rm -f "$VF" "$QUIET_FILE"; installed_now "photocraft-bin 1.0.0-1"
"$ROOT/bin/omarcraft" quiet-updates on >/dev/null
"$ROOT/bin/omarcraft" quiet-updates off >/dev/null
expect_eq "0.6.7: off takes its entries out; a file with nothing else goes" \
  "$([[ -e $VF ]] && echo kept || echo gone)|$([[ -e $QUIET_FILE ]] && echo on || echo off)" "gone|off"
printf '{"apps":{"wordcraft":{"Pinned":"v0.1.0"}}}\n' >"$VF"
"$ROOT/bin/omarcraft" quiet-updates on >/dev/null
"$ROOT/bin/omarcraft" quiet-updates off >/dev/null
expect_eq "0.6.7: and leaves what it did not write" "$(jq -c . "$VF")" '{"apps":{"wordcraft":{"Pinned":"v0.1.0"}}}'
rm -f "$VF" "$QUIET_FILE"
CRAFT_VERSIONS_FILE="$TMP/alt-versions.json" "$ROOT/bin/omarcraft" quiet-updates on >/dev/null
expect_eq "0.6.7: the file CRAFT_VERSIONS_FILE names is the one written, as the apps read that one" \
  "$(jq -c .apps "$TMP/alt-versions.json")|$([[ -e $VF ]] && echo default || echo none)" '{"photocraft":{"ManagedBy":"OmarCraft"}}|none'
CRAFT_VERSIONS_FILE="$TMP/alt-versions.json" "$ROOT/bin/omarcraft" quiet-updates off >/dev/null
expect_true "0.6.7: and the one off cleans" "[[ ! -e '$TMP/alt-versions.json' && ! -e '$QUIET_FILE' ]]"
rm -f "$LAST_JOB_FILE" "$TMP/vf.once"

# --- 0.7.2: quiet updates cover NoteCraft too, and follow what is installed at every check ---------------
# NoteCraft is a community app that reads the launcher's version file the way ArtCraft's own apps do (its own
# copy of craft-update's pins.rs; its 0.0.41 build, started with OmarCraft's entry, offered nothing and asked
# nothing). 0.6.7 to 0.7.1 listed ArtCraft's own apps only, so on a machine with quiet updates on NoteCraft
# went on offering its updates, hours before a package had them (the author, 2026-12-22).
installed_now "photocraft-bin 1.0.0-1" "notecraft-bin 1.0.0-1" "solidcraft-bin 1.0.0-1" "mailcraft-bin 1.0.0-1"
"$ROOT/bin/omarcraft" quiet-updates on >/dev/null
expect_eq "0.7.2: on lists NoteCraft with ArtCraft's own apps; SolidCraft and MailCraft, which do not read the file, stay out" \
  "$(jq -c .apps "$VF")" '{"photocraft":{"ManagedBy":"OmarCraft"},"notecraft":{"ManagedBy":"OmarCraft"}}'
expect_true "0.7.2: status names it" "\"\$ROOT/bin/omarcraft\" quiet-updates status | grep -q 'on for PhotoCraft, NoteCraft:'"
installed_now "photocraft-bin 1.0.0-1" "solidcraft-bin 1.0.0-1"
write_job remove notecraft; end_job 0
expect_eq "0.7.2: after its removal NoteCraft's entry goes, like any other" "$(jq -c .apps "$VF")" '{"photocraft":{"ManagedBy":"OmarCraft"}}'

# An install that had quiet updates on before 0.7.2: the version file and the record as 0.7.1 left them, with
# NoteCraft installed and not listed. No job runs; the next check lists it.
installed_now "photocraft-bin 1.0.0-1" "notecraft-bin 1.0.0-1"
printf '{"apps":{"photocraft":{"ManagedBy":"OmarCraft"}}}\n' >"$VF"; printf 'photocraft\n' >"$QUIET_FILE"
fake_aur '{"version":5,"type":"multiinfo","results":[{"Name":"photocraft-bin","Version":"1.0.0-1"},{"Name":"notecraft-bin","Version":"1.0.0-1"}]}'
rm -f "$REFRESH_FAILED"
refresh -f >/dev/null 2>&1
expect_eq "0.7.2: the first check after the update lists NoteCraft, without a job" \
  "$?|$(jq -c .apps "$VF")|$(tr '\n' ' ' <"$QUIET_FILE")" \
  '0|{"photocraft":{"ManagedBy":"OmarCraft"},"notecraft":{"ManagedBy":"OmarCraft"}}|photocraft notecraft '
cp "$VF" "$TMP/vf.once"
refresh -f >/dev/null 2>&1
expect_true "0.7.2: a check with nothing to change leaves the file as it is" "cmp -s '$VF' '$TMP/vf.once'"
# Installed or removed outside OmarCraft (Omarchy's update, a package command): no job ends, the check follows.
installed_now "notecraft-bin 1.0.0-1" "deckcraft-bin 1.0.0-1"
refresh -f >/dev/null 2>&1
expect_eq "0.7.2: a check lists an app installed outside OmarCraft and takes out one removed outside it" \
  "$(jq -c '.apps | keys' "$VF")" '["deckcraft","notecraft"]'
printf '{"apps":{"notecraft":{"Pinned":"v0.0.40"}}}\n' >"$VF"; : >"$QUIET_FILE"
refresh -f >/dev/null 2>&1
expect_eq "0.7.2: a check leaves an app pinned in the launcher as the launcher has it" \
  "$(jq -c .apps "$VF")|$(tr '\n' ' ' <"$QUIET_FILE")" '{"notecraft":{"Pinned":"v0.0.40"},"deckcraft":{"ManagedBy":"OmarCraft"}}|deckcraft '
printf 'not json\n' >"$VF"
refresh -f >/dev/null 2>&1
expect_eq "0.7.2: a version file that is not the launcher's never changes how a check ended, and is left as it is" \
  "$?|$(cat "$VF")" "0|not json"
# Off: a check writes nothing there, as before.
rm -f "$VF" "$QUIET_FILE"
refresh -f >/dev/null 2>&1
expect_true "0.7.2: with quiet updates off a check writes no version file" "[[ ! -e '$VF' && ! -e '$QUIET_FILE' ]]"
stub curl 7
rm -f "$TMP/vf.once" "$REFRESH_FAILED" "$LAST_JOB_FILE"

# --- 0.7.3: off stays off while a check runs, and Planify's notice is held -------------------------------
# The marketplace review of 0.7.2 (omacom/omarchy-plugin-marketplace#19348): a check that had started before
# `off` ended after it, and wrote the marker and the entries back.
QUIET="$ROOT/bin/omarcraft"
# The network of this section: the AUR answers, Flathub answers with $TMP/flathub.json (no such file: no
# answer), nothing else does. While $TMP/flathub-hold is there Flathub keeps the check waiting, and
# $TMP/flathub-asked says that it is.
cat >"$TMP/bin/curl" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$TMP/log/curl"
case "\$*" in
  *flathub.org*)
    if [[ -f "$TMP/flathub-hold" ]]; then
      : >"$TMP/flathub-asked"
      for _ in {1..500}; do [[ -f "$TMP/flathub-hold" ]] || break; sleep 0.02; done
    fi
    [[ -f "$TMP/flathub.json" ]] || exit 7
    cat "$TMP/flathub.json" ;;
  *aur.archlinux.org*) echo '{"version":5,"type":"multiinfo","results":[{"Name":"photocraft-bin","Version":"1.0.0-1"}]}' ;;
  *) exit 7 ;;
esac
STUB
chmod +x "$TMP/bin/curl"
# Flathub's releases now, "version date" each, in the order Flathub lists them; its timestamps are strings.
flathub_has() {
  local r out=()
  for r in "$@"; do out+=("{\"version\":\"${r% *}\",\"timestamp\":\"$(date -u -d "${r##* }" +%s)\"}"); done
  (IFS=,; printf '{"id":"io.github.alainm23.planify","releases":[%s]}\n' "${out[*]}") >"$TMP/flathub.json"
}
flathub_calls() { calls curl | grep -c flathub.org; }
setting() { cat "$TMP/planify-setting" 2>/dev/null || echo "not there"; }
quiet_now() { printf '%s|%s|%s' "$([[ -e $QUIET_FILE ]] && echo on || echo off)" "$(jq -c '.apps | keys' "$VF" 2>/dev/null || echo none)" "$(setting)"; }
wait_for() { local _; for _ in {1..500}; do [[ -e $1 ]] && return 0; sleep 0.02; done; return 1; }

installed_now "photocraft-bin 1.0.0-1" "planify 4.21.0-1"
: >"$TMP/planify-setting"
flathub_has "4.22.0 2026-12-23" "4.21.3 2026-12-08"
"$QUIET" quiet-updates on >"$TMP/quiet.out"
expect_eq "0.7.3: on lists the apps and holds Planify's notice" "$(quiet_now)" 'on|["photocraft"]|4.22.0'
expect_true "0.7.3: and says so" "grep -q \"^Planify: its notice for 4.22.0 is dismissed, in Planify's own setting.\$\" '$TMP/quiet.out'"
expect_eq "0.7.3: it records what it stored and what was there" "$(cat "$QUIET_PLANIFY")" '{"set":"4.22.0","before":""}'

# The review's case, with the real commands: the check is past its first look at the marker, waits for Flathub,
# and has something to write (a newer Planify, a new app) when the user turns quiet updates off.
flathub_has "4.23.0 2027-01-10" "4.22.0 2026-12-23"
installed_now "photocraft-bin 1.0.0-1" "wordcraft-bin 1.0.0-1" "planify 4.21.0-1"
: >"$TMP/flathub-hold"; rm -f "$TMP/flathub-asked"
"$QUIET" refresh -f >/dev/null 2>&1 & running=$!
wait_for "$TMP/flathub-asked"; asked=$?
"$QUIET" quiet-updates off >"$TMP/quiet.out"; off_rc=$?
rm -f "$TMP/flathub-hold"; wait "$running"
expect_eq "0.7.3: quiet updates turned off while a check runs stay off when it ends, with nothing written back (the review of 0.7.2)" \
  "$?|$asked|$off_rc|$(quiet_now)|$([[ -e $QUIET_PLANIFY ]] && echo record || echo none)" "0|0|0|off|none||none"
"$QUIET" refresh -f >/dev/null 2>&1
expect_eq "0.7.3: and the next check leaves them off" "$(quiet_now)" "off|none|"

# A job ends the same way: its step waits for the lock while `off` holds it, and finds quiet updates off.
"$QUIET" quiet-updates on >/dev/null
exec 8>"$QUIET_LOCK"; flock 8
(write_job install wordcraft; end_job 0) 8>&- & running=$!
wait_for "$LAST_JOB_FILE"; sleep 0.3
rm -f "$QUIET_FILE" "$VF" "$QUIET_PLANIFY"; : >"$TMP/planify-setting"        # what off does under the lock
exec 8>&-; wait "$running"
expect_eq "0.7.3: a job that ends while off runs writes nothing back either" "$(quiet_now)" "off|none|"

# The other order: a check is writing, off waits for it and then takes out everything it wrote.
"$QUIET" quiet-updates on >/dev/null
exec 8>"$QUIET_LOCK"; flock 8
"$QUIET" quiet-updates off >/dev/null 8>&- & running=$!
sleep 0.5
expect_eq "0.7.3: off waits for a check that is writing" "$(quiet_now)" 'on|["photocraft","wordcraft"]|4.23.0'
exec 8>&-; wait "$running"
expect_eq "0.7.3: and then takes out what it wrote" "$?|$(quiet_now)" "0|off|none|"

# The lock never comes free: off says so and changes nothing; a check ends well without the step.
"$QUIET" quiet-updates on >/dev/null
exec 8>"$QUIET_LOCK"; flock 8
out=$( (QUIET_LOCK_SECONDS=1; quiet_off) 8>&- 2>&1); rc=$?
expect_eq "0.7.3: off that cannot get the lock fails, says so and leaves quiet updates on" "$rc|$out|$(quiet_now)" \
  '1|omarcraft: another OmarCraft run is writing quiet updates; they are still on, try again|on|["photocraft","wordcraft"]|4.23.0'
installed_now "photocraft-bin 1.0.0-1" "planify 4.21.0-1"
(QUIET_LOCK_SECONDS=1; refresh -f) >/dev/null 2>&1 8>&-
expect_eq "0.7.3: a check that cannot get it ends well and writes nothing there" "$?|$(quiet_now)" '0|on|["photocraft","wordcraft"]|4.23.0'
exec 8>&-

# Planify's notice, check by check.
"$QUIET" quiet-updates off >/dev/null
printf '4.21.3' >"$TMP/planify-setting"                       # a version the user dismissed before
flathub_has "4.22.0 2026-12-23" "4.21.3 2026-12-08"
"$QUIET" quiet-updates on >/dev/null
flathub_has "4.23.0 2027-01-10" "4.22.0 2026-12-23"
"$QUIET" refresh -f >/dev/null 2>&1
expect_eq "0.7.3: a check follows the version Planify announces, and keeps what the user had" "$(setting)|$(cat "$QUIET_PLANIFY")" \
  '4.23.0|{"set":"4.23.0","before":"4.21.3"}'
"$QUIET" quiet-updates off >/dev/null
expect_eq "0.7.3: off puts back what the user had dismissed" "$(quiet_now)" "off|none|4.21.3"

"$QUIET" quiet-updates on >/dev/null
printf '4.24.0' >"$TMP/planify-setting"                       # the user pressed Dismiss before a check came by
flathub_has "4.24.0 2027-01-20" "4.23.0 2027-01-10"
"$QUIET" refresh -f >/dev/null 2>&1
"$QUIET" quiet-updates off >/dev/null
expect_eq "0.7.3: a version the user dismissed is the user's: off leaves it" "$(setting)" "4.24.0"

# Planify goes by the date, so the same choice is made here, also when a date is wrong (Flathub, 2026-12-29).
: >"$TMP/planify-setting"
flathub_has "4.22.1 2026-10-13" "4.22.0 2026-12-23" "4.21.3 2026-12-08" "4.21.2 2026-12-03"
"$QUIET" quiet-updates on >/dev/null
expect_eq "0.7.3: the version is the one Planify announces, the latest by date" "$(setting)" "4.22.0"

# No answer, or one that is not a version: nothing changes and the check ends well.
rm -f "$TMP/flathub.json"
"$QUIET" refresh -f >/dev/null 2>&1
expect_eq "0.7.3: Flathub does not answer: the check ends well and the setting stays" "$?|$(setting)" "0|4.22.0"
bad=""
for body in 'not json' '{"releases":[]}' '{"releases":"x"}' '{}' '[1]' "{\"releases\":[{\"version\":\"5' rm\",\"timestamp\":\"9\"}]}" \
  '{"releases":[{"version":"5.0\n6","timestamp":"9"}]}' "{\"releases\":[{\"version\":\"$(printf '9%.0s' {1..80})\",\"timestamp\":\"9\"}]}" \
  '{"releases":[{"version":"5.0","timestamp":"soon"}]}' '{"releases":[{"timestamp":"9"}]}'; do
  printf '%s\n' "$body" >"$TMP/flathub.json"
  quiet_follow check >/dev/null 2>&1
  [[ $(setting) == 4.22.0 ]] || bad+="[$body] "
done
expect_eq "0.7.3: an answer that is not Flathub's, or not a version, is never stored" "$bad" ""
head -c $((PLANIFY_MAX_BYTES + 10)) /dev/zero | tr '\0' ' ' >"$TMP/flathub.json"; printf '{"releases":[{"version":"5.0","timestamp":"9"}]}' >>"$TMP/flathub.json"
quiet_follow check >/dev/null 2>&1
expect_eq "0.7.3: nor is one longer than the bound" "$(setting)" "4.22.0"

# Without a session bus gsettings says it worked and nothing is stored: no record of a write that did not happen.
"$QUIET" quiet-updates off >/dev/null
flathub_has "4.22.0 2026-12-23"
: >"$TMP/gsettings-deaf"
"$QUIET" quiet-updates on >"$TMP/quiet.out"
expect_eq "0.7.3: a setting that does not take is not recorded, and status does not claim it" \
  "$([[ -e $QUIET_PLANIFY ]] && echo record || echo none)|$(grep -c '^Planify: its notice is dismissed at the next check' "$TMP/quiet.out")" "none|1"
rm -f "$TMP/gsettings-deaf"

# After a job, Flathub is asked only for a Planify that has no dismissed version yet: a new install.
reset_log curl
write_job install planify; end_job 0
expect_eq "0.7.3: Planify just installed: its notice is held when the job ends, before its first start" "$(setting)|$(flathub_calls)" "4.22.0|1"
reset_log curl
write_job update photocraft; end_job 0
expect_eq "0.7.3: any later job does not ask Flathub" "$(flathub_calls)" "0"

# Planify removed, or its settings gone: nothing asked, nothing written.
installed_now "photocraft-bin 1.0.0-1"
reset_log curl; reset_log gsettings
"$QUIET" refresh -f >/dev/null 2>&1
expect_eq "0.7.3: without Planify a check asks Flathub nothing and touches no setting" "$?|$(flathub_calls)|$(calls gsettings | wc -l)" "0|0|0"
expect_true "0.7.3: and status does not name it" "! \"\$QUIET\" quiet-updates status | grep -q Planify"
rm -f "$TMP/planify-setting"
"$QUIET" quiet-updates off >/dev/null 2>"$TMP/quiet.err"
expect_eq "0.7.3: off with Planify's settings gone is clean" "$?|$(quiet_now)|$(cat "$TMP/quiet.err")|$([[ -e $QUIET_PLANIFY ]] && echo record || echo none)" "0|off|none|not there||none"

# Off by default: with quiet updates off nobody asks Flathub or reads Planify's setting.
installed_now "photocraft-bin 1.0.0-1" "planify 4.21.0-1"; : >"$TMP/planify-setting"
reset_log curl; reset_log gsettings
"$QUIET" refresh -f >/dev/null 2>&1; write_job install planify; end_job 0
expect_eq "0.7.3: with quiet updates off a check and a job ask Flathub nothing and touch no setting" "$(flathub_calls)|$(calls gsettings | wc -l)|$(quiet_now)" "0|0|off|none|"

# On refused (a version file that is not the launcher's): Planify's setting goes back too.
"$QUIET" quiet-updates on >/dev/null
printf 'not json\n' >"$VF"
"$QUIET" quiet-updates on >/dev/null 2>&1
expect_eq "0.7.3: on that is refused leaves nothing of OmarCraft's in Planify's setting" "$?|$(cat "$VF")|$([[ -e $QUIET_FILE ]] && echo on || echo off)|$(setting)" "1|not json|off|"
stub curl 7
rm -f "$VF" "$QUIET_FILE" "$QUIET_LOCK" "$QUIET_PLANIFY" "$REFRESH_FAILED" "$LAST_JOB_FILE" "$TMP"/flathub* "$TMP"/quiet.* "$TMP/planify-setting"

# --- the panel's logic (Model.js), in Node -------------------------------------------------------

if [[ -n $NODE_BIN && -x $NODE_BIN ]]; then
  if out=$("$NODE_BIN" "$ROOT/tests/model.test.mjs" 2>&1); then ok "panel logic: $(tail -1 <<<"$out")"
  else fail "panel logic (tests/model.test.mjs)" "$(grep '^FAIL' <<<"$out" | head -5 | tr '\n' ' ')"; fi
else
  fail "panel logic" "node is needed for tests/model.test.mjs"
fi

# --- 0.5.9: a click on an installed app opens it, also with an update pending (the author's rule) ----
# Model.primaryAction holds the rule and model.test.mjs tests it; the panel must go through it and offer
# no update from an app's own click.
primary_body=$(sed -n '/^  function primary(key) {$/,/^  }$/p' "$ROOT/Panel.qml")
expect_true "0.5.9: the panel's click goes through Model.primaryAction" "grep -q 'Model.primaryAction(' <<<\"\$primary_body\""
expect_true "0.5.9: and opens nothing but an install question from it" \
  "[[ \$(grep -o 'openConfirm([^,]*' <<<\"\$primary_body\" | tr '\n' '|') == 'openConfirm(\"install\"|' ]]"
expect_true "0.5.9: no Launch instead button any more" "! grep -q 'Launch instead' '$ROOT/Panel.qml'"
# The rows' action is launch, so a row's caption carries its update in the urgent colour (the author, 2026-11-25).
expect_true "0.5.9: a row with an update gets its mark" "grep -q 'updateReady: Model.badgeIsUpdate(modelData)' '$ROOT/Panel.qml'"
expect_true "0.5.9: and shows its caption in the urgent colour" "grep -q 'subtextColor:.*updateReady ? urgent' '$ROOT/AppRow.qml'"

# --- 0.7.5: the theme's colours by their full name -------------------------------------------------------
# Qt 6.12 has a QtQuick type named Color, which hides the one of qs.Commons: a bare Color.accent is undefined.
expect_eq "0.7.5: no QML file asks for the theme's colours by the short name" \
  "$(grep -nE '(^|[^.A-Za-z0-9_])Color\.[a-z]' "$ROOT"/*.qml | sed 's|.*/||')" ""

echo
echo "$passed passed, $failed failed"
(( failed == 0 ))
