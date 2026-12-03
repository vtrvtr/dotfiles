{
  inputs,
  lib,
  pkgs,
  withHostGpu,
  ...
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  packageFrom = input: fallback: lib.attrByPath [ system "default" ] fallback input.packages;

  # Keep the X11 clipboard helper available when a development shell replaces PATH.
  terminalNeovim =
    if pkgs.stdenv.hostPlatform.isLinux then
      pkgs.neovim.override {
        wrapperArgs = [
          "--suffix"
          "PATH"
          ":"
          (lib.makeBinPath [ pkgs.xclip ])
        ];
      }
    else
      pkgs.neovim;

  commonPackages = with pkgs; [
    ast-grep
    atuin
    basedpyright
    bat
    binsider
    bottom
    brush
    cargo-nextest
    cargo-workspaces
    chafa
    difftastic
    dust
    erdtree
    fd
    fzf
    gh
    gh-dash
    hyperfine
    jless
    jujutsu
    jjui
    just
    lla
    lldb
    mermaid-cli
    terminalNeovim
    nodejs_24
    pik
    pipx
    presenterm
    python3Packages.debugpy
    ripgrep
    ruff
    rustup
    starship
    tree-sitter
    uv
    watchman
    watchexec
    yazi
    zoxide
  ];

  graphicalPackages = [ (withHostGpu pkgs.neovide [ "neovide" ]) ];

  # Only the wild entry points: the package also ships an ld wrapper and propagates glibc's
  # tools, which would shadow the host's ld, ldd and friends. Projects opt in per config.toml.
  wildEntryPoints = pkgs.runCommand "wild-bin" { } ''
    mkdir -p "$out/bin"
    ln -s ${pkgs.wild}/bin/wild ${pkgs.wild}/bin/ld.wild "$out/bin/"
  '';

  linuxPackages = with pkgs; [
    oxker
    simplescreenrecorder
    wildEntryPoints
  ];
in
{
  nixpkgs.config.allowUnfree = true;

  home.packages =
    commonPackages
    ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux linuxPackages
    ++ graphicalPackages
    ++ [
      (packageFrom inputs.claude-code pkgs.claude-code)
      (packageFrom inputs.jj-ryu pkgs.jj-ryu)
      (packageFrom inputs.pi pkgs.pi)
      (packageFrom inputs.television pkgs.television)
    ];
}
