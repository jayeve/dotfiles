#!/bin/bash
# Reclaim disk space from rebuildable build artifacts and caches:
#   1. Docker volumes whose name contains "target" (CI cargo target caches)
#   2. Cargo target/ directories under ~/cloudflare
#   3. Versioned Rust toolchains older than the rustup default
#   4. Go build, npm and pnpm caches
# Everything removed is rebuilt on demand, so the next builds start cold.
#
# Usage: reclaim-disk.sh [-n]
#   -n  dry run: list what would be removed

ROOT="$HOME/cloudflare"

dry_run=0
while getopts "n" opt; do
	case $opt in
	n) dry_run=1 ;;
	*)
		echo "usage: $0 [-n]" >&2
		exit 2
		;;
	esac
done

run() {
	if ((dry_run)); then
		echo "  would run: $*"
	else
		"$@"
	fi
}

free_gib() {
	df -k /System/Volumes/Data | awk 'NR==2 { printf "%.1f", $4 / 1048576 }'
}

before=$(free_gib)

echo "Docker target-cache volumes"
if docker info >/dev/null 2>&1; then
	docker volume ls -q | grep target | while read -r volume; do
		if [[ -n "$(docker ps -aq --filter volume="$volume")" ]]; then
			echo "  skipping $volume: a container is using it"
		else
			run docker volume rm "$volume"
		fi
	done
else
	echo "  skipping: Docker isn't running"
fi

echo "Cargo target/ directories under $ROOT"
if pgrep -x cargo >/dev/null || pgrep -x rustc >/dev/null; then
	echo "  skipping: a cargo build is running"
else
	# CACHEDIR.TAG marks a directory cargo created, so a source directory named target is safe.
	find "$ROOT" -maxdepth 6 -type d -name target -prune -exec test -f {}/CACHEDIR.TAG \; -print 2>/dev/null |
		while read -r dir; do
			echo "  $(du -sh "$dir" 2>/dev/null | cut -f1)	$dir"
			run rm -rf "$dir"
		done
fi

echo "Rust toolchains older than the default"
if command -v rustup >/dev/null; then
	default=$(rustup default | awk '{ print $1 }')
	default_version=${default%%-*}
	if [[ "$default_version" =~ ^[0-9]+\.[0-9]+ ]]; then
		rustup toolchain list | awk '{ print $1 }' | while read -r toolchain; do
			version=${toolchain%%-*}
			[[ "$version" =~ ^[0-9]+\.[0-9]+ && "$version" != "$default_version" ]] || continue
			oldest=$(printf '%s\n%s\n' "$version" "$default_version" | sort -V | head -1)
			[[ "$oldest" == "$version" ]] && run rustup toolchain uninstall "$toolchain"
		done
	else
		echo "  skipping: the default toolchain ($default) isn't a numbered version"
	fi
fi

echo "Go, npm and pnpm caches"
command -v go >/dev/null && run go clean -cache
command -v npm >/dev/null && run npm cache clean --force 2>/dev/null
if command -v pnpm >/dev/null; then
	run pnpm store prune
elif [[ -d "$HOME/Library/Caches/pnpm" ]]; then
	run rm -rf "$HOME/Library/Caches/pnpm"
fi

((dry_run)) || echo "Free space: ${before} GiB -> $(free_gib) GiB"
