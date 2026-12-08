# Based on the upstream nixpkgs derivation (pkgs/by-name/on/onedrive/package.nix,
# maintained by peterhoeg, bertof and guylamar2006). Tracks upstream master to pick up
# the monitor-mode memory fix (abraunegg/onedrive#3954) ahead of a release; remove once
# nixpkgs ships a release containing it (> 2.5.12). Shadows pkgs.onedrive so onedrivegui
# picks it up too. The build logic should stay in sync with nixpkgs' package.nix.
{
  lib,
  stdenv,
  fetchFromGitHub,

  # native
  autoreconfHook,
  installShellFiles,
  ldc,
  pkg-config,

  # host
  coreutils,
  curl,
  dbus,
  libnotify,
  sqlite,
  systemd,
  testers,

  # Boolean flags
  withSystemd ? lib.meta.availableOn stdenv.hostPlatform systemd,
}:
let
  versions = lib.importJSON ./versions.json;
  inherit (versions) version rev;
in
stdenv.mkDerivation (finalAttrs: {
  pname = "onedrive";
  inherit version;

  src = fetchFromGitHub {
    owner = "abraunegg";
    repo = "onedrive";
    inherit rev;
    hash = versions.hash;
  };

  outputs = [
    "out"
    "doc"
    "man"
  ];

  nativeBuildInputs = [
    autoreconfHook
    installShellFiles
    ldc
    pkg-config
  ];

  buildInputs = [
    curl
    dbus
    libnotify
    sqlite
  ]
  ++ lib.optionals withSystemd [ systemd ];

  configureFlags = [
    (lib.enableFeature true "notifications")
    (lib.withFeatureAs withSystemd "systemdsystemunitdir" "${placeholder "out"}/lib/systemd/system")
    (lib.withFeatureAs withSystemd "systemduserunitdir" "${placeholder "out"}/lib/systemd/user")
  ];

  # we could also pass --enable-completions to configure but we would then have to
  # figure out the paths manually and pass those along.
  postInstall = ''
    installShellCompletion --cmd onedrive \
      --bash contrib/completions/complete.bash \
      --fish contrib/completions/complete.fish \
      --zsh contrib/completions/complete.zsh

    substituteInPlace $out/lib/systemd/user/onedrive.service $out/lib/systemd/system/onedrive@.service \
      --replace-fail "/bin/sh -c 'sleep 15'" "${coreutils}/bin/sleep 15"
  '';

  passthru = {
    updateScript = ./update.sh;
    # Without .git in the source, the binary reports the last release from configure.ac.
    tests.version = testers.testVersion {
      package = finalAttrs.finalPackage;
      version = "v${lib.head (lib.splitString "-unstable-" version)}";
    };
  };

  meta = {
    homepage = "https://github.com/abraunegg/onedrive";
    description = "Complete tool to interact with OneDrive on Linux (upstream build from git)";
    changelog = "https://github.com/abraunegg/onedrive/blob/${rev}/changelog.md";
    license = lib.licenses.gpl3Only;
    mainProgram = "onedrive";
    platforms = lib.platforms.linux;
  };
})
