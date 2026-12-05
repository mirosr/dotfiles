# Dotfiles

Personal configuration files for Linux and macOS. Each directory contains the config files for one tool and a `manifest` describing where to symlink them.

## Usage

1. Clone the repository:

   ```sh
   git clone git@github.com:mirosr/dotfiles.git ~/.config/dotfiles && \
     cd ~/.config/dotfiles
   ```

2. Create the symbolic links for the current platform (replaces existing files and symlinks):

   ```sh
   ./link.sh
   ```

   Optional flags and arguments:

   ```sh
   ./link.sh --dry-run    # preview without modifying files
   ./link.sh git nvim     # link specific tool(s) only
   ```

3. Check the link status:

   ```sh
   ./link.sh --status
   ```

   Statuses reported:
   - `OK` — all links for the current platform point to this repository
   - `UNLINKED` — one or more links are missing or point elsewhere
   - `ERROR: <description>` — manifest is invalid or a listed target file is missing

## Manifest Format

Each tool directory defines a `manifest` file with explicit platform sections (`linux` and/or `macos`) and `<target> -> <link>` entries:

```ini
[linux]
settings.json -> ~/.config/Code/User/settings.json

[macos]
settings.json -> ~/Library/Application Support/Code/User/settings.json
```

Tools with identical paths on both platforms can list both in one header:

```ini
[linux, macos]
gitconfig -> ~/.gitconfig
```

If a platform is omitted from a tool's `manifest`, that tool is skipped on that platform—even when passed explicitly to `./link.sh <tool>` (which reports an error).
