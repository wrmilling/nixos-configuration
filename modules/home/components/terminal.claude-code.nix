{
  config,
  lib,
  pkgs,
  secrets,
  ...
}:
let
  cfg = config.modules.home.terminal.claude-code;

  mcpHelper = import ../../../lib/mcp-servers.nix {
    inherit lib;
  } config.modules.home.terminal.agents.mcpServers;
  defaultMcpServers = mcpHelper.claudeCode;

  defaultPermissions = {
    allow = [
      # Modern CLI (preferred tools per AGENTS.md)
      "Bash(rg *)"
      "Bash(fd *)"
      "Bash(eza *)"
      "Bash(jq *)"
      "Bash(yq *)"
      "Bash(procs *)"

      # POSIX read-only
      "Bash(ls *)"
      "Bash(cat *)"
      "Bash(head *)"
      "Bash(tail *)"
      "Bash(wc *)"
      "Bash(sort *)"
      "Bash(uniq *)"
      "Bash(grep *)"
      "Bash(find *)"
      "Bash(tree *)"
      "Bash(file *)"
      "Bash(stat *)"
      "Bash(which *)"
      "Bash(type *)"
      "Bash(command -v *)"
      "Bash(test *)"
      "Bash(env)"
      "Bash(printenv *)"

      # Read-only git
      "Bash(git status *)"
      "Bash(git diff *)"
      "Bash(git log *)"
      "Bash(git show *)"
      "Bash(git rev-parse *)"
      "Bash(git remote -v)"
      "Bash(git remote get-url *)"
      "Bash(git config --get *)"
      "Bash(git config -l)"
      "Bash(git config --list)"
      "Bash(git ls-files *)"
      "Bash(git ls-tree *)"
      "Bash(git blame *)"
      "Bash(git stash list)"
      "Bash(git stash show *)"

      # Write git (requires explicit user instruction to commit/push)
      "Bash(git add *)"
      "Bash(git commit *)"

      # Read-only nix
      "Bash(nix eval *)"
      "Bash(nix flake show *)"
      "Bash(nix flake metadata *)"
      "Bash(nix-store --query *)"
      "Bash(nix derivation show *)"
      "Bash(nix path-info *)"

      # Web
      "WebSearch"
      "WebFetch"
    ];
    deny = [
      "Read(**/.git/git-crypt/**)"
      "Read(**/secrets/**)"
      "Read(**/.kube/**)"
      "Read(**/*.pem)"
      "Read(**/id_*)"
      "Edit(**/flake.lock)"
    ];
  };

  zclaudeEnable = cfg.providers.z-ai.apiKeyFile != null;
  oclaudeEnable = cfg.providers.opencode-go.apiKeyFile != null;

  zclaudeKeyFileArg =
    if zclaudeEnable then lib.escapeShellArg (toString cfg.providers.z-ai.apiKeyFile) else "";

  oclaudeKeyFileArg =
    if oclaudeEnable then lib.escapeShellArg (toString cfg.providers.opencode-go.apiKeyFile) else "";

  # Shared by the statusline: fills the caller's lim5h/lim7d (already-set
  # values win) from a provider's own usage API, since only Claude's native
  # endpoint reports rate_limits in the session payload. See
  # lib/usage-fetch.nix for the bash implementation; the same script is
  # reused by the maki statusline plugin.
  usageLib = import ../../../lib/usage-fetch.nix { inherit pkgs; };

  statuslinePackage = pkgs.writeShellApplication {
    name = "claude-statusline";
    runtimeInputs = with pkgs; [
      curl
      jq
      starship
      coreutils
      gawk
      findutils
    ];
    text = ''
      payload=$(cat)
      ZCLAUDE_KEYFILE=${zclaudeKeyFileArg}
      ZCLAUDE_CACHE_JSON="/tmp/zclaude-quota-cache.json"
      ZCLAUDE_CACHE_TS="/tmp/zclaude-quota-cache.ts"
      OCLAUDE_KEYFILE=${oclaudeKeyFileArg}
      OCLAUDE_CACHE_JSON="/tmp/oclaude-quota-cache.json"
      OCLAUDE_CACHE_TS="/tmp/oclaude-quota-cache.ts"
      cwd=$(printf '%s' "$payload" | jq -r '.workspace.current_dir // .cwd // "."')
      pct=$(printf '%s' "$payload" | jq -r '.context_window.used_percentage // 0' | awk '{printf "%d", $1+0}')
      [ -z "$pct" ] && pct=0

      CLAUDE_MODEL=$(printf '%s' "$payload" | jq -r '.model.display_name // .model.id // ""')
      CLAUDE_EFFORT=$(printf '%s' "$payload" | jq -r '.effort.level // "" | if . == "medium" then "Med" else (.[:1] | ascii_upcase) + .[1:] end')
      CLAUDE_OUTPUT_STYLE=$(printf '%s' "$payload" | jq -r '.output_style.name // ""')
      CLAUDE_VERSION=$(printf '%s' "$payload" | jq -r '.version // ""')
      export CLAUDE_MODEL CLAUDE_EFFORT CLAUDE_OUTPUT_STYLE CLAUDE_VERSION
      export CLAUDE_CTX_PCT="$pct"

      filled=$(( pct / 10 ))
      if [ "$filled" -gt 10 ]; then filled=10; fi
      empty=$(( 10 - filled ))
      bar=""
      i=0; while [ "$i" -lt "$filled" ]; do bar="''${bar}█"; i=$((i+1)); done
      i=0; while [ "$i" -lt "$empty"  ]; do bar="''${bar}░"; i=$((i+1)); done
      export CLAUDE_CTX_BAR="$bar"

      ctx_size=$(printf '%s' "$payload" | jq -r '.context_window.context_window_size // 0' | awk '{printf "%d", $1+0}')
      ctx_size_human=""
      if [ "$ctx_size" -ge 1000000 ]; then
        ctx_size_human=$(awk -v n="$ctx_size" 'BEGIN { v = n / 1000000; if (v == int(v)) printf "%dM", v; else printf "%.1fM", v }')
      elif [ "$ctx_size" -ge 1000 ]; then
        ctx_size_human=$(awk -v n="$ctx_size" 'BEGIN { printf "%dK", int(n / 1000 + 0.5) }')
      elif [ "$ctx_size" -gt 0 ]; then
        ctx_size_human="$ctx_size"
      fi
      CLAUDE_CTX_SIZE_SUFFIX=""
      [ -n "$ctx_size_human" ] && CLAUDE_CTX_SIZE_SUFFIX=" ($ctx_size_human)"
      export CLAUDE_CTX_SIZE_SUFFIX

      cost_usd=$(printf '%s' "$payload" | jq -r '.cost.total_cost_usd // 0' | awk '{printf "%.2f", $1+0}')
      export CLAUDE_COST_USD="$cost_usd"

      lim5h=$(printf '%s' "$payload" | jq -r '.rate_limits.five_hour.used_percentage // empty' | awk 'NF{printf "%d", $1+0}')
      lim7d=$(printf '%s' "$payload" | jq -r '.rate_limits.seven_day.used_percentage // empty' | awk 'NF{printf "%d", $1+0}')

      provider=claude
      if [ -z "$lim5h" ] || [ -z "$lim7d" ]; then
        case "''${ANTHROPIC_BASE_URL:-}" in
          *api.z.ai*) provider=zclaude ;;
          *opencode.ai*) provider=oclaude ;;
          *)
            case "$(printf '%s' "$payload" | jq -r '.model.id // ""')" in
              glm*) provider=zclaude ;;
            esac
            ;;
        esac
      fi

      if [ "$provider" != claude ]; then
        # shellcheck source=/dev/null
        . ${usageLib.script}
        case "$provider" in
          zclaude) fetch_zclaude_usage "$ZCLAUDE_KEYFILE" "$ZCLAUDE_CACHE_JSON" "$ZCLAUDE_CACHE_TS" ;;
          oclaude) fetch_oclaude_usage "$OCLAUDE_KEYFILE" "$OCLAUDE_CACHE_JSON" "$OCLAUDE_CACHE_TS" ;;
        esac
      fi

      export CLAUDE_LIMIT_5H_PCT="$lim5h"
      export CLAUDE_LIMIT_7D_PCT="$lim7d"

      session_id=$(printf '%s' "$payload" | jq -r '.session_id // ""')
      agent_count=0
      count_file="/tmp/claude-subagents-$session_id.count"
      if [ -n "$session_id" ] && [ -f "$count_file" ] \
         && [ -n "$(find "$count_file" -mmin -1 2>/dev/null)" ]; then
        agent_count=$(cat "$count_file" 2>/dev/null || echo 0)
      fi
      export CLAUDE_AGENT_COUNT="$agent_count"

      cd "$cwd" 2>/dev/null || true
      STARSHIP_CONFIG="${config.home.homeDirectory}/.claude/starship.toml" exec starship prompt
    '';
  };

  subagentStatuslinePackage = pkgs.writeShellApplication {
    name = "claude-subagent-statusline";
    runtimeInputs = with pkgs; [
      jq
      coreutils
      gawk
      findutils
    ];
    text = ''
      payload=$(cat)
      session_id=$(printf '%s' "$payload" | jq -r '.session_id // ""')
      [ -z "$session_id" ] && exit 0

      # Try array mode first (documented: tasks[] with full list per render).
      count=$(printf '%s' "$payload" \
        | jq -r 'if (.tasks|type) == "array"
                 then [.tasks[] | select(.status != "completed"
                                      and .status != "done"
                                      and .status != "error"
                                      and .status != "cancelled")] | length
                 else empty end' 2>/dev/null || true)

      if [ -z "$count" ]; then
        # Per-row fallback: touch a marker file per task id, count fresh ones.
        task_id=$(printf '%s' "$payload" | jq -r '.id // .task.id // ""')
        dir="/tmp/claude-subagents-$session_id"
        mkdir -p "$dir"
        [ -n "$task_id" ] && : > "$dir/$task_id"
        count=$(find "$dir" -type f -mmin -0.1 2>/dev/null | wc -l | awk '{print $1}')
      fi

      out="/tmp/claude-subagents-$session_id.count"
      printf '%s' "$count" > "$out.tmp" && mv "$out.tmp" "$out"

      # Output label for the agent panel row.
      printf '%s' "$payload" | jq -r '.label // .name // ""'
    '';
  };

  starshipConfig = (pkgs.formats.toml { }).generate "claude-starship.toml" {
    add_newline = false;
    command_timeout = 500;
    format =
      "$directory$git_branch$git_status$nix_shell$kubernetes"
      + "\${custom.model}\${custom.output_style}\${custom.agents}\${custom.cost}"
      + "\${custom.ctx_low}\${custom.ctx_med}\${custom.ctx_high}"
      + "\${custom.limit_5h_low}\${custom.limit_5h_med}\${custom.limit_5h_high}"
      + "\${custom.limit_7d_low}\${custom.limit_7d_med}\${custom.limit_7d_high}";

    directory = {
      format = "[$path]($style) ";
      truncation_length = 3;
    };
    git_branch = {
      symbol = " ";
      format = "[$symbol$branch]($style) ";
    };
    git_status.format = "([\\[$all_status$ahead_behind\\]]($style) )";
    nix_shell = {
      symbol = " ";
      format = "[$symbol$state]($style) ";
    };
    kubernetes = {
      symbol = "⎈ ";
      disabled = false;
    };

    custom = {
      model = {
        when = ''[ -n "$CLAUDE_MODEL" ]'';
        command = ''printf '%s' "$CLAUDE_MODEL''${CLAUDE_EFFORT:+ ($CLAUDE_EFFORT)}"'';
        format = "[🤖 $output]($style) ";
        style = "bold cyan";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      output_style = {
        when = ''[ -n "$CLAUDE_OUTPUT_STYLE" ] && [ "$CLAUDE_OUTPUT_STYLE" != "default" ]'';
        command = ''printf '%s' "$CLAUDE_OUTPUT_STYLE"'';
        format = "[$output]($style) ";
        style = "italic yellow";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      agents = {
        when = ''[ "$CLAUDE_AGENT_COUNT" -gt 0 ]'';
        command = ''printf '⚙ %s' "$CLAUDE_AGENT_COUNT"'';
        format = "[$output]($style) ";
        style = "bold magenta";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      cost = {
        when = ''awk "BEGIN{exit !($CLAUDE_COST_USD > 0)}"'';
        command = ''printf '$%s' "$CLAUDE_COST_USD"'';
        format = "[$output]($style) ";
        style = "bold green";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      ctx_low = {
        when = ''[ "$CLAUDE_CTX_PCT" -lt 50 ]'';
        command = ''printf 'ctx %s %s%%%s' "$CLAUDE_CTX_BAR" "$CLAUDE_CTX_PCT" "$CLAUDE_CTX_SIZE_SUFFIX"'';
        format = "[$output]($style)";
        style = "green";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      ctx_med = {
        when = ''[ "$CLAUDE_CTX_PCT" -ge 50 ] && [ "$CLAUDE_CTX_PCT" -lt 80 ]'';
        command = ''printf 'ctx %s %s%%%s' "$CLAUDE_CTX_BAR" "$CLAUDE_CTX_PCT" "$CLAUDE_CTX_SIZE_SUFFIX"'';
        format = "[$output]($style)";
        style = "yellow";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      ctx_high = {
        when = ''[ "$CLAUDE_CTX_PCT" -ge 80 ]'';
        command = ''printf 'ctx %s %s%%%s' "$CLAUDE_CTX_BAR" "$CLAUDE_CTX_PCT" "$CLAUDE_CTX_SIZE_SUFFIX"'';
        format = "[$output]($style)";
        style = "bold red";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      limit_5h_low = {
        when = ''[ -n "$CLAUDE_LIMIT_5H_PCT" ] && [ "$CLAUDE_LIMIT_5H_PCT" -lt 50 ]'';
        command = ''printf '5h %s%%' "$CLAUDE_LIMIT_5H_PCT"'';
        format = "[ $output]($style)";
        style = "green";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      limit_5h_med = {
        when = ''[ -n "$CLAUDE_LIMIT_5H_PCT" ] && [ "$CLAUDE_LIMIT_5H_PCT" -ge 50 ] && [ "$CLAUDE_LIMIT_5H_PCT" -lt 80 ]'';
        command = ''printf '5h %s%%' "$CLAUDE_LIMIT_5H_PCT"'';
        format = "[ $output]($style)";
        style = "yellow";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      limit_5h_high = {
        when = ''[ -n "$CLAUDE_LIMIT_5H_PCT" ] && [ "$CLAUDE_LIMIT_5H_PCT" -ge 80 ]'';
        command = ''printf '5h %s%%' "$CLAUDE_LIMIT_5H_PCT"'';
        format = "[ $output]($style)";
        style = "bold red";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      limit_7d_low = {
        when = ''[ -n "$CLAUDE_LIMIT_7D_PCT" ] && [ "$CLAUDE_LIMIT_7D_PCT" -lt 50 ]'';
        command = ''printf '7d %s%%' "$CLAUDE_LIMIT_7D_PCT"'';
        format = "[ $output]($style)";
        style = "green";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      limit_7d_med = {
        when = ''[ -n "$CLAUDE_LIMIT_7D_PCT" ] && [ "$CLAUDE_LIMIT_7D_PCT" -ge 50 ] && [ "$CLAUDE_LIMIT_7D_PCT" -lt 80 ]'';
        command = ''printf '7d %s%%' "$CLAUDE_LIMIT_7D_PCT"'';
        format = "[ $output]($style)";
        style = "yellow";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
      limit_7d_high = {
        when = ''[ -n "$CLAUDE_LIMIT_7D_PCT" ] && [ "$CLAUDE_LIMIT_7D_PCT" -ge 80 ]'';
        command = ''printf '7d %s%%' "$CLAUDE_LIMIT_7D_PCT"'';
        format = "[ $output]($style)";
        style = "bold red";
        shell = [
          "bash"
          "--noprofile"
          "--norc"
        ];
      };
    };
  };

  # The sandbox guest writes the shared workspace, and Claude Code loads these
  # files from the working tree at startup; confirm any not in git history.
  claudeGuard = pkgs.writeShellApplication {
    name = "claude";
    runtimeInputs = [
      pkgs.coreutils
      config.programs.git.package
    ];
    text = ''
      real=${lib.getExe pkgs.claude-code}
      [ "''${AGENT_SANDBOX_GUARD:-}" = off ] && exec "$real" "$@"
      case ''${1:-} in -v | --version | -h | --help) exec "$real" "$@" ;; esac

      ws=$(realpath -m "$HOME/workspace")
      here=$(realpath -m "$PWD")
      case $here/ in "$ws"/*) ;; *) exec "$real" "$@" ;; esac

      found=()
      if top=$(AGENT_SANDBOX_GUARD=off git rev-parse --show-toplevel 2>/dev/null); then
        if ! status=$(git -C "$top" status --porcelain --ignored=matching --untracked-files=all -- \
          ':(glob)**/.claude/**' ':(glob)**/CLAUDE.md' ':(glob)**/CLAUDE.local.md' .mcp.json); then
          echo "claude: git status failed in $top; refusing to start." >&2
          exit 1
        fi
        [ -n "$status" ] && mapfile -t found <<<"$status"
        d=$(dirname "$top")
      else
        d=$here
      fi
      while :; do
        for n in .claude CLAUDE.md CLAUDE.local.md .mcp.json; do
          [ -e "$d/$n" ] && found+=("$d/$n")
        done
        [ "$d" = "$ws" ] || [ "$d" = / ] && break
        d=$(dirname "$d")
      done

      if [ "''${#found[@]}" -gt 0 ]; then
        echo "claude: agent files in the workspace that git history does not account for:" >&2
        printf '  %s\n' "''${found[@]}" >&2
        if [ -t 0 ] && [ -t 2 ]; then
          read -r -p "Start anyway? [y/N] " ans
          case $ans in [yY]*) ;; *) exit 1 ;; esac
        else
          echo "Rerun with AGENT_SANDBOX_GUARD=off to start anyway." >&2
          exit 1
        fi
      fi
      exec "$real" "$@"
    '';
  };

  claudePackage =
    if config.modules.homeType.agentSandbox.enable then
      pkgs.claude-code
    else
      pkgs.symlinkJoin {
        name = "claude-code-guarded-${pkgs.claude-code.version}";
        inherit (pkgs.claude-code) version meta;
        paths = [ pkgs.claude-code ];
        postBuild = ''
          rm $out/bin/claude
          ln -s ${lib.getExe claudeGuard} $out/bin/claude
        '';
      };

  # Launches Claude Code against a third-party Anthropic-compatible endpoint;
  # --pick chooses each model class in a TUI first.
  mkProviderClaude =
    {
      name,
      provider,
      keyFile,
      secret,
      defaults,
      # Shell snippet printing id<TAB>context<TAB>label lines.
      listModels,
      # Shell snippet exporting auth/endpoint vars from $key.
      env,
    }:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [
        claudePackage
        pkgs.coreutils
        pkgs.curl
        pkgs.gawk
        pkgs.gum
        pkgs.jq
      ];
      text = ''
        opus=${defaults.opus}
        sonnet=${defaults.sonnet}
        haiku=${defaults.haiku}
        subagent=${defaults.subagent}

        pick=0
        passthru=0
        for arg do
          shift
          if [ "$passthru" = 1 ]; then
            set -- "$@" "$arg"
            continue
          fi
          case "$arg" in
            --) passthru=1 ;;
            --pick) pick=1 ;;
            -h | --help)
              cat <<EOF
        Usage: ${name} [--pick] [claude args...]

        Launch Claude Code against ${provider}.

          --pick     choose the opus/sonnet/haiku/subagent models in a TUI before starting
          -h, --help show this help (claude's own help: ${name} -- --help)

        Defaults: opus=$opus sonnet=$sonnet haiku=$haiku subagent=$subagent
        EOF
              exit 0
              ;;
            *) set -- "$@" "$arg" ;;
          esac
        done

        keyfile=${lib.escapeShellArg (toString keyFile)}
        if [ ! -r "$keyfile" ]; then
          echo "${name}: ${provider} API key not readable at $keyfile" >&2
          echo "${name}: ensure sops-nix is active and the ${secret} secret is configured." >&2
          exit 1
        fi

        list_models() {
          ${listModels}
        }

        models=""
        if [ "$pick" = 1 ]; then
          if [ ! -t 0 ] || [ ! -t 1 ]; then
            echo "${name}: --pick needs an interactive terminal" >&2
            exit 1
          fi
          models="$(list_models || true)"
          if [ -z "$models" ]; then
            echo "${name}: could not get the ${provider} model list" >&2
            exit 1
          fi
        fi

        choose_model() {
          local picked
          picked="$(printf '%s\n' "$models" \
            | awk -F'\t' '{ printf "%-28s %s\n", $1, $3 }' \
            | gum filter --header "$1 model (current: $2)" --placeholder "search models…" \
            | awk '{ print $1 }')" || true
          printf '%s' "''${picked:-$2}"
        }

        while [ "$pick" = 1 ]; do
          choice="$(gum choose --header "${name} models — pick a class to change" \
            "opus      $opus" "sonnet    $sonnet" "haiku     $haiku" "subagent  $subagent" "▶ start")" || exit 130
          case "$choice" in
            opus*) opus="$(choose_model opus "$opus")" ;;
            sonnet*) sonnet="$(choose_model sonnet "$sonnet")" ;;
            haiku*) haiku="$(choose_model haiku "$haiku")" ;;
            subagent*) subagent="$(choose_model subagent "$subagent")" ;;
            *) break ;;
          esac
        done

        # Claude Code's [1m] suffix unlocks a 1M context window.
        long() {
          local ctx
          ctx="$(printf '%s\n' "$models" | awk -F'\t' -v id="$1" '$1 == id { print $2 }')"
          if [ -z "$ctx" ] || [ "$ctx" -ge 1000000 ]; then
            printf '%s[1m]' "$1"
          else
            printf '%s' "$1"
          fi
        }

        key="$(cat "$keyfile")"
        ${env}
        ANTHROPIC_DEFAULT_OPUS_MODEL="$(long "$opus")"
        ANTHROPIC_DEFAULT_SONNET_MODEL="$(long "$sonnet")"
        ANTHROPIC_DEFAULT_HAIKU_MODEL="$haiku"
        CLAUDE_CODE_SUBAGENT_MODEL="$(long "$subagent")"
        export ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL
        export ANTHROPIC_DEFAULT_HAIKU_MODEL CLAUDE_CODE_SUBAGENT_MODEL

        exec claude "$@"
      '';
    };

  zclaudePackage = mkProviderClaude {
    name = "zclaude";
    provider = "z.ai";
    keyFile = cfg.providers.z-ai.apiKeyFile;
    secret = "providers/z-ai/apiKey";
    defaults = {
      opus = "glm-5.4";
      sonnet = "glm-5.4";
      haiku = "glm-5.3-flash";
      subagent = "glm-5.3-flash";
    };
    # Credits are per-token plan multipliers (input/output).
    listModels = ''
      printf '%s\t%s\t%s\n' \
        glm-5.4 1000000 "GLM-5.4 · 4.6/16 credits in/out" \
        glm-5.3 1000000 "GLM-5.3 · 6.9/24 credits in/out" \
        glm-5.3-flash 1000000 "GLM-5.3-Flash · 1.15/4 credits in/out"
    '';
    env = ''
      export ANTHROPIC_AUTH_TOKEN="$key"
      export ANTHROPIC_BASE_URL="https://api.z.ai/api/anthropic"
      export API_TIMEOUT_MS="3000000"
    '';
  };

  oclaudePackage = mkProviderClaude {
    name = "oclaude";
    provider = "OpenCode Go";
    keyFile = cfg.providers.opencode-go.apiKeyFile;
    secret = "providers/opencode-go/apiKey";
    defaults = {
      opus = "kimi-k3.1-pro";
      sonnet = "deepseek-v4.1-flash";
      haiku = "glm-5.3";
      subagent = "deepseek-v4.1-flash";
    };
    # Free/contributor models 403 outside OpenCode.
    listModels = ''
      curl -fsS --max-time 10 https://opencode.ai/inference/go/v1/models | jq -r '
        .data[]
        | select(.type == "chat" and .go.monthly_usage.go != null)
        | [.id, .limit.context,
           "\(.name) · \(.go.monthly_usage.go) units/mo · \(.limit.context / 1000 | floor)k ctx"]
        | @tsv'
    '';
    env = ''
      export ANTHROPIC_API_KEY="$key"
      export ANTHROPIC_BASE_URL="https://opencode.ai/zen/go/"
    '';
  };
in
{
  options.modules.home.terminal.claude-code = {
    enable = lib.mkEnableOption "Claude Code CLI configuration";

    defaultModel = lib.mkOption {
      type = lib.types.str;
      default = "opus";
      description = "Default model for Claude Code sessions.";
    };

    fallbackModels = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      example = "[ \"sonnet\" ]";
      default = [ ];
      description = "Fallback model chain when the primary model is unavailable. Maximum 3 entries.";
    };

    subagentModel = lib.mkOption {
      type = lib.types.str;
      default = "haiku";
      description = "Model used for subagent tasks.";
    };

    extraSettings = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      description = ''
        Per-host settings merged on top of the defaults in ~/.claude/settings.json.
        Use this to add or override individual top-level fields.
      '';
    };

    extraMcpServers = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = { };
      description = ''
        Per-host Claude Code-only MCP servers, e.g. remote http servers.
        Local servers for every harness belong in
        modules.home.terminal.agents.mcpServers.
      '';
    };

    extraPermissions = lib.mkOption {
      type = lib.types.submodule {
        options = {
          defaultMode = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = "plan";
            description = "Per-host permission mode. Valid values: \"plan\", \"ask\", \"auto\", \"deny\".";
          };
          allow = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Per-host allow rules appended to the defaults.";
          };
          deny = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Per-host deny rules appended to the defaults. Deny takes precedence over allow.";
          };
        };
      };
      default = { };
      description = ''
        Per-host permission overrides merged on top of the defaults.
        Use this to extend allow/deny rules or change the permission mode.
      '';
    };

    statusline = {
      enable = lib.mkEnableOption "starship-driven Claude statusline" // {
        default = true;
      };
    };

    providers = {
      z-ai.apiKeyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          Path to a file holding a z.ai API key, e.g.
          config.sops.secrets."providers/z-ai/apiKey".path.

          When set, run `zclaude` to start Claude Code against z.ai's
          Anthropic-compatible endpoint (GLM models), or `zfr` to pick and
          resume a Claude Code or Codex session through it.
        '';
      };

      opencode-go.apiKeyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          Path to a file holding an OpenCode Go API key, e.g.
          config.sops.secrets."providers/opencode-go/apiKey".path.

          When set, run `oclaude` to start Claude Code against OpenCode Go's
          Anthropic-compatible endpoint (MiniMax models), or `ofr` to pick and
          resume a Claude Code or Codex session through it.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    # Provide the `zclaude` wrapper when a z.ai API key file is configured.
    home.packages = [
      pkgs.cc9s
      pkgs.fast-resume
      pkgs.herdr
    ]
    ++ lib.optional (zclaudeEnable) zclaudePackage
    ++ lib.optional (oclaudeEnable) oclaudePackage;

    modules.home.scripts.zfr.enable = lib.mkIf zclaudeEnable true;
    modules.home.scripts.ofr.enable = lib.mkIf oclaudeEnable true;

    programs.claude-code = {
      enable = true;
      # Package provided via the sadjow/claude-code-nix overlay (keeps in sync
      # with upstream releases without needing nixpkgs PRs).
      package = claudePackage;

      settings =
        cfg.extraSettings
        // {
          model = cfg.defaultModel;
          fallbackModel = cfg.fallbackModels;
          outputStyle = "concise";
          cleanupPeriodDays = 36500;
          env.CLAUDE_CODE_SUBAGENT_MODEL = cfg.subagentModel;
          extraKnownMarketplaces = {
            merry-band-of-pirates.source = {
              source = "git";
              url = "https://${secrets.forgejo.domain}/wrmilling/merry-band-of-pirates.git";
            };
          }
          // (cfg.extraSettings.extraKnownMarketplaces or { });
          enabledPlugins = {
            "skippy@merry-band-of-pirates" = true;
            "nagatha@merry-band-of-pirates" = true;
            "bilby@merry-band-of-pirates" = true;
          }
          // (cfg.extraSettings.enabledPlugins or { });
          permissions = {
            defaultMode = cfg.extraPermissions.defaultMode;
            allow =
              defaultPermissions.allow
              ++ lib.concatMap (s: s.claudePermissions) (lib.attrValues mcpHelper.servers)
              ++ cfg.extraPermissions.allow;
            deny = defaultPermissions.deny ++ cfg.extraPermissions.deny;
          };
        }
        // lib.optionalAttrs cfg.statusline.enable {
          statusLine = {
            type = "command";
            command = "${config.home.homeDirectory}/.claude/statusline-command.sh";
            padding = 0;
          };
          subagentStatusLine = {
            type = "command";
            command = "${config.home.homeDirectory}/.claude/subagent-statusline.sh";
            padding = 0;
          };
        };

      mcpServers = defaultMcpServers // cfg.extraMcpServers;
    };

    home.file.".claude/statusline-command.sh" = lib.mkIf cfg.statusline.enable {
      source = "${statuslinePackage}/bin/claude-statusline";
      executable = true;
    };

    home.file.".claude/subagent-statusline.sh" = lib.mkIf cfg.statusline.enable {
      source = "${subagentStatuslinePackage}/bin/claude-subagent-statusline";
      executable = true;
    };

    home.file.".claude/starship.toml" = lib.mkIf cfg.statusline.enable {
      source = starshipConfig;
    };
  };
}
