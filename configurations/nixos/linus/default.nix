{
  config,
  inputs,
  pkgs,
  secrets,
  ...
}:
{
  imports = [
    inputs.home-manager.nixosModules.home-manager
    ./hardware.nix
  ];

  sops.secrets."headplane/cookie_secret_path" = {
    owner = "headscale";
    sopsFile = ../../../secrets/linus.yaml;
  };

  sops.secrets."headplane/headscale_api_key" = {
    owner = "headscale";
    sopsFile = ../../../secrets/linus.yaml;
  };

  modules = {
    machineType.server.enable = true;
    nixos.sshd.banner = "${secrets.sshd.p_banner}";
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Use grub boot loader
  boot.loader.grub.enable = true;

  networking = {
    hostName = "linus"; # Define your hostname.
    domain = secrets.hosts.common.p_domain;
    nameservers = secrets.hosts.common.nameservers;
    interfaces.eth0 = {
      ipv4.addresses = [
        {
          address = secrets.hosts.linus.ipAddress;
          prefixLength = secrets.hosts.linus.prefixLength;
        }
      ];
    };
    defaultGateway = {
      address = secrets.hosts.linus.gateway;
      interface = "eth0";
    };
  };

  networking.firewall.allowedTCPPorts = [
    80
    443
  ];
  security.acme.acceptTerms = true;
  security.acme.defaults.email = "admin@${secrets.hosts.common.p_domain}";
  security.acme.defaults.keyType = "ec384";

  services = {
    headscale = {
      enable = true;
      address = "127.0.0.1";
      port = 8080;
      settings = {
        server_url = "https://h.${secrets.hosts.common.p_domain}";
        dns = {
          base_domain = "n.${secrets.hosts.common.p_domain}";
          nameservers.global = secrets.hosts.common.nameservers;
        };
      };
    };

    headplane = {
      enable = true;
      settings = {
        integration.agent = {
          enabled = true;
        };
        headscale = {
          api_key_path = config.sops.secrets."headplane/headscale_api_key".path;
        };
        server = {
          cookie_secret_path = config.sops.secrets."headplane/cookie_secret_path".path;
        };
      };
    };

    nginx.enable = true;
    nginx.virtualHosts."${secrets.hosts.common.p_domain}" = {
      forceSSL = true;
      enableACME = true;
      root = "/var/www/${secrets.hosts.common.p_domain}";
    };

    nginx.virtualHosts."h.${secrets.hosts.common.p_domain}" = {
      forceSSL = true;
      enableACME = true;
      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString config.services.headscale.port}";
        proxyWebsockets = true;
      };

      locations."/admin/" = {
        proxyPass = "http://127.0.0.1:${toString config.services.headplane.settings.server.port}";
        proxyWebsockets = true;
      };
    };
  };

  environment.systemPackages = [ config.services.headscale.package ];

  system.stateVersion = "25.05";
}
