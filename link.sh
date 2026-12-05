#!/usr/bin/env sh

if [ -n "${ZSH_VERSION:-}" ]; then
  emulate -R sh
fi

set -eu

REPO_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)"
CR="$(printf '\r')"
DRY_RUN=0
STATUS=0
EXPLICIT=0
TOOL_WIDTH=0
ERRORS=0

if [ -t 1 ]; then
  GREEN="$(printf '\033[32m')"
  YELLOW="$(printf '\033[33m')"
  RED="$(printf '\033[31m')"
  RESET="$(printf '\033[0m')"
else
  GREEN=""
  YELLOW=""
  RED=""
  RESET=""
fi

if [ -t 2 ]; then
  ERR_RED="$(printf '\033[31m')"
  ERR_RESET="$(printf '\033[0m')"
else
  ERR_RED=""
  ERR_RESET=""
fi

usage() {
  cat <<'EOF'
Usage: link.sh [-n|--dry-run] [tool ...]
       link.sh --status

Create symbolic links defined in each tool's manifest for the current platform.

Options:
  -n, --dry-run   Show actions without modifying the filesystem
  --status        Validate all manifests and show link status for the current platform
  -h, --help      Show this help message
EOF
}

trim() {
  val="$1"
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  printf '%s' "$val"
}

detect_platform() {
  case "$(uname -s)" in
    Linux)  printf 'linux' ;;
    Darwin) printf 'macos' ;;
    *)
      printf '%sERROR:%s unsupported OS: %s\n' "$ERR_RED" "$ERR_RESET" "$(uname -s)" >&2
      return 1
      ;;
  esac
}

report_error() {
  ERRORS=$((ERRORS + 1))
  if [ "$STATUS" -eq 1 ]; then
    printf '%-*s  %sERROR: %s%s\n' "$TOOL_WIDTH" "$tool_name" "$RED" "$1" "$RESET"
  else
    printf '%sERROR:%s %s: %s\n' "$ERR_RED" "$ERR_RESET" "$tool_name" "$1" >&2
  fi
}

create_link() {
  link_target="$1"
  link_dest="$2"

  if [ -L "$link_dest" ]; then
    if [ "$(readlink "$link_dest")" = "$link_target" ]; then
      printf 'ok     %s\n' "$link_dest"
      return
    fi
    [ "$DRY_RUN" -eq 1 ] || rm -- "$link_dest"
  elif [ -e "$link_dest" ]; then
    if [ -d "$link_dest" ]; then
      report_error "$link_dest is a directory"
      return
    fi
    [ "$DRY_RUN" -eq 1 ] || rm -f -- "$link_dest"
  fi

  parent_dir="$(dirname -- "$link_dest")"
  printf 'link   %s -> %s\n' "$link_dest" "$link_target"
  if [ "$DRY_RUN" -eq 0 ]; then
    [ -d "$parent_dir" ] || mkdir -p -- "$parent_dir"
    ln -s -- "$link_target" "$link_dest"
  fi
}

