{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.homeType.personal;
  sandboxLib = import ../../lib/agent-sandbox.nix { inherit lib; };

  agentProviders = {
    z-ai.apiKeyFile = config.sops.secrets."providers/z-ai/apiKey".path;
    opencode-go.apiKeyFile = config.sops.secrets."providers/opencode-go/apiKey".path;
  };
in
{
  options.modules.homeType.personal = {
    enable = lib.mkEnableOption "personal home-manager modules";
  };

  config = lib.mkIf cfg.enable {
    sops.secrets."providers/z-ai/apiKey" = {
      sopsFile = ../../secrets/agents.yaml;
    };

    sops.secrets."providers/opencode-go/apiKey" = {
      sopsFile = ../../secrets/agents.yaml;
    };

    sops.secrets.${sandboxLib.sshSecretName} = {
      sopsFile = ../../secrets/agents.yaml;
      mode = "0400";
    };

    # Read-only in-cluster credential for the agent sandbox (k3s-gitops:kube-system/agent-readonly).
    sops.secrets."sandbox/kubeconfig" = {
      sopsFile = ../../secrets/agents.yaml;
      mode = "0400";
    };

    # sops-nix's `path` is always a symlink into a per-generation runtime
    # directory, which virtiofs shares as a dangling symlink in the guest
    # (the target only means something on the host). Copy the real,
    # dereferenced bytes to the fixed path the sandbox's extraShares mounts
    # as ~/.kube instead.
    home.activation.agentSandboxKubeconfig = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
      run ${pkgs.coreutils}/bin/install -Dm0400 \
        ${config.sops.secrets."sandbox/kubeconfig".path} \
        "/home/w4cbe/.config/agent-sandbox/kube/config"
    '';

    # Same dereferencing as the kubeconfig above -- gives the sandbox's
    # extraShares a fixed, non-symlink path to mount z.ai's API key from.
    home.activation.agentSandboxZAiKey = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
      run ${pkgs.coreutils}/bin/install -Dm0400 \
        ${config.sops.secrets."providers/z-ai/apiKey".path} \
        "/home/w4cbe/.config/agent-sandbox/z-ai/api-key"
    '';

    # Same dereferencing as the z-ai key above -- gives the sandbox's
    # extraShares a fixed, non-symlink path to mount OpenCode Go's API key from.
    home.activation.agentSandboxOpencodeGoKey = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
      run ${pkgs.coreutils}/bin/install -Dm0400 \
        ${config.sops.secrets."providers/opencode-go/apiKey".path} \
        "/home/w4cbe/.config/agent-sandbox/opencode-go/api-key"
    '';

    # Host-only; the shared workspace's .codegraph is guest-writable.
    home.sessionVariables.CODEGRAPH_NO_PROMPT_HOOK = "1";

    modules = {
      home.base.enable = true;
      home.sops.enable = true;
      home.terminal.atuin.enable = true;
      home.terminal.claude-code = {
        enable = true;
        providers = agentProviders;
      };
      home.terminal.development.enable = true;
      home.terminal.fish.enable = true;
      home.terminal.general.enable = true;
      home.terminal.git.enable = true;
      home.terminal.gpg.enable = true;
      home.terminal.k8s-utils.enable = true;
      home.terminal.starship.enable = true;
      home.terminal.tmux.enable = true;
      home.terminal.vim.enable = true;
      home.terminal.opencode = {
        enable = true;
        providers = agentProviders;
      };
      home.terminal.codex = {
        enable = true;
        providers = agentProviders;
      };
      home.terminal.maki = {
        enable = true;
        providers = agentProviders;
      };
      home.graphical.alacritty.enable = true;
      home.graphical.discord.enable = true;
      home.graphical.firefox.enable = true;
      # home.graphical.keybase.enable = true;
      home.graphical.minecraft-client.enable = true;
      home.graphical.obsidian.enable = true;
      home.graphical.obsidian.vaults.personal.enable = true;
      home.graphical.obsidian.plugins.localRestApi.enable = true;
      home.graphical.onedrivegui.enable = true;
      home.scripts.nfsmount.enable = true;
      home.graphical.xresources.enable = true;
    };

    home.packages = lib.mkMerge [
      (lib.mkIf pkgs.stdenv.hostPlatform.isx86_64 [ pkgs.slack ])
      (lib.mkIf pkgs.stdenv.hostPlatform.isAarch64 [ ])
      [
        pkgs.claude-desktop
        pkgs.element-desktop
        pkgs.signal-desktop
        pkgs.sable
        # pkgs.gomuks-desktop
        pkgs.gparted
        pkgs.keepassxc
        pkgs.vlc
        pkgs.hugo
        pkgs.libreoffice
        pkgs.chromium # Will not run from nix-shell for some reason
        pkgs.calibre
        pkgs.deskflow
        pkgs.herdr-core
        pkgs.herdr-app
      ]
    ];
  };
}
