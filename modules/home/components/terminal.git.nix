{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.home.terminal.git;

  # The sandbox guest can write .git/config in shared trees, and repo config
  # outranks the global hooksPath below, so refuse keys that could run commands.
  gitGuard = pkgs.writeShellApplication {
    name = "git";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      real=${pkgs.gitFull}/bin/git
      [ "''${AGENT_SANDBOX_GUARD:-}" = off ] && exec "$real" "$@"

      args=("$@")
      dir=.
      gitdir=
      sub=
      i=0
      while [ "$i" -lt "''${#args[@]}" ]; do
        a=''${args[$i]}
        case $a in
          -C)
            i=$((i + 1))
            c=''${args[$i]:-}
            case $c in /*) dir=$c ;; *) dir=$dir/$c ;; esac
            ;;
          --git-dir=*) gitdir=''${a#--git-dir=} ;;
          --git-dir)
            i=$((i + 1))
            gitdir=''${args[$i]:-}
            ;;
          -c | --work-tree | --namespace) i=$((i + 1)) ;;
          -*) ;;
          *)
            sub=$a
            break
            ;;
        esac
        i=$((i + 1))
      done
      case $sub in "" | config | version | help) exec "$real" "$@" ;; esac

      probe=("$real" -C "$dir")
      [ -n "$gitdir" ] && probe+=(--git-dir="$gitdir")
      paths=$("''${probe[@]}" rev-parse --path-format=absolute --git-common-dir --git-dir 2>/dev/null) || exec "$real" "$@"
      common=''${paths%%$'\n'*}
      own=''${paths#*$'\n'}
      case $(realpath -m "$common")/ in "$(realpath -m "$HOME/workspace")"/*) ;; *) exec "$real" "$@" ;; esac

      bad=()
      for f in "$common/config" "$own/config.worktree"; do
        [ -f "$f" ] || continue
        while IFS= read -r -d "" entry; do
          key=''${entry%%$'\n'*}
          val=
          [ "$key" != "$entry" ] && val=''${entry#*$'\n'}
          case ''${key,,} in
            core.repositoryformatversion | core.filemode | core.bare | core.logallrefupdates | \
              core.ignorecase | core.precomposeunicode | core.symlinks | extensions.*) continue ;;
            remote.*.url | remote.*.pushurl | remote.*.fetch | remote.*.push | remote.*.prune | \
              remote.*.tagopt | remote.*.mirror | remote.*.promisor | remote.*.partialclonefilter) continue ;;
            branch.*.remote | branch.*.pushremote | branch.*.merge | branch.*.rebase | \
              branch.*.description | branch.*.vscode-merge-base) continue ;;
            submodule.*.url | submodule.*.active) continue ;;
          esac
          case "''${key,,}=$val" in
            "filter.git-crypt.smudge=git-crypt smudge" | "filter.git-crypt.clean=git-crypt clean" | \
              "filter.git-crypt.required=true" | "diff.git-crypt.textconv=git-crypt diff") continue ;;
          esac
          bad+=("$f: $key=$val")
        done < <("$real" config --file "$f" --null --list)
      done

      if [ "''${#bad[@]}" -gt 0 ]; then
        echo "git: refusing to run; repo config sets keys outside the workspace allowlist:" >&2
        printf '  %s\n' "''${bad[@]}" >&2
        echo "Review them, then 'git config --unset <key>' or rerun with AGENT_SANDBOX_GUARD=off." >&2
        exit 1
      fi
      exec "$real" "$@"
    '';
  };

  guardedGit = pkgs.symlinkJoin {
    name = "git-guarded-${pkgs.gitFull.version}";
    inherit (pkgs.gitFull) version meta;
    paths = [ pkgs.gitFull ];
    postBuild = ''
      rm $out/bin/git
      ln -s ${lib.getExe gitGuard} $out/bin/git
    '';
  };
in
{
  options.modules.home.terminal.git = {
    enable = lib.mkEnableOption "git terminal packages / settings";
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      pkgs.lazygit
    ];

    programs.git = {
      enable = true;
      package = if config.modules.homeType.agentSandbox.enable then pkgs.gitFull else guardedGit;

      signing = {
        key = lib.mkDefault "0xA44A3B1758373973";
        signByDefault = lib.mkDefault true;
        format = "openpgp";
      };
      settings = {
        credential.credentialStore = "gpg";
        # credential.helper = "${pkgs.git-credential-manager}/bin/git-credential-manager";
        sendemail.smtpserver = "smtp.gmail.com";
        sendemail.smtpuser = "winston@wrmilling.com";
        sendemail.smtpencryption = "tls";
        sendemail.smtpserverport = 587;
        user = {
          name = lib.mkDefault "Winston R. Milling";
          email = lib.mkDefault "Winston@Milli.ng";
        };
        alias = {
          st = "status";
          di = "diff";
          co = "checkout";
          cm = "commit";
          cs = "commit -S";
          csf = "commit -S --amend --no-edit";
          br = "branch";
          sta = "stash";
          llog = "log --date=local";
          flog = "log --pretty=fuller --decorate";
          lg = "log --graph --pretty=format:'%Cred%h%Creset -%C(yellow)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an> [%G?]%Creset' --abbrev-commit --date=relative";
          lol = "log --graph --decorate --oneline";
          lola = "log --graph --decorate --oneline --all";
          blog = "log origin/master... --left-right";
          ds = "diff --staged";
          fixup = "commit --fixup";
          squash = "commit --squash";
          unstage = "reset HEAD";
          run = "rebase master@{u}";
          pom = "push origin master";
          poh = "push origin HEAD";
        };
      };
      ignores = [
        ".direnv"
        "result"
      ];
      # Neutralize hooks the sandbox guest could plant in shared trees.
      includes = [
        {
          condition = "gitdir:~/workspace/";
          contents.core.hooksPath = "${pkgs.emptyDirectory}";
        }
      ];
    };
  };
}
