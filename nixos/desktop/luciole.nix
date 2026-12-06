# Luciole, Noctalia's file manager (https://github.com/noctalia-dev/luciole):
# native Wayland, with no GTK or Qt. Also the file picker (its portal), and
# what "Show in folder" opens (org.freedesktop.FileManager1).
#
# Not in nixpkgs yet, and without releases, so pinned to a commit here (bump
# `rev` and `hash` together). From its own nix/package.nix (MIT), but with
# nixpkgs' gdk-pixbuf, whose glycin is new enough now.
{
  lib,
  stdenv,
  fetchFromGitHub,
  meson,
  ninja,
  pkg-config,
  python3,
  wayland-scanner,
  wayland,
  wayland-protocols,
  libglvnd,
  libxkbcommon,
  freetype,
  fontconfig,
  cairo,
  glib,
  glib-networking,
  gsettings-desktop-schemas,
  dconf,
  dbus,
  gvfs,
  curl,
  libxml2,
  pango,
  harfbuzz,
  libpng,
  libarchive,
  xz,
  acl,
  libwebp,
  librsvg,
  gdk-pixbuf,
  libglycin,
  glycin-loaders,
  stb,
  ffmpeg,
  ffmpegthumbnailer,
  poppler-utils,
  _7zz,
  nlohmann_json,
  tomlplusplus,
  autoAddDriverRunpath,
  makeWrapper,
  adwaita-icon-theme,
  shared-mime-info,
  xdg-terminal-exec,
}:
let
  stb' = stb.overrideAttrs (_: {
    version = "unstable-2025-10-26";
    src = fetchFromGitHub {
      owner = "nothings";
      repo = "stb";
      rev = "f1c79c02822848a9bed4315b12c8c8f3761e1296";
      hash = "sha256-BlyXJtAI7WqXCTT3ylww8zoG0hBxaojJnQDvdQOXJPE=";
    };
  });
  pixbufWithGlycin = gdk-pixbuf.overrideAttrs (previous: {
    buildInputs = (previous.buildInputs or [ ]) ++ [
      libglycin
      glycin-loaders
      shared-mime-info
    ];
    preBuild = (previous.preBuild or "") + ''
      export XDG_DATA_DIRS="${glycin-loaders}/share:${shared-mime-info}/share:''${XDG_DATA_DIRS:-}"
    '';
    mesonFlags =
      builtins.filter (
        flag:
        !(lib.any (name: lib.hasPrefix "-D${name}=" flag) [
          "glycin"
          "builtin_loaders"
          "png"
          "jpeg"
          "gif"
          "tiff"
          "others"
          "legacy_xpm"
        ])
      ) previous.mesonFlags
      ++ [
        "-Dglycin=enabled"
        "-Dbuiltin_loaders=glycin"
        "-Dpng=disabled"
        "-Djpeg=disabled"
        "-Dgif=disabled"
        "-Dtiff=disabled"
        "-Dothers=disabled"
        "-Dlegacy_xpm=disabled"
      ];
  });
  svgWithGlycin = librsvg.override { gdk-pixbuf = pixbufWithGlycin; };
in
stdenv.mkDerivation (finalAttrs: {
  pname = "luciole";
  version = "0.1.0-unstable-2026-11-28";

  src = fetchFromGitHub {
    owner = "noctalia-dev";
    repo = "luciole";
    rev = "2a4e92045a3ddabd32568b1b792279e036a9080f";
    hash = "sha256-0rbf5hWjTVpObU302XRgiM7l0lLrCpkAvdwKZw4Hpp4=";
  };

  nativeBuildInputs = [
    meson
    ninja
    pkg-config
    python3
    wayland-scanner
    autoAddDriverRunpath
    makeWrapper
  ];

  nativeCheckInputs = [
    dbus
    glib
  ];

  buildInputs = [
    wayland
    wayland-protocols
    libglvnd
    libxkbcommon
    freetype
    fontconfig
    cairo
    glib
    curl
    libxml2
    pango
    harfbuzz
    libpng
    libarchive
    xz
    acl
    libwebp
    pixbufWithGlycin
    svgWithGlycin
    glycin-loaders
    stb'
    nlohmann_json
    tomlplusplus
  ];

  # The preview pane's text and its details (an image's size, a video's
  # length) are only read from local files, as thumbnails are: by Luciole's
  # own test too, not just GIO's filesystem::remote, which leaves out FUSE
  # network mounts like rclone's (so selecting a file there would download
  # it).
  postPatch = ''
    for f in src/thumbnails/preview_service.cpp src/thumbnails/metadata_probe.cpp; do
      substituteInPlace "$f" \
        --replace-fail '#include "fs/gio_interop.h"' '#include "fs/gio_interop.h"
    #include "fs/native_listing.h"' \
        --replace-fail 'G_FILE_ATTRIBUTE_FILESYSTEM_REMOTE)) {' \
          'G_FILE_ATTRIBUTE_FILESYSTEM_REMOTE) || luciole::networkFilesystem(*path)) {'
    done
  '';

  # GNU LTO archives need the compiler's plugin-aware tools.
  preConfigure = lib.optionalString stdenv.cc.isGNU ''
    export AR="${stdenv.cc.cc}/bin/gcc-ar"
    export RANLIB="${stdenv.cc.cc}/bin/gcc-ranlib"
  '';

  mesonBuildType = "release";
  postFixup = ''
    wrapProgram "$out/bin/luciole" \
      --suffix PATH : "${
        lib.makeBinPath [
          xdg-terminal-exec
          ffmpeg
          ffmpegthumbnailer
          poppler-utils
          _7zz
        ]
      }" \
      --suffix GIO_EXTRA_MODULES : "${
        lib.makeSearchPath "lib/gio/modules" [
          gvfs
          glib-networking
          dconf.lib
        ]
      }" \
      --suffix XDG_DATA_DIRS : "${glib.getSchemaDataDirPath gsettings-desktop-schemas}:${
        lib.makeSearchPath "share" [
          adwaita-icon-theme
          shared-mime-info
          glycin-loaders
        ]
      }"
  '';
  mesonFlags = [
    "-Dtests=disabled"
    (lib.mesonOption "build_revision" (lib.substring 0 7 finalAttrs.src.rev))
  ];
  passthru.glycinLoaders = glycin-loaders;

  meta = {
    description = "Luciole, a native Wayland file manager using Noctalia rendering and controls (in development)";
    homepage = "https://github.com/noctalia-dev/luciole";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = finalAttrs.pname;
  };
})
