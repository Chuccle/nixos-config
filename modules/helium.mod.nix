{ inputs, lib, ... }:
let
  inherit (lib.attrsets) attrNames attrValues;
  inherit (lib.lists) filter singleton subtractLists;
  inherit (lib.strings) hasInfix;
  inherit (lib.trivial) importJSON;

  extensions = {
    bitwarden = "nngceckbapebfimnlniiiahkandclblb";
    old-reddit-redirect = "dneaehbmnbhcippjikoajpoabadpodje";
    refined-github = "hlepfoohegkhhmjieoechaddaejaokhf";
    sponsorblock = "mnjggcdmjocbbbhaepdhchncahnbgone";
    ublock-origin = "cjpalhdlnbpafiamejdnhcphjbkeiagm";
  };

  ublockFilters = [
    "ublock-filters"
    "ublock-badware"
    "ublock-privacy"
    "ublock-unbreak"
    "easylist"
    "easyprivacy"
    "urlhaus-1"
    "plowe-0"

    "https://raw.githubusercontent.com/DandelionSprout/adfilt/refs/heads/master/ClearURLs%20for%20uBo/clear_urls_uboified.txt"
    "https://raw.githubusercontent.com/yokoffing/filterlists/refs/heads/main/privacy_essentials.txt"
    "https://raw.githubusercontent.com/DandelionSprout/adfilt/refs/heads/master/LegitimateURLShortener.txt"
    "https://raw.githubusercontent.com/yokoffing/filterlists/refs/heads/main/annoyance_list.txt"
    "https://raw.githubusercontent.com/DandelionSprout/adfilt/refs/heads/master/BrowseWebsitesWithoutLoggingIn.txt"
  ];
in
{
  flake.nixosModules.helium = {
    warnings =
      ublockFilters
      |> filter (name: !hasInfix "://" name)
      |> subtractLists (attrNames (importJSON "${inputs.ublock}/assets/assets.json"))
      |> map (invalid: "helium: unknown ublock filter list: ${invalid}");

    programs.chromium = {
      enable = true;
      extensions = extensions |> attrValues |> map (id: "${id};https://services.helium.imput.net/ext");

      defaultSearchProviderEnabled = true;
      defaultSearchProviderSearchURL = "https://kagi.com/search?q={searchTerms}";
      defaultSearchProviderSuggestURL = "https://kagi.com/api/autosuggest?q={searchTerms}";

      extraOpts = {
        ExtensionInstallAllowlist = attrValues extensions;
        ExtensionInstallSources = singleton "https://services.helium.imput.net/*";

        # UBLOCK ORIGIN
        "3rdparty".extensions.${extensions.ublock-origin}.toOverwrite.filterLists = ublockFilters;

        # SEARCH
        DefaultSearchProviderName = "Kagi";
        SearchSuggestEnabled = true;
      };
    };
  };

  flake.homeModules.helium =
    { lib, pkgs, ... }:
    let
      inherit (lib.attrsets) genAttrs;
      inherit (lib.trivial) const;
    in
    {
      environment.sessionVariables.BROWSER = "helium";

      packages =
        singleton
        <| inputs.helium.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs {
          extraBwrapArgs = singleton "--ro-bind-try /etc/chromium /etc/chromium";
        };

      xdg.mime-apps.default-applications = genAttrs [
        "application/pdf"
        "application/rdf+xml"
        "application/rss+xml"
        "application/xhtml+xml"
        "application/xhtml_xml"
        "application/xml"
        "image/gif"
        "image/jpeg"
        "image/png"
        "image/webp"
        "text/html"
        "text/xml"
        "x-scheme-handler/http"
        "x-scheme-handler/https"
      ] (const "helium.desktop");
    };
}
