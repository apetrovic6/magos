# The macOS counterpart of the niri desktop (desktop.nix, niri.nix): AeroSpace
# tiles windows, SketchyBar is the bar, JankyBorders draws the focus ring. All
# three are plain nix-darwin services and need no SIP changes.
#
#   imports = [ inputs.magos.darwinModules.desktop ];
#   magos.darwinDesktop.enable = true;
#
# Keys follow niri's, with Option as Mod (Cmd stays macOS's):
#   Mod+h/j/k/l            focus          Mod+Shift+h/j/k/l    move
#   Mod+1..9               workspace      Mod+Shift+1..9       move window there
#   Mod+Return terminal    Mod+B browser  Mod+W close          Mod+F fullscreen
#   Mod+T float/tile       Mod+R resize mode (h/j/k/l, Esc)    Mod+Tab last workspace
#   Mod+Comma / Mod+Period join with the window left / right (niri's consume/expel)
#   Mod+Slash              tiles <-> accordion
#
# windowManager = "spaceman" swaps AeroSpace for Spaceman (anoma.ly/spaceman), a
# preview-stage tiler installed as a Homebrew cask (the host needs nix-homebrew).
# Its keys are fixed but for the Mod key, which its config.toml (written here on
# every deploy) takes from `modifier`; they are mostly the same as above (Mod+/
# flips the split, Mod+Shift+F is fullscreen, Mod+Shift+Space float/tile, `-`/`=`
# resize). skhd adds Mod+Return, Mod+B and Mod+W, which Spaceman has none of. A
# login agent starts it; it needs Accessibility, granted by hand once. Gaps are
# shared (`gap`). Spaceman has no workspace-change hook, so SketchyBar polls
# `spaceman ctl status` for its workspace items, and skhd does Mod+1..9 and
# Mod+Tab through `spaceman ctl` so the bar repaints at once.
{ self, ... }:
{
  flake.darwinModules.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.magos.darwinDesktop;
      c = cfg.colors;
      # SketchyBar and JankyBorders take 0xAARRGGBB.
      argb = alpha: hex: "0x${alpha}${hex}";
      aerospace = lib.getExe' config.services.aerospace.package "aerospace";
      sketchybar = lib.getExe' config.services.sketchybar.package "sketchybar";
      mod = cfg.modifier;
      workspaces = map toString (lib.range 1 9);
      isAerospace = cfg.windowManager == "aerospace";
      isSpaceman = cfg.windowManager == "spaceman";

      # Both tilers' gaps. The top one makes room for the bar, measured from
      # the top of the area windows may use. On the notched display that area
      # starts below the menu bar strip, even with the menu bar hidden.
      # barYOffset lifts the bar into the strip, so only the part hanging below
      # it needs room: notchBarHeight + barYOffset (37 - 32 = 5), plus the gap.
      gap = cfg.gap;
      topGap = lib.max 0 (cfg.notchBarHeight + cfg.barYOffset) + gap;

      # Spaceman's own config file. Its onboarding writes one with Ctrl+Option
      # as the modifier; this replaces it on every deploy (a copy, not a store
      # symlink: Spaceman's settings may write it, and changes there last only
      # until the next deploy). It reloads the file when it changes. The keys
      # were checked with `spaceman config-check` (0.3.11); [settings.gaps] is
      # not in its docs, only in that check's list of valid keys.
      spacemanConfig = pkgs.writeText "spaceman-config.toml" (
        ''
          # Written by magos (darwin-desktop.nix) on every deploy: change
          # magos.darwinDesktop there, not here.
          version = 1

          [shortcuts]
          modifier = "${mod}"

          [settings.gaps]
          inner = ${toString gap}
          outer = ${toString gap}
          top = ${toString topGap}
        ''
        + lib.optionalString (spacemanBindings != { }) ''

          [shortcuts.bindings]
          ${lib.concatStringsSep "\n" (
            lib.mapAttrsToList (
              chord: command: "${builtins.toJSON chord} = ${builtins.toJSON command}"
            ) spacemanBindings
          )}
        ''
      );
      # skhd switches workspaces (below), so the bar repaints the moment the
      # switch is done instead of at its next poll; Spaceman lets go of those
      # chords ("none" unbinds one; checked on 0.3.11). Its other switches
      # (Mod+0, next/prev, trackpad swipes) still show within the poll.
      switchKeys = lib.listToAttrs (map (n: lib.nameValuePair n "switch ${n}") workspaces) // {
        tab = "back-and-forth";
      };
      spacemanBindings =
        lib.mapAttrs' (key: _: lib.nameValuePair "${mod}+${key}" "none") switchKeys // cfg.spacemanBindings;
      spacemanUser = config.system.primaryUser;
      spacemanDir = "/Users/${spacemanUser}/Library/Application Support/Spaceman";

      # Highlights the focused workspace. FOCUSED comes from AeroSpace's
      # exec-on-workspace-change trigger; at bar start it is empty, so ask.
      workspacePlugin = pkgs.writeShellScript "sketchybar-aerospace" ''
        focused="''${FOCUSED:-$(${aerospace} list-workspaces --focused)}"
        if [ "$1" = "$focused" ]; then
          ${sketchybar} --set "$NAME" background.drawing=on label.color=${argb "ff" c.base00}
        else
          ${sketchybar} --set "$NAME" background.drawing=off label.color=${argb "ff" c.base05}
        fi
      '';
      # Spaceman has no workspace-change hook, so one hidden item asks it every
      # second and on every app switch (a workspace switch usually changes the
      # front app), and repaints all the workspace items in one call.
      # `ctl status` lists the active workspace of each display (~50 ms).
      spaceman = "/Applications/Spaceman.app/Contents/MacOS/spaceman";
      spacemanWorkspacePlugin = pkgs.writeShellScript "sketchybar-spaceman" ''
        active="$(${spaceman} ctl status 2>/dev/null | ${lib.getExe pkgs.jq} -r '.active_workspaces[]?')" || exit 0
        [ -n "$active" ] || exit 0
        args=()
        for ws in ${lib.concatStringsSep " " workspaces}; do
          if printf '%s\n' "$active" | grep -qx "$ws"; then
            args+=(--set "space.$ws" background.drawing=on label.color=${argb "ff" c.base00})
          else
            args+=(--set "space.$ws" background.drawing=off label.color=${argb "ff" c.base05})
          fi
        done
        ${sketchybar} "''${args[@]}"
      '';
      frontAppPlugin = pkgs.writeShellScript "sketchybar-front-app" ''
        [ "$SENDER" = front_app_switched ] && ${sketchybar} --set "$NAME" label="$INFO"
      '';
      clockPlugin = pkgs.writeShellScript "sketchybar-clock" ''
        ${sketchybar} --set "$NAME" label="$(date '+%a %d %b  %H:%M')"
      '';
      batteryPlugin = pkgs.writeShellScript "sketchybar-battery" ''
        info="$(pmset -g batt)"
        pct="$(printf '%s' "$info" | grep -Eo '[0-9]+%' | head -1)"
        [ -n "$pct" ] || exit 0
        case "$info" in *"AC Power"*) icon="󰂄" ;; *) icon="󰁹" ;; esac
        ${sketchybar} --set "$NAME" icon="$icon" label="$pct"
      '';
    in
    {
      options.magos.darwinDesktop = {
        enable = lib.mkEnableOption "the tiling desktop: AeroSpace, SketchyBar and JankyBorders";
        windowManager = lib.mkOption {
          type = lib.types.enum [
            "aerospace"
            "spaceman"
          ];
          default = "aerospace";
          description = ''
            The tiler. AeroSpace (nix-darwin service, configured here) or
            Spaceman (Homebrew cask `anomaly-spaceman`, its own defaults but the
            modifier; the host must have nix-homebrew, homebrew.enable and
            system.primaryUser, whose config.toml this writes).
          '';
        };
        modifier = lib.mkOption {
          type = lib.types.enum [
            "alt"
            "cmd"
            "ctrl"
          ];
          default = "alt";
          description = "The tiler's Mod key, AeroSpace's or Spaceman's. Option by default: Cmd is macOS's own.";
        };
        spacemanBindings = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          example = {
            "alt+2" = "switch 2";
          };
          description = ''
            Extra Spaceman shortcuts, chord to command (`[shortcuts.bindings]`
            in its config.toml; `spaceman config-check` lists the commands).
            Spaceman skips a built-in shortcut whose chord the current keyboard
            layout types a character with (Option+2 is `@` on some layouts);
            binding the chord here takes it anyway. Mod+1..9 and Mod+Tab are
            skhd's (they switch, then repaint the bar) and set to "none" here;
            binding one of them again gives it back to Spaceman, and skhd's
            binding then fires too.
          '';
        };
        gap = lib.mkOption {
          # Spaceman takes 0 to 48 px.
          type = lib.types.ints.between 0 48;
          default = 10;
          description = ''
            Gap between windows and at the screen edges, for either tiler. The
            top edge adds the part of the bar below the menu bar strip.
          '';
        };
        terminal = lib.mkOption {
          type = lib.types.str;
          default = "Ghostty";
          description = "App opened by Mod+Return (`open -na <app>`).";
        };
        browser = lib.mkOption {
          type = lib.types.str;
          default = "LibreWolf";
          description = "App opened by Mod+B.";
        };
        colors = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = self.lib.colors.everforest-dark-soft;
          description = "A base16 scheme (base00..base0F, no #), as in magos's lib.colors.";
        };
        font = lib.mkOption {
          type = lib.types.str;
          default = "JetBrainsMono Nerd Font";
          description = "Bar font family; it must be installed (fonts.packages).";
        };
        barHeight = lib.mkOption {
          type = lib.types.int;
          default = 32;
          description = "Bar height on displays without a notch.";
        };
        barYOffset = lib.mkOption {
          type = lib.types.int;
          default = -32;
          description = ''
            SketchyBar's y_offset. -32 puts the bar into the top strip on genetor's
            notched display (measured there, 2026-12-20): with the menu bar hidden,
            SketchyBar otherwise draws it one strip lower. Unverified on an external
            display; set it per machine if the bar lands wrong there.
          '';
        };
        notchBarHeight = lib.mkOption {
          type = lib.types.int;
          default = 37;
          description = ''
            Bar height on a notched built-in display: the menu bar strip the notch
            sits in (37 pt on the 14" and 16" MacBook Pros). The bar fills that
            strip like the native menu bar, with its items left and right of the
            notch (SketchyBar's notch_width, 200 pt by default).
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        services.aerospace = lib.mkIf isAerospace {
          enable = true;
          settings = {
            default-root-container-layout = "tiles";
            default-root-container-orientation = "auto";
            enable-normalization-flatten-containers = true;
            enable-normalization-opposite-orientation-for-nested-containers = true;
            accordion-padding = 30;
            gaps = {
              inner.horizontal = gap;
              inner.vertical = gap;
              outer.left = gap;
              outer.right = gap;
              outer.bottom = gap;
              outer.top = topGap;
            };
            exec-on-workspace-change = [
              "/bin/bash"
              "-c"
              "${sketchybar} --trigger aerospace_workspace_change FOCUSED=$AEROSPACE_FOCUSED_WORKSPACE"
            ];
            mode.main.binding = {
              "${mod}-h" = "focus left";
              "${mod}-j" = "focus down";
              "${mod}-k" = "focus up";
              "${mod}-l" = "focus right";
              "${mod}-shift-h" = "move left";
              "${mod}-shift-j" = "move down";
              "${mod}-shift-k" = "move up";
              "${mod}-shift-l" = "move right";
              "${mod}-comma" = "join-with left";
              "${mod}-period" = "join-with right";
              "${mod}-slash" = "layout tiles accordion";
              "${mod}-f" = "fullscreen";
              "${mod}-t" = "layout floating tiling";
              "${mod}-w" = "close";
              "${mod}-tab" = "workspace-back-and-forth";
              "${mod}-r" = "mode resize";
              "${mod}-enter" = "exec-and-forget open -na ${lib.escapeShellArg cfg.terminal}";
              "${mod}-b" = "exec-and-forget open -a ${lib.escapeShellArg cfg.browser}";
            }
            // lib.listToAttrs (
              lib.concatMap (n: [
                (lib.nameValuePair "${mod}-${n}" "workspace ${n}")
                (lib.nameValuePair "${mod}-shift-${n}" "move-node-to-workspace ${n}")
              ]) workspaces
            );
            mode.resize.binding = {
              h = "resize width -50";
              j = "resize height +50";
              k = "resize height -50";
              l = "resize width +50";
              esc = "mode main";
              enter = "mode main";
            };
          };
        };

        services.sketchybar = {
          enable = true;
          extraPackages = lib.optional isAerospace config.services.aerospace.package;
          config = ''
            # Flush with the top edge, like the native menu bar, so on a notched
            # display the notch sits in the bar's empty middle instead of over a
            # floating bar; items stay left and right of it.
            sketchybar --bar position=top height=${toString cfg.barHeight} \
              notch_display_height=${toString cfg.notchBarHeight} margin=0 \
              y_offset=${toString cfg.barYOffset} \
              corner_radius=0 color=${argb "e6" c.base00} border_width=0 shadow=off

            sketchybar --default \
              icon.font="${cfg.font}:Bold:14.0" label.font="${cfg.font}:Bold:13.0" \
              icon.color=${argb "ff" c.base05} label.color=${argb "ff" c.base05} \
              padding_left=4 padding_right=4 label.padding_left=4 label.padding_right=4 \
              icon.padding_left=4 icon.padding_right=4

            ${lib.optionalString isAerospace ''
              sketchybar --add event aerospace_workspace_change
              for ws in ${lib.concatStringsSep " " workspaces}; do
                sketchybar --add item "space.$ws" left \
                  --subscribe "space.$ws" aerospace_workspace_change \
                  --set "space.$ws" label="$ws" icon.drawing=off \
                    background.color=${argb "ff" c.base0D} background.corner_radius=6 \
                    background.height=22 background.drawing=off \
                    click_script="${aerospace} workspace $ws" \
                    script="${workspacePlugin} $ws"
              done
            ''}${lib.optionalString isSpaceman ''
              for ws in ${lib.concatStringsSep " " workspaces}; do
                sketchybar --add item "space.$ws" left \
                  --set "space.$ws" label="$ws" icon.drawing=off \
                    background.color=${argb "ff" c.base0D} background.corner_radius=6 \
                    background.height=22 background.drawing=off \
                    click_script="${spaceman} ctl switch $ws"
              done
              sketchybar --add event spaceman_workspace_change
              sketchybar --add item spaceman_poll left \
                --subscribe spaceman_poll front_app_switched spaceman_workspace_change \
                --set spaceman_poll drawing=off update_freq=1 script="${spacemanWorkspacePlugin}"
            ''}
            sketchybar --add item front_app left \
              --subscribe front_app front_app_switched \
              --set front_app icon.drawing=off label.color=${argb "ff" c.base0B} label.max_chars=32 \
                script="${frontAppPlugin}"

            sketchybar --add item clock right \
              --set clock icon.drawing=off update_freq=15 script="${clockPlugin}" \
              --add item battery right \
              --subscribe battery system_woke power_source_change \
              --set battery update_freq=120 icon.color=${argb "ff" c.base0A} script="${batteryPlugin}"

            sketchybar --update
          '';
        };

        homebrew.casks = lib.mkIf isSpaceman [ "anomaly-spaceman" ];

        # The cask installs the app; nothing else starts it. `open -g` is a
        # no-op when it already runs, and keeps it in the background.
        launchd.user.agents.spaceman = lib.mkIf isSpaceman {
          serviceConfig = {
            ProgramArguments = [
              "/usr/bin/open"
              "-g"
              "-a"
              "/Applications/Spaceman.app"
            ];
            RunAtLoad = true;
            LimitLoadToSessionType = "Aqua";
          };
        };

        system.activationScripts.postActivation.text = lib.mkIf isSpaceman (
          lib.mkAfter ''
            echo "writing Spaceman's config.toml..." >&2
            install -d -m 700 -o ${spacemanUser} -g staff ${lib.escapeShellArg spacemanDir}
            if ! cmp -s ${spacemanConfig} ${lib.escapeShellArg "${spacemanDir}/config.toml"}; then
              install -m 600 -o ${spacemanUser} -g staff ${spacemanConfig} \
                ${lib.escapeShellArg "${spacemanDir}/config.toml"}
            fi
          ''
        );

        # Spaceman binds no app launchers and no close; these mirror AeroSpace's.
        services.skhd = lib.mkIf isSpaceman {
          enable = true;
          skhdConfig = ''
            ${mod} - return : open -na ${lib.escapeShellArg cfg.terminal}
            ${mod} - b : open -a ${lib.escapeShellArg cfg.browser}
            ${mod} - w : osascript -e 'tell application "System Events" to keystroke "w" using command down'
            ${lib.concatStringsSep "\n" (
              lib.mapAttrsToList (
                key: command:
                "${mod} - ${key} : ${spaceman} ctl ${command}; ${sketchybar} --trigger spaceman_workspace_change"
              ) switchKeys
            )}
          '';
        };

        services.jankyborders = {
          enable = true;
          width = 5.0;
          hidpi = true;
          active_color = argb "ff" c.base0D;
          inactive_color = argb "ff" c.base02;
        };

        system.defaults = {
          # SketchyBar replaces the menu bar.
          NSGlobalDomain._HIHideMenuBar = lib.mkDefault true;
          # AeroSpace's advice: one Space set across displays, and Mission
          # Control grouped by app, or its windows end up in the wrong place.
          spaces.spans-displays = lib.mkDefault true;
          dock.expose-group-apps = lib.mkDefault true;
        };
      };
    };
}
