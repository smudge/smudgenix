# NAPS2 (scan, import, edit, OCR and save documents), with smudgenix's
# defaults for its settings.
#
# The settings go in NAPS2's app-wide appsettings.xml, as defaults: what's
# changed in NAPS2's own Settings (saved to ~/.config/naps2/config.xml) still
# wins. Element names are those of config.xml (NAPS2's CommonConfig), nested
# as attribute sets, e.g. `PdfSettings.DefaultFileName`.
#
# NAPS2 reads appsettings.xml from next to its executable, a single-file .NET
# bundle that finds its folder from its own (resolved) path, so the settings
# go in a copy of that folder rather than a symlink. (Overriding the package
# instead would rebuild NAPS2 from source.)
{ config, lib, pkgs, ... }:

let
  cfg = config.smudgenix.naps2;
  json = pkgs.formats.json { };

  escape = lib.escapeXML;
  toXml = indent: attrs: lib.concatStrings (lib.mapAttrsToList (name: value:
    if lib.isAttrs value then
      "${indent}<${name}>\n${toXml "${indent}  " value}${indent}</${name}>\n"
    else
      "${indent}<${name}>${escape (
        if lib.isBool value then lib.boolToString value else toString value
      )}</${name}>\n"
  ) attrs);

  appSettings = pkgs.writeText "naps2-appsettings.xml" ''
    <?xml version="1.0" encoding="utf-8"?>
    <!-- smudgenix.naps2.settings: defaults, under the user's own settings. -->
    <AppConfig>
      <Version>3</Version>
    ${toXml "  " cfg.settings}</AppConfig>
  '';

  naps2 = pkgs.runCommand "naps2-${pkgs.naps2.version}" {
    inherit (pkgs.naps2) meta;
  } ''
    mkdir -p $out/lib $out/bin
    ln -s ${pkgs.naps2}/share $out/share
    cp -r ${pkgs.naps2}/lib/naps2 $out/lib/naps2
    chmod u+w $out/lib/naps2
    rm -f $out/lib/naps2/appsettings.xml
    cp ${appSettings} $out/lib/naps2/appsettings.xml
    sed 's|${pkgs.naps2}/lib/naps2/|'"$out"'/lib/naps2/|g' ${pkgs.naps2}/bin/naps2 > $out/bin/naps2
    chmod +x $out/bin/naps2
    grep -q "$out/lib/naps2/naps2" $out/bin/naps2
  '';
in
{
  options.smudgenix.naps2 = {
    enable = lib.mkEnableOption "NAPS2, for scanning, importing, editing and OCR'ing documents";
    settings = lib.mkOption {
      type = json.type;
      default = { };
      example = { OcrMode = "Fast"; PdfSettings.Compat = "PdfA2B"; };
      description = ''
        NAPS2's default settings (appsettings.xml), by config.xml's element
        names. The user's own settings, from NAPS2's Settings, take precedence.
      '';
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = naps2;
      description = "NAPS2, with `settings` in its appsettings.xml.";
    };
  };

  config = lib.mkIf cfg.enable {
    smudgenix.naps2.settings = lib.mapAttrsRecursive (_: lib.mkDefault) {
      # Pages stay (across restarts) until they're deleted: not when saved.
      KeepSession = true;
      DeleteAfterSaving = false;

      # Saved PDFs are searchable, by Tesseract's slower, more accurate
      # English model. (NAPS2 downloads it on first use.)
      EnableOcr = true;
      OcrLanguageCode = "eng";
      OcrMode = "Best";

      # Saved files are named by when they're saved, e.g.
      # 2026-12-06-14_30_05.pdf.
      PdfSettings.DefaultFileName = "$(YYYY)-$(MM)-$(DD)-$(hh)_$(mm)_$(ss)";
      ImageSettings.DefaultFileName = "$(YYYY)-$(MM)-$(DD)-$(hh)_$(mm)_$(ss)";
    };

    environment.systemPackages = [ cfg.package ];
  };
}
