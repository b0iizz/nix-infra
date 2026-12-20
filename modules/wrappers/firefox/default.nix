# Firefox and LibreWolf, wrapped (modules/wrappers/modules.nix): nixpkgs' own
# `wrapFirefox` package, with policies, autoconfig prefs and extensions from
# these options, which `browser` below hands to it as an `override`.
#
#   policies              enterprise policies (policies.json), merged over the
#                         ones the browser ships with
#   extraPrefs            autoconfig (mozilla.cfg) appended to the browser's own
#   extensions            `fetchFirefoxAddon` packages installed declaratively,
#                         or null for none (and manual installs stay allowed).
#                         Only for LibreWolf: Firefox enforces addon signatures
#                         and refuses them. A list, even an empty one, also
#                         blocks manual installs.
#   nativeMessagingHosts  programs the extensions talk to
#
# `package` is `pkgs.librewolf` or `pkgs.firefox`. It has to be the *wrapped*
# package: `pkgs.librewolf` hands the unwrapped one's librewolf.cfg and
# policies.json to `wrapFirefox` (`extraPrefsFiles`, `extraPoliciesFiles`),
# and calling `wrapFirefox librewolf-unwrapped` yourself drops both. Without
# them LibreWolf 157 cannot even initialise its search service ("Failed to get
# engine data from Remote Settings"): its Remote Settings allow-list is a pref
# in librewolf.cfg.
#
# The result of `wrapFirefox` is a finished wrapper already; ours adds a
# second, empty shell layer around its binary, which costs nothing.
#
# The roles `librewolf` and `firefox` install the wrappers through `.install`
# and fill them from the host's `browser.*` (browser-extensions below).
# `programs.firefox` calls `.override` on its package, which reaches the
# browser (`overrides`), and its /etc/firefox/policies file shadows the
# wrapper's own policies on Firefox, which the `firefox` role takes care of.
{
  self,
  lib,
  inputs,
  ...
}:
let
  # what both browsers share
  browser =
    {
      config,
      lib,
      wlib,
      ...
    }:
    let
      t = config.theme;
      dark = t.polarity == "dark";
      # Fonts and color scheme from `theme`, before `extraPrefs`.
      themePrefs = ''
        defaultPref("font.name.monospace.x-western", ${builtins.toJSON t.fonts.monospace});
        defaultPref("font.name.sans-serif.x-western", ${builtins.toJSON t.fonts.sansSerif});
        defaultPref("font.name.serif.x-western", ${builtins.toJSON t.fonts.serif});
        defaultPref("browser.theme.toolbar-theme", ${if dark then "0" else "1"});
        defaultPref("browser.theme.content-theme", ${if dark then "0" else "1"});
        defaultPref("layout.css.prefers-color-scheme.content-override", ${if dark then "0" else "1"});
      '';
    in
    {
      imports = [
        wlib.modules.default
        self.modules.wrapper.default
        personal
      ];

      options = {
        policies = lib.mkOption {
          type = lib.types.attrsOf lib.types.anything;
          default = { };
        };
        extraPrefs = lib.mkOption {
          type = lib.types.lines;
          default = "";
        };
        extensions = lib.mkOption {
          type = lib.types.nullOr (lib.types.listOf lib.types.package);
          default = null;
        };
        nativeMessagingHosts = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          default = [ ];
        };
      };

      config.overrides = [
        {
          type = "override";
          data = {
            extraPolicies = config.policies;
            extraPrefs = themePrefs + config.extraPrefs;
          }
          // lib.optionalAttrs (config.extensions != null) { nixExtensions = config.extensions; }
          // lib.optionalAttrs (config.nativeMessagingHosts != [ ]) {
            inherit (config) nativeMessagingHosts;
          };
        }
      ];
    };

  personal =
    { config, ... }:
    let
      c = config.theme.colors;
      # DuckDuckGo's own theme parameters, filled from `theme`
      ddgUrl = "https://duckduckgo.com/?kaj=m&kbg=-1&kbe=0&kbi=1&kbj=1&kp=-2&kav=1&k1=-1&kt=${lib.escapeURL config.theme.fonts.monospace}&kae=d&k7=${c.base00}&kj=${c.base01}&k9=${c.base05}&kaa=${c.base04}&k8=${c.base05}&kx=${c.base05}&k21=${c.base01}&q={searchTerms}";
    in
    {
      config = {
        policies = {
          DisableAppUpdate = true;
          ExtensionUpdate = true;

          # Passwords live in Bitwarden
          AutofillAddressEnabled = false;
          AutofillCreditCardEnabled = false;
          OfferToSaveLogins = false;
          PasswordManagerEnabled = false;
          DisableMasterPasswordCreation = true;

          DefaultDownloadDirectory = "\${home}/Downloads";
          DownloadDirectory = "\${home}/Downloads";
          PromptForDownloadLocation = false;

          NoDefaultBookmarks = true;
          DisplayBookmarksToolbar = "never";
          DisplayMenuBar = "never";
          ShowHomeButton = false;

          EncryptedMediaExtensions = {
            Enabled = true;
            Locked = true;
          };
          PictureInPicture = {
            Enabled = false;
            Locked = true;
          };

          DNSOverHTTPS = {
            Enabled = true;
            ProviderURL = "https://doh.ffmuc.net/dns-query";
            Locked = true;
            Fallback = true;
          };
          NetworkPrediction = false;
          HttpsOnlyMode = "force_enabled";
          Certificates.ImportEnterpriseRoots = true;

          SearchBar = "unified";
          SearchSuggestEnabled = true;
          SearchEngines = {
            Default = "DuckDuckGo (custom)";
            Add = [
              {
                Name = "DuckDuckGo (custom)";
                URLTemplate = ddgUrl;
                SuggestURLTemplate = "https://duckduckgo.com/ac/?q={searchTerms}&type=list";
                Method = "GET";
                Alias = "ddgc";
              }
              {
                Name = "Noogle Dev";
                URLTemplate = "https://noogle.dev/q?term={searchTerms}";
                Method = "GET";
                Alias = "noo";
              }
              {
                Name = "Nixpkgs Search";
                URLTemplate = "https://search.nixos.org/packages?channel=unstable&query={searchTerms}";
                Method = "GET";
                Alias = "pkgs";
              }
              {
                Name = "Nixos Options Search";
                URLTemplate = "https://search.nixos.org/options?channel=unstable&query={searchTerms}";
                Method = "GET";
                Alias = "options";
              }
            ];
            # The stock engines of Firefox and LibreWolf; a name that does not
            # exist (any more) is ignored, so this only ever needs to grow.
            Remove = [
              "Google"
              "DuckDuckGo"
              "DuckDuckGo No-AI"
              "Bing"
              "Perplexity"
              "Ecosia"
              "Mojeek"
              "Startpage"
              "Wikipedia (en)"
            ];
            PreventInstalls = true;
          };

          OverrideFirstRunPage = "";
          OverridePostUpdatePage = "";
          FirefoxHome = {
            Search = true;
            TopSites = false;
            SponsoredTopSites = false;
            Highlights = false;
            Stories = false;
            SponsoredStories = false;
            Locked = true;
          };
          Homepage = {
            URL = "about:blank";
            StartPage = "none";
            Locked = true;
          };

          RequestedLocales = [
            "de"
            "en-US"
          ];

          SanitizeOnShutdown = {
            Cache = true;
            Cookies = true;
            FormData = true;
            Locked = true;
          };

          UserMessaging = {
            ExtensionRecommendations = false;
            FeatureRecommendations = false;
            UrlbarInterventions = false;
            SkipOnboarding = true;
            MoreFromMozilla = false;
            FirefoxLabs = false;
            Locked = true;
          };
          FirefoxSuggest = {
            WebSuggestions = false;
            SponsoredSuggestions = false;
            ImproveSuggest = false;
            Locked = true;
          };

          DisableFeedbackCommands = true;
          DisableTelemetry = true;
          DisableFirefoxStudies = true;
          DontCheckDefaultBrowser = true;
          SkipTermsOfUse = true;
          DisableFirefoxAccounts = true;
          DisableFormHistory = true;
          DisableProfileImport = true;
          DisableProfileRefresh = true;
          DisableSetDesktopBackground = true;

          EnableTrackingProtection = {
            Value = true;
            Locked = true;
            Cryptomining = true;
            Fingerprinting = true;
            EmailTracking = true;
            SuspectedFingerprinting = true;
          };
          Cookies = {
            Behavior = "reject-tracker";
            BehaviorPrivateBrowsing = "reject";
            Locked = true;
          };

          InstallAddonsPermission.Default = false;
        };

        extraPrefs = ''
          // Show more ssl cert infos
          lockPref("security.identityblock.show_extended_validation", true);

          // LibreWolf's mozilla.cfg turns captive portal detection off, so a
          // network with a web login never gets its login bar. Back on, with
          // our own check on phoebe (modules/hosts/phoebe: one plain HTTP request when the
          // network changes, none to Mozilla). This file is read after mozilla.cfg.
          pref("network.captive-portal-service.enabled", true);
          pref("captivedetect.canonicalURL", "http://wg.greb.es/success.txt");
          pref("captivedetect.canonicalContent", "success\n");
        '';
      };
    };

  # What the host's `browser.*` (browser-extensions below) asks of a browser
  # wrapper, as a wrapper module for `wrappers.<browser>` in NixOS.
  fromHost =
    host:
    { config, ... }:
    {
      # wrapFirefox merges `policies` over its own policies with `//`, so
      # this key replaces its ExtensionSettings: with declarative extensions
      # (LibreWolf) the "block the rest" entry is repeated here.
      policies = lib.mkIf (host.browser.extensions != { }) {
        ExtensionSettings =
          lib.optionalAttrs (config.extensions != null) {
            "*" = {
              blocked_install_message = "You can't have manual extension mixed with nix extensions";
              installation_mode = "blocked";
            };
          }
          // lib.mapAttrs (_: slug: {
            installation_mode = "force_installed";
            install_url =
              if lib.hasPrefix "https://" slug then
                slug
              else
                "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
          }) host.browser.extensions;
      };
      # a native host may come without an extension of its own
      inherit (host.browser) nativeMessagingHosts;
    };
