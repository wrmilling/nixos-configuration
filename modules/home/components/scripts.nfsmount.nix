{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.home.scripts.nfsmount;
  nfsmount = pkgs.writeShellApplication {
    name = "nfsmount";
    runtimeInputs = [ pkgs.coreutils ];
    # sudo, mount and umount must come from the system PATH (setuid wrappers + mount.nfs helper).
    text = ''
      defaults="${lib.concatStringsSep "," cfg.defaultOptions}"

      print_help () {
        cat <<EOF
      usage: nfsmount [-o OPTIONS] <server:/export> <target>
             nfsmount -u <target>

      Mount an NFS export with laptop-friendly defaults, so an unreachable
      server returns errors instead of hanging everything that touches it.

      Options:
        -o OPTIONS  Extra mount options, appended to (and overriding) the defaults
        -u          Unmount <target> (forced + lazy, works even if the server is gone)
        -h          Print this help

      Defaults: $defaults

      Examples:
        nfsmount 192.0.2.10:/export/share /mnt/share
        nfsmount -o ro 192.0.2.10:/export/share /mnt/share
        nfsmount -o vers=3 192.0.2.20:/export/legacy /mnt/legacy
        nfsmount -u /mnt/share
      EOF
      }

      extra=""
      unmount=false
      while getopts ":o:uh" opt; do
        case "$opt" in
          o) extra="$OPTARG" ;;
          u) unmount=true ;;
          h) print_help; exit 0 ;;
          :) echo "nfsmount: -$OPTARG needs an argument" >&2; exit 2 ;;
          *) echo "nfsmount: unknown option -$OPTARG" >&2; print_help >&2; exit 2 ;;
        esac
      done
      shift $((OPTIND - 1))

      if $unmount; then
        if [ $# -ne 1 ]; then print_help >&2; exit 2; fi
        exec sudo umount -f -l "$1"
      fi

      if [ $# -ne 2 ]; then print_help >&2; exit 2; fi
      source="$1"
      target="$2"

      case "$source" in
        *:/*) ;;
        *) echo "nfsmount: source must look like server:/export, got '$source'" >&2; exit 2 ;;
      esac

      host="''${source%%:/*}"
      host="''${host#[}"
      host="''${host%]}"
      if ! timeout ${toString cfg.probeTimeout} bash -c "</dev/tcp/$host/2049" 2>/dev/null; then
        echo "nfsmount: $host is not reachable on port 2049, not mounting" >&2
        exit 1
      fi

      if mountpoint -q "$target"; then
        echo "nfsmount: $target is already a mount point" >&2
        exit 1
      fi

      [ -d "$target" ] || sudo mkdir -p "$target"

      options="$defaults''${extra:+,$extra}"
      sudo mount -t nfs -o "$options" "$source" "$target"
      echo "Mounted $source on $target ($options)"
    '';
  };
in
{
  options.modules.home.scripts.nfsmount = {
    enable = lib.mkEnableOption "nfsmount script";

    defaultOptions = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "vers=4"
        "soft"
        "timeo=50"
        "retrans=2"
        "retry=0"
        "noatime"
      ];
      description = "Mount options nfsmount always passes; -o options are appended after these.";
    };

    probeTimeout = lib.mkOption {
      type = lib.types.int;
      default = 3;
      description = "Seconds to wait for the server's NFS port before giving up.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ nfsmount ];
  };
}
