# The FULL nixarchy desktop: nixarchy's own NixOS and home-manager modules,
# as upstream ships them. Install/Remove/Update menus, the app selection in
# ~/.config/nixarchy/apps.nix, nixarchy-apply, preinstalls, default plugins,
# omatheme, Hyprforge -- all of it.
#
# The opposite of modules/features/omarchy.nix, which takes only nixarchy's
# package and rebuilds the session by hand. The two are alternatives: never
# import both on one machine (each registers an `omarchy` wayland session and
# sets programs.hyprland).
#
# ## What the consumer has to do, because magos cannot
#
# nixarchy's modules/nixos.nix imports home-manager, nix-flatpak and sops-nix
# itself. The module system dedupes imports by store path, so each one must be
# the SAME store path the consuming flake already imports, or every option they
# declare is declared twice and the machine stops evaluating. magos cannot see
# the consumer's inputs, so the follows live in the consumer's flake.nix:
#
#     magos.inputs.nixarchy.inputs = {
#       home-manager.follows = "home-manager";
#       nix-flatpak.follows = "nix-flatpak";
#       sops-nix.follows = "clan-core/sops-nix";
#     };
#
# ## What this module adds on top
#
# Only the three things nixarchy's doctor tells a machine like ours to set,
# plus wiring the home-manager half for one user:
#   - displayManager off by default: the machine keeps its own greeter
#   - one Hyprland, from this system's nixpkgs. nixarchy's `hyprland` input
#     brings its own nixpkgs, so Hyprland lands on an older glibc than mesa and
#     the session SIGABRTs a second in.
#   - autoUpdate stays off (its default): clan is the updater
{ self, ... }: {
  flake.nixosModules.nixarchy =
    {
      config,
      options,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.magos.nixarchy;

      # Omarchy 4.6 moved the built-in themes' stills out of its repo into
      # omacom/omarchy-themes-backgrounds, shipped on Arch as the package
      # `omarchy-themes-backgrounds` into /usr/share/omarchy/themes/<theme>/
      # backgrounds/. nixarchy ports neither that package nor the path
      # (data/omarchy-packages.nix lists only -intros and -loops, #1847), so
      # omarchy-theme-set found no stills and every theme got
      # omarchy-theme-bg-generate's logo-on-colour fallback. The repo is flat
      # (<theme>/<file>); rearrange it into the layout omarchy-theme-set reads
      # from $OMARCHY_PACKAGED_THEMES_PATH.
      themesBackgrounds = pkgs.runCommand "omarchy-themes-backgrounds" { } ''
        for dir in ${self.inputs.omarchy-themes-backgrounds}/*/; do
          theme=$(basename "$dir")
          mkdir -p "$out/$theme/backgrounds"
          cp -r "$dir". "$out/$theme/backgrounds/"
        done
      '';
    in
    {
      imports = [
        self.inputs.nixarchy.nixosModules.nixarchy

        # Declare apps and services here instead of through the Install menu.
        # These are nixarchy's own options -- the menu only ever uncomments
        # lines that set them -- so an alias gives the same per-app types and
        # `settings`, with no file in $HOME and nothing to copy into the flake:
        #   magos.nixarchy.apps.zen.enable = true;
        #   magos.nixarchy.services.syncthing.enable = true;
        (lib.mkAliasOptionModule [ "magos" "nixarchy" "apps" ] [ "programs" "nixarchy" "apps" ])
        (lib.mkAliasOptionModule [ "magos" "nixarchy" "services" ] [ "programs" "nixarchy" "services" ])
      ];

      options.magos.nixarchy = {
        enable = lib.mkEnableOption "the full nixarchy (Omarchy) desktop";

        user = lib.mkOption {
          type = lib.types.str;
          example = "alice";
          description = ''
            The user who logs into the Omarchy session. Gets nixarchy's
            home-manager module, the `input` group, and omatheme.
          '';
        };

        home = lib.mkOption {
          type = lib.types.deferredModule;
          default = { };
          description = ''
            Extra home-manager configuration for `user`, merged next to
            nixarchy's home module -- `programs.nixarchy.defaultTheme`,
            `.defaultPlugins` and friends.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        programs.nixarchy = {
          enable = true;
          inherit (cfg) user;
          displayManager = lib.mkDefault false;
        };

        # omatheme's hyprchroma applies each Omarchy theme's icon set
        # (icons.theme, e.g. everforest -> Yaru-sage) to GTK and Qt, but only
        # after checking it is installed -- in /usr/share/icons or
        # ~/.local/share/icons, neither of which NixOS uses. So it always
        # logged "requests icon theme 'Yaru-sage', which is not installed" and
        # skipped it, although yaru-theme is in the system profile. Teach both
        # checks the NixOS profile dirs.
        programs.nixarchyThemeEngine.package =
          options.programs.nixarchyThemeEngine.package.default.overrideAttrs
            (old: {
              postPatch = (old.postPatch or "") + ''
                for file in lib/sync-gtk-theme lib/sync-qt-kde-theme; do
                  substituteInPlace "$file" --replace-fail \
                    '[[ -d "/usr/share/icons/$value" || \' \
                    '[[ -d "/usr/share/icons/$value" || -d "/run/current-system/sw/share/icons/$value" || -d "/etc/profiles/per-user/''${USER:-$(id -un)}/share/icons/$value" || \'
                done
              '';
            });

        # Checkmate's themeAsksHyprlandAgainOnlyWhenItReloads races on a slow
        # builder. The fake hyprctl appends to `calls` and only then cats
        # response.json, so the start-up call that has already logged line 2
        # can still read the {"int":10} the test writes next. That makes the
        # radius 10 before the configreloaded event's call even starts, and
        # the plain QCOMPARE on 3 calls fails. Seen on a 2-vCPU CI slot
        # (Machines run 77, 2026-12-03); it passes on a workstation. Poll for
        # the third call the way the test already polls for the second.
        # The base is what the option defaults to for an app nixarchy packages.
        programs.nixarchy.apps.checkmate.package =
          self.inputs.nixarchy.packages.${pkgs.stdenv.hostPlatform.system}.checkmate.overrideAttrs
            (old: {
              postPatch = (old.postPatch or "") + ''
                substituteInPlace tests/checkmate_tests.cpp --replace-fail \
                  'QCOMPARE(lines(hypr.filePath("calls")), 3);' \
                  'QTRY_COMPARE(lines(hypr.filePath("calls")), 3);'
              '';
            });

        # nixarchy sets boot.kernelPackages = mkDefault linuxPackages_latest
        # (to get Panther Lake fixes upstream Omarchy backports), so turning it
        # on silently moves a machine off the kernel its NVIDIA module and the
        # rest of its setup were tested on (enginseer: 6.18 LTS -> 7.3). Keep
        # the NixOS default instead. 999 beats nixarchy's mkDefault (1000), and
        # a machine that sets its own kernel still wins.
        #
        # (This was first suspected of causing a Brave-crashes-Hyprland i915
        # ENOMEM; it did not -- the crash reproduces on 6.18 too.)
        boot.kernelPackages = lib.mkOverride 999 pkgs.linuxPackages;

        # Where omarchy-theme-set looks for the stills (themesBackgrounds above):
        # `${OMARCHY_PACKAGED_THEMES_PATH:-/usr/share/omarchy/themes}`. It runs
        # both from the login session (terminal, Hyprland binds) and from the
        # omarchy-shell user service behind the theme picker, which gets only
        # its unit's environment, so set it in both. A theme switch copies the
        # stills into ~/.local/state/omarchy/current/theme/backgrounds.
        environment.sessionVariables.OMARCHY_PACKAGED_THEMES_PATH = "${themesBackgrounds}";
        systemd.user.settings.Manager.DefaultEnvironment =
          "OMARCHY_PACKAGED_THEMES_PATH=${themesBackgrounds}";

        programs.hyprland = {
          package = lib.mkForce pkgs.hyprland;
          portalPackage = lib.mkForce pkgs.xdg-desktop-portal-hyprland;
        };

        home-manager.users.${cfg.user} = {
          imports = [
            self.inputs.nixarchy.homeManagerModules.nixarchy
            cfg.home
          ];
          programs.nixarchy.enable = true;
        };
      };
    };
}