process_tool() {
  tool_name="${1%/}"
  tool_dir="$REPO_DIR/$tool_name"
  manifest="$tool_dir/manifest"

  if [ ! -f "$manifest" ]; then
    report_error "missing manifest"
    return
  fi

  has_section=0
  section_active=0
  total_links=0
  active_links=0
  all_linked=1
  line_num=0
  errors_before="$ERRORS"

  while IFS= read -r line || [ -n "$line" ]; do
    line_num=$((line_num + 1))
    line="${line%"$CR"}"
    trimmed="$(trim "$line")"

    case "$trimmed" in
      ""|\#*)
        continue
        ;;
      \[*\])
        has_section=1
        section_active=0
        rest="${trimmed#\[}"
        rest="${rest%\]}"
        while :; do
          case "$rest" in
            *,*)
              entry="${rest%%,*}"
              rest="${rest#*,}"
              more=1
              ;;
            *)
              entry="$rest"
              more=0
              ;;
          esac
          entry="$(trim "$entry" | tr 'A-Z' 'a-z')"
          case "$entry" in
            linux|macos)
              if [ "$entry" = "$PLATFORM" ]; then
                section_active=1
              fi
              ;;
            *)
              report_error "line $line_num: unknown platform: ${entry:-<empty>} (expected linux or macos)"
              ;;
          esac
          [ "$more" -eq 1 ] || break
        done
        continue
        ;;
    esac

    if [ "$has_section" -eq 0 ]; then
      report_error "line $line_num: entry before platform section"
      continue
    fi

    case "$trimmed" in
      *"->"*)
        target="$(trim "${trimmed%%->*}")"
        dest="$(trim "${trimmed#*->}")"
        ;;
      *)
        report_error "line $line_num: invalid entry: $trimmed"
        continue
        ;;
    esac

    if [ -z "$target" ] || [ -z "$dest" ]; then
      report_error "line $line_num: invalid entry: $trimmed"
      continue
    fi

    target_path="$tool_dir/$target"
    if [ ! -e "$target_path" ]; then
      report_error "line $line_num: missing target: $target"
      continue
    fi

    total_links=$((total_links + 1))
    [ "$section_active" -eq 1 ] || continue
    active_links=$((active_links + 1))

    case "$dest" in
      "~")        link_path="$HOME" ;;
      "~/"*)      link_path="$HOME/${dest#"~/"}" ;;
      "\$HOME")   link_path="$HOME" ;;
      "\$HOME/"*) link_path="$HOME/${dest#"\$HOME/"}" ;;
      *)          link_path="$dest" ;;
    esac

    if [ "$STATUS" -eq 1 ]; then
      if [ ! -L "$link_path" ] || [ "$(readlink "$link_path")" != "$target_path" ]; then
        all_linked=0
      fi
    else
      create_link "$target_path" "$link_path"
    fi
  done < "$manifest"

  if [ "$has_section" -eq 0 ]; then
    report_error "no platform section defined"
  elif [ "$total_links" -eq 0 ] && [ "$ERRORS" -eq "$errors_before" ]; then
    report_error "no links defined"
  fi

  if [ "$ERRORS" -ne "$errors_before" ]; then
    return
  fi

  if [ "$active_links" -eq 0 ]; then
    if [ "$EXPLICIT" -eq 1 ]; then
      report_error "not supported on $PLATFORM"
    fi
    return
  fi

  if [ "$STATUS" -eq 1 ]; then
    if [ "$all_linked" -eq 1 ]; then
      printf '%-*s  %sOK%s\n' "$TOOL_WIDTH" "$tool_name" "$GREEN" "$RESET"
    else
      printf '%-*s  %sUNLINKED%s\n' "$TOOL_WIDTH" "$tool_name" "$YELLOW" "$RESET"
    fi
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    -n|--dry-run)
      DRY_RUN=1
      shift
      ;;
    --status)
      STATUS=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      printf '%sERROR:%s unknown option: %s\n' "$ERR_RED" "$ERR_RESET" "$1" >&2
      usage >&2
      exit 1
      ;;
    *)
      break
      ;;
  esac
done

PLATFORM="$(detect_platform)"

if [ "$STATUS" -eq 1 ]; then
  for dir_path in "$REPO_DIR"/*/; do
    [ -d "$dir_path" ] || continue
    dir_path="${dir_path%/}"
    t="${dir_path##*/}"
    if [ "${#t}" -gt "$TOOL_WIDTH" ]; then
      TOOL_WIDTH="${#t}"
    fi
  done
  for dir_path in "$REPO_DIR"/*/; do
    [ -d "$dir_path" ] || continue
    dir_path="${dir_path%/}"
    process_tool "${dir_path##*/}"
  done
elif [ $# -gt 0 ]; then
  EXPLICIT=1
  for tool in "$@"; do
    process_tool "$tool"
  done
else
  for dir_path in "$REPO_DIR"/*/; do
    [ -d "$dir_path" ] || continue
    dir_path="${dir_path%/}"
    process_tool "${dir_path##*/}"
  done
fi

[ "$ERRORS" -eq 0 ]