in
{
  flake.wrappers.librewolf =
    { pkgs, ... }:
    {
      imports = [ browser ];
      package = lib.mkDefault pkgs.librewolf;
      # Declarative extensions: other modules add theirs with
      #   extensions = [ (pkgs.fetchFirefoxAddon { ... }) ];
      # uBlock Origin needs no entry: LibreWolf's policies.json installs it.
      extensions = [ ];
      # LibreWolf's resistFingerprinting makes every page see a light color
      # scheme. The same protections through fingerprintingProtection, all but
      # that one, so pages follow `theme.polarity` (content-theme above).
      extraPrefs = ''
        defaultPref("privacy.resistFingerprinting", false);
        defaultPref("privacy.fingerprintingProtection", true);
        defaultPref("privacy.fingerprintingProtection.overrides", "+AllTargets,-CSSPrefersColorScheme");
      '';
      # the profile is in ~/.config/librewolf (XDG), ~/.librewolf stays empty
      persist.directories = [ ".config/librewolf" ];
    };

  flake.wrappers.firefox =
    { pkgs, ... }:
    {
      imports = [ browser ];
      package = lib.mkDefault pkgs.firefox;
      persist.directories = [ ".mozilla" ];
    };

  perSystem =
    { config, pkgs, ... }:
    {
      # the password manager roles reach the policies of both browsers and the
      # native host of the LibreWolf wrapper, and the compositors start that
      # wrapper, not the plain package
      checks.browser-extensions =
        let
          eval =
            modules:
            (inputs.nixpkgs.lib.nixosSystem {
              modules = [
                {
                  nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
                  fileSystems."/" = {
                    device = "none";
                    fsType = "tmpfs";
                  };
                  boot.loader.grub.enable = false;
                  system.stateVersion = "26.05";
                }
              ]
              ++ modules;
            }).config;
          c = eval (
            map (r: self.modules.nixos.${r}) [
              "bitwarden"
              "keepassxc"
              "librewolf"
              "firefox"
              "desktop"
            ]
          );
          wrapper = c.wrappers.librewolf;
          # a role that brings a native host but no extension
          hostOnly =
            (eval [
              self.modules.nixos.librewolf
              { browser.nativeMessagingHosts = [ pkgs.hello ]; }
            ]).wrappers.librewolf;
          ids = lib.attrNames c.programs.firefox.policies.ExtensionSettings;
          failed = lib.runTests {
            testFirefox = {
              expr = ids;
              expected = [
                "keepassxc-browser@keepassxc.org"
                "{446900e4-71c2-419f-a6a7-df9c091e268b}"
              ];
            };
            testLibrewolf = {
              expr = lib.attrNames wrapper.policies.ExtensionSettings;
              expected = [ "*" ] ++ ids;
            };
            testNativeHost = {
              expr = map (h: h.pname) wrapper.nativeMessagingHosts;
              expected = [ "keepassxc" ];
            };
            testNativeHostOnly = {
              expr = map (h: h.pname) hostOnly.nativeMessagingHosts;
              expected = [ "hello" ];
            };
            testInstalled = {
              expr = lib.elem wrapper.wrapper c.environment.systemPackages;
              expected = true;
            };
          };
        in
        pkgs.runCommand "check-browser-extensions" { nativeBuildInputs = [ pkgs.jq ]; } (
          if failed == [ ] then
            # wrapFirefox merges the policies with `//`: what it built must
            # still block manual installs and keep uBlock Origin
            ''
              policies=${wrapper.package}/lib/librewolf/distribution/policies.json
              jq -e '.policies.ExtensionSettings
                | .["*"].installation_mode == "blocked"
                  and has("uBlock0@raymondhill.net")
                  and has("keepassxc-browser@keepassxc.org")' $policies
              grep -q keepassxc ${wrapper.package}/bin/librewolf
              f=${c.programs.niri.package.configuration.constructFiles.generatedConfig.outPath}
              grep -q librewolf $f
              if grep -q ${config.packages.librewolf} $f; then echo "$f starts the plain librewolf" >&2; exit 1; fi
              touch $out
            ''
          else
            "echo ${lib.escapeShellArg (lib.generators.toPretty { } failed)} >&2; exit 1"
        );
    };

  # What the roles of one host ask of its browsers, so a password manager role
  # needs no knowledge of which browsers the host has. The `librewolf` and
  # `firefox` roles apply it to their wrapper (`fromHost`):
  #
  #   browser.extensions.<id> = "<slug>";   force-installed from addons.mozilla.org,
  #                                         or from the URL when it starts with https://
  #   browser.nativeMessagingHosts = [ pkg ];   programs the extensions talk to
  #
  # ponytail: the add-ons are fetched by the browser from AMO, signed, but not
  # pinned by hash like the wrapper's `extensions`; Firefox refuses those.
  flake.modules.nixos.browser-extensions = {
    key = "modules/wrappers/firefox/default.nix#browser-extensions";

    options.browser = {
      extensions = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        example."uBlock0@raymondhill.net" = "ublock-origin";
      };
      nativeMessagingHosts = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ ];
      };
    };
  };

  # Opt-in per host (`roles = [ "librewolf" ]`), not part of `base`.
  flake.modules.nixos.librewolf =
    { config, ... }:
    {
      imports = [
        self.modules.nixos.browser-extensions
        self.wrappers.librewolf.install
      ];
      wrappers.librewolf = {
        imports = [ (fromHost config) ];
        enable = true;
      };
    };

  # Firefox reads /etc/firefox/policies/policies.json *instead of* the one next
  # to the binary whenever it exists, and `programs.firefox` always writes it.
  # So the wrapper's policies are handed to that module, which makes the file
  # the system reads the complete one (LibreWolf has no such system file).
  # `programs.firefox` installs the wrapper, so `wrappers.firefox.enable` stays off.
  flake.modules.nixos.firefox =
    { config, lib, ... }:
    {
      imports = [
        self.modules.nixos.browser-extensions
        self.wrappers.firefox.install
      ];
      wrappers.firefox.imports = [ (fromHost config) ];

      programs.firefox = {
        enable = true;
        package = lib.mkDefault config.wrappers.firefox.wrapper;
        inherit (config.wrappers.firefox) policies;
      };
    };
}
