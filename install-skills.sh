#!/bin/sh
# install-skills.sh — install the qdata Claude Code skills.
#
# Copies skills/qdata, qdata-pipeline, qdata-registry, qdata-debug and qdata-migrate
# into your Claude skills directory (~/.claude/skills by default, or $CLAUDE_CONFIG_DIR/skills).
# Any existing copy is moved to <skills dir>/../skill-backups/<name>-<timestamp>
# before it is replaced (outside the skills dir, so backups don't load as skills).
#
# Usage:
#   ./install-skills.sh            install into the default location
#   ./install-skills.sh DIR        install into DIR/<skill>
#   ./install-skills.sh --uninstall remove the installed qdata skills
set -eu

here=$(cd "$(dirname "$0")" && pwd)
src="$here/skills"

skills="qdata qdata-pipeline qdata-registry qdata-debug qdata-migrate"

# Resolve target skills directory.
if [ "${1:-}" = "--uninstall" ]; then
	uninstall=1
	shift
else
	uninstall=0
fi

if [ $# -ge 1 ]; then
	dest="$1"
else
	config="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
	dest="$config/skills"
fi

if [ "$uninstall" = "1" ]; then
	for s in $skills; do
		if [ -e "$dest/$s" ]; then
			rm -rf "$dest/$s"
			echo "removed $dest/$s"
		else
			echo "not installed: $dest/$s"
		fi
	done
	exit 0
fi

for s in $skills; do
	if [ ! -d "$src/$s" ]; then
		echo "error: skills/$s not found next to this script ($src)" >&2
		exit 1
	fi
done

mkdir -p "$dest"
stamp=$(date +%Y%m%d%H%M%S)
backups="$(cd "$dest/.." && pwd)/skill-backups"

for s in $skills; do
	# Older installers left <name>.bak-<stamp> inside the skills dir; move those out too.
	for old in "$dest/$s".bak-*; do
		[ -e "$old" ] || continue
		mkdir -p "$backups"
		mv "$old" "$backups/$s-${old##*.bak-}"
		echo "moved old backup $old -> $backups/$s-${old##*.bak-}"
	done
	if [ -e "$dest/$s" ]; then
		mkdir -p "$backups"
		mv "$dest/$s" "$backups/$s-$stamp"
		echo "backed up existing $s -> $backups/$s-$stamp"
	fi
	cp -R "$src/$s" "$dest/$s"
	echo "installed $s -> $dest/$s"
done

echo
echo "Done. Restart Claude Code (or run /doctor) so it picks up the new skills."
