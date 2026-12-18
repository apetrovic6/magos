{
  description = "Magos DE";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";

    wrapper-modules.url = "github:BirdeeHub/nix-wrapper-modules";

    # Pins the whole opencode build, and with it bun -- bun is the actual
    # culprit, not opencode. Every prompt dies with
    #   TypeError: undefined is not an object (evaluating 'a.name')
    #     at SystemPrompt.environment
    # reproducible with OPENCODE_CONFIG={} in an empty directory, no MCP,
    # plugins or project config needed.
    #
    # The 2026-09-17 flake update (nixpkgs 8ce4ef6c -> b1b87598) moved two
    # things at once: opencode 1.18.29 -> 1.18.30 AND bun 1.3.13 -> 1.4.2.
    # Measured:
    #   opencode 1.18.29 + bun 1.3.13  works
    #   opencode 1.18.30 + bun 1.4.2   fails
    #   opencode 1.18.29 + bun 1.4.2   fails   <- source constant, bun alone
    # So bun 1.4.2 is sufficient to break it. NOT tested: 1.18.30 + bun 1.3.13,
    # so bun is not proven necessary. opencode is built with `bun build
    # --compile`, so the runtime is baked in and the nixpkgs pin covers both.
    # Retest against a newer bun before dropping this.
    nixpkgs-opencode.url = "github:nixos/nixpkgs/8ce4ef6cb6f871616146b9fe26d2a5ae594e94fe";

    hyprland.url = "github:hyprwm/Hyprland";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Code-graph MCP server (tree-sitter + SQLite, local, stdio). Tag v0.12.1
    # reports itself as 0.12.0. Its flake builds without the browser UI.
    codebase-memory-mcp = {
      url = "github:DeusData/codebase-memory-mcp/v0.12.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    elephant.url = "github:abenz1267/elephant";
    walker = {
      url = "github:abenz1267/walker";
      inputs.elephant.follows = "elephant";
    };

    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    helix = {
      url = "github:helix-editor/helix/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pinned to an exact rev, not the branch: the eight patches in
    # modules/features/helix/_config/steel-inlay-hints are generated against it,
    # and a bare `nix flake update` moving the branch head silently invalidates
    # them. Bumping is deliberate work -- re-apply the stack against the new rev
    # (`git am` the series onto a checkout), rebuild, and re-verify the DAP and
    # decoration APIs the plugin depends on -- so it is done by editing this rev,
    # never by letting the branch drift.
    helix-w-plugins = {
      url = "github:mattwparas/helix/ee451df4ff6b0f6416a128f26affc2052b0669c6";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    helix-plugins = {
      url = "github:maxschipper/helix-plugins-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # numtide/nix-ai-tools, renamed. The bare .../llm-agents (no .nix) 404s.
    #
    # No nixpkgs `follows`: its recipes are tested against its own pin, not
    # ours. Following ours, omp 18.18.1 failed at llm-agents e7ec2ce in
    # zstd-sys's build script, while the same rev on its own nixpkgs built.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # Nautili (DevZero's opencode fork), packaged from its prebuilt npm binary.
    # The repository is public, but the work org rejects personal access tokens
    # (HTTP 403), and a github: input sends the configured github.com token. Over
    # git+https Nix sends no token, so it fetches anonymously everywhere: CI, a new
    # machine, auspex. (git+ssh worked only where the SSH key is, and broke the
    # nightly update-flake job from 2026-12-07.)
    nautili = {
      url = "git+https://github.com/devzero-inc/nautili-harness-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # ── Strata file manager (modules/features/strata-files.nix) ───────
    #
    # Keyboard-first Rust file manager. Named `strata-files` (NOT `strata`):
    # the bare `strata` name means the owner's local-LLM stack elsewhere. Its
    # flake exposes `packages.<system>.default` for x86_64/aarch64-linux, and
    # the package's passthrus (fileChooserPortal / fileManagerService) carry
    # the opt-in xdg-desktop-portal FileChooser and org.freedesktop.FileManager1
    # integrations (see the module header).
    strata-files = {
      url = "github:lgse/strata";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Developed out of tree at ~/clan/connect.hx. Published at
    # github:apetrovic6/connect.hx, but deliberately still a path: input so
    # local edits can be tested without pushing -- nix pins a path: input by
    # narHash, so a change there needs `nix flake update connect-hx` here
    # before a rebuild picks it up. Switch the url when that stops being
    # convenient. The follows keep its helixPlugins scope identical to the one
    # above, so run-command is not built twice.
    connect-hx = {
      # url = "path:/home/apetrovic/clan/connect.hx";
      url = "github:apetrovic6/connect.hx";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.helix-plugins.follows = "helix-plugins";
    };

    # Developed out of tree at ~/clan/inline-values.hx, same arrangement as
    # connect-hx above: a path: input while it is young, pinned by narHash,
    # so a local edit needs `nix flake update inline-values-hx` here before
    # a rebuild picks it up. The follows keep its helixPlugins scope
    # identical to the one above, so buildHelixPlugin is not built twice.
    inline-values-hx = {
      url = "github:apetrovic6/inline-values.hx";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.helix-plugins.follows = "helix-plugins";
    };

    treefmt-nix.url = "github:numtide/treefmt-nix";

    tree-sitter-rstml = {
      url = "github:rayliwell/tree-sitter-rstml/v2.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # ── Omarchy desktop (modules/features/omarchy.nix) ──────────────────
    #
    # nixarchy is consumed for its PACKAGE only -- 1924 lines of
    # de-Arch-ification over 444 upstream Omarchy scripts -- and none of its
    # modules are imported. See the header of modules/features/omarchy.nix.
    #
    # No sops-nix `follows` here, and that is deliberate rather than an
    # oversight. nixarchy's modules/nixos.nix imports its OWN sops-nix
    # unconditionally and declares every `sops.*` option, so a consumer that
    # already has one (clan-core's, say) would get each option declared twice
    # by two different store paths and the machine would stop evaluating --
    # with an error naming store paths rather than inputs. That bites a wrapper
    # which imports nixarchy's modules; this module imports NONE of them, so
    # nixarchy's sops-nix only ever sits in the lock graph and is never
    # evaluated, built, or able to collide.
    nixarchy = {
      url = "github:olafkfreund/nixarchy/v4.6.1-2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The built-in Omarchy themes' stills (modules/features/nixarchy.nix).
    # From Omarchy 4.6 they live in this repo, not Omarchy's, and ship as the
    # Arch package `omarchy-themes-backgrounds`, which nixarchy doesn't port.
    omarchy-themes-backgrounds = {
      url = "github:omacom/omarchy-themes-backgrounds";
      flake = false;
    };

    # Omarchy shell plugins. `flake = false` because the module consumes each
    # source tree directly -- a manifest.json plus QML, per Omarchy's plugin
    # contract -- and wants nothing from these repos' own flakes.
    nixarchy-herdr = {
      url = "github:olafkfreund/nixarchy-herdr";
      flake = false;
    };

    nixarchy-podman = {
      url = "github:olafkfreund/nixarchy-podman";
      flake = false;
    };

    nixarchy-winvm = {
      url = "github:olafkfreund/nixarchy-winvm";
      flake = false;
    };

    nixarchy-microvm = {
      url = "github:olafkfreund/nixarchy-microvm";
      flake = false;
    };

    nixarchy-lofi-focus = {
      url = "github:olafkfreund/nixarchy-lofi-focus";
      flake = false;
    };

    nixarchy-plugin-browser = {
      url = "github:olafkfreund/nixarchy-plugin-browser";
      flake = false;
    };

    # Omarchroma, packaged for NixOS: a runtime theme engine that retints GTK,
    # Qt, terminals, shells and electron apps the moment a theme is switched.
    # It COMPLEMENTS omarchy-theme-set rather than replacing it, through hooks
    # in ~/.config/omarchy/hooks/theme-set.d/. A real flake, and its
    # nixosModules.default is standalone -- it declares
    # programs.nixarchyThemeEngine and never touches programs.nixarchy.
    nixarchy-omatheme = {
      url = "github:olafkfreund/nixarchy-omatheme";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
  };

  outputs =
    inputs@{
      self,
      flake-parts,
      import-tree,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        (import-tree ./modules)
        inputs.treefmt-nix.flakeModule
        inputs.home-manager.flakeModules.home-manager
      ];

      flake.nixosModules.default =
        {
          pkgs,
          lib,
          config,
          ...
        }:
        {
          imports = [
            self.nixosModules.stylix
          ];

          # magos.helix.theme = "everforest_dark";
          magos.stylix.enable = true;
        };

      perSystem =
        {
          config,
          self',
          inputs',
          pkgs,
          system,
          ...
        }:
        {
          treefmt = {
            projectRootFile = "flake.nix";
            programs.nixfmt.enable = true; # Nix formatter
            # add more: programs.prettier.enable = true; etc.
          };

          devShells.default =
            with pkgs;
            mkShell {
              packages = [
                nil
                nixd
                steel
                steel-language-server
              ];
            };
        };

      # flake = {
      # The usual flake attributes can be defined here, including system-
      # agnostic ones like nixosModule and system-enumerating ones, although
      # those are more easily expressed in perSystem.
      #
      # };
      #
    };
}
