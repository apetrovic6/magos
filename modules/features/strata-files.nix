# Strata (https://github.com/lgse/strata), a keyboard-first Rust file manager,
# as a magos feature.
#
# Upstream's flake exposes `packages.<system>.default` for x86_64-linux and
# aarch64-linux, built from `package.nix` with `STRATA_INTEGRATIONS=package`.
# In that mode the binary does NOT install its desktop integrations itself; the
# package instead exposes two passthrus, each a derivation of service files
# whose `Exec=` already points at the wrapped binary:
#
#   .fileChooserPortal  -> share/xdg-desktop-portal/portals/strata.portal
#                        + share/dbus-1/services/org.freedesktop.impl.portal.desktop.strata.service
#   .fileManagerService -> share/dbus-1/services/io.github.lgse.Strata.FileManager1.service
#
# Upstream's docs (docs/packaging.md, README "Nix and NixOS") wire the portal
# through `xdg.portal.extraPortals` + `xdg.portal.config.common` and the
# FileManager1 service through `services.dbus.packages`. Both are opt-in
# upstream and off by default here: either one changes system-wide behaviour
# (which process owns the FileChooser backend / the org.freedesktop.FileManager1
# bus name), so merely installing Strata must not flip them.
#
# Config is `~/.config/strata/settings.toml`, a flat TOML table whose full key
# set and defaults live in `crates/strata-desktop/src/settings.rs` (`Preferences`,
# `defaults`). It is a per-user file resolved through `$XDG_CONFIG_HOME/strata`
# (glib::user_config_dir) with no `/etc` fallback, so the `settings` option and
# the generated theme are rendered by the home-manager module; the NixOS module
# only does the system-level package/portal/FileManager1 wiring.
#
# Theme integration matches the other magos features: Strata's custom-theme TOML
# (`~/.config/strata/themes/<id>.toml`) maps Base16 to its nine semantic tokens
# plus the five code-preview syntax roles (docs/themes.md), so we generate
# `magos.toml` from `config.lib.stylix.colors` when stylix is present, else
# `self.lib.colors`, and anchor `theme = "magos"` by default.
{
  self,
  inputs,
  ...
}:
let
  defaultTheme = self.lib.colors.everforest-dark-soft;

  # Strata's nine interface tokens and five code-preview syntax roles, mapped
  # from Base16 exactly as upstream documents in docs/themes.md (its own
  # tinted-Base16 loader uses the same pairs). Base16 values here are hex
  # without the leading `#`.
  themeToml = colors: ''
    name = "Magos"
    background = "#${colors.base00}"
    surface = "#${colors.base01}"
    text = "#${colors.base05}"
    accent = "#${colors.base0D}"
    danger = "#${colors.base08}"
    muted = "#${colors.base02}"
    highlight = "#${colors.base02}"
    border = "#${colors.base03}"
    dim_text = "#${colors.base04}"
    syntax_keyword = "#${colors.base0E}"
    syntax_string = "#${colors.base0B}"
    syntax_constant = "#${colors.base09}"
    syntax_type = "#${colors.base0A}"
    syntax_preprocessor = "#${colors.base0C}"
  '';
in
{
  # System-level: the package on the system PATH, plus the two opt-in desktop
  # integrations (portal FileChooser backend, FileManager1 D-Bus service).
  flake.nixosModules.strata-files =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      inherit (lib)
        mkIf
        mkOption
        mkEnableOption
        types
        ;
      cfg = config.magos.strata-files;
      strata = cfg.package;
    in
    {
      options.magos.strata-files = {
        enable = mkEnableOption "Strata, a keyboard-first file manager";

        package = mkOption {
          type = types.package;
          default = inputs.strata-files.packages.${pkgs.stdenv.hostPlatform.system}.default;
          defaultText = lib.literalExpression "inputs.strata-files.packages.\${pkgs.stdenv.hostPlatform.system}.default";
          description = "The Strata package to install.";
        };

        fileChooserPortal = {
          enable = mkEnableOption "Strata as the xdg-desktop-portal FileChooser backend";

          backends = mkOption {
            type = types.listOf types.str;
            default = [ "gtk" ];
            description = ''
              Preferred FileChooser backends, Strata first. Replace `gtk` with
              the backend your desktop already uses (e.g. `gnome` or `kde`).
            '';
          };
        };

        fileManagerService = mkEnableOption ''
          Strata's org.freedesktop.FileManager1 D-Bus service, so Strata answers
          "Open file location" requests. Off by default: desktops that ship
          their own provider for that bus name should leave it off.
        '';
      };

      config = mkIf cfg.enable {
        environment.systemPackages = [ strata ];

        xdg.portal = mkIf cfg.fileChooserPortal.enable {
          enable = true;
          extraPortals = [ strata.fileChooserPortal ];
          config.common."org.freedesktop.impl.portal.FileChooser" = [
            "strata"
          ]
          ++ cfg.fileChooserPortal.backends;
        };

        services.dbus.packages = mkIf cfg.fileManagerService [
          strata.fileManagerService
        ];
      };
    };

  # User-level: the binary on the user's PATH, settings.toml, the generated
  # Magos theme, and the inode/directory default handler.
  flake.homeModules.strata-files =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      inherit (lib)
        mkIf
        mkOption
        mkEnableOption
        types
        ;
      cfg = config.magos.strata-files;
      colors = config.lib.stylix.colors or defaultTheme;
      tomlFormat = pkgs.formats.toml { };
      theme = pkgs.writeText "magos.toml" (themeToml colors);
      # `theme = "magos"` is the default anchor; a `settings.theme` set by the
      # user wins, since `//` prefers the right-hand side.
      settings = {
        theme = "magos";
      }
      // cfg.settings;
    in
    {
      options.magos.strata-files = {
        enable = mkEnableOption "Strata, a keyboard-first file manager";

        package = mkOption {
          type = types.package;
          default = inputs.strata-files.packages.${pkgs.stdenv.hostPlatform.system}.default;
          defaultText = lib.literalExpression "inputs.strata-files.packages.\${pkgs.stdenv.hostPlatform.system}.default";
          description = "The Strata package to install.";
        };

        settings = mkOption {
          type = tomlFormat.type;
          default = { };
          example = lib.literalExpression ''
            {
              browser_mode = "list";
              text_size = 15;
              keymap.default.rename = [ "F2" ];
            }
          '';
          description = ''
            Contents of Strata's `settings.toml` (~/.config/strata/settings.toml),
            a flat TOML table. The full key set and defaults are in upstream's
            `crates/strata-desktop/src/settings.rs` (`Preferences` / `defaults`);
            keymap overrides go under `keymap.default` / `keymap.tenxer`, each
            entry a list of accelerator strings.
          '';
        };

        defaultForDirectories = mkEnableOption "Strata as the default handler for inode/directory";
      };

      config = mkIf cfg.enable {
        home.packages = [ cfg.package ];

        xdg.configFile = {
          "strata/settings.toml".source = tomlFormat.generate "strata-settings.toml" settings;
          "strata/themes/magos.toml".source = theme;
        };

        xdg.mimeApps.defaultApplications = mkIf cfg.defaultForDirectories {
          "inode/directory" = "io.github.lgse.Strata.desktop";
        };
      };
    };

  # `nix build .#strata-files` -- upstream has no darwin build, and flake-parts
  # evaluates `packages` for aarch64-darwin too, so gate on Linux (as foot.nix).
  perSystem =
    {
      pkgs,
      lib,
      ...
    }:
    {
      packages = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        strata-files = inputs.strata-files.packages.${pkgs.stdenv.hostPlatform.system}.default;
      };
    };
}
