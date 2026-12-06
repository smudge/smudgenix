# A self-hosted web app for the Doxie Pro DX400 (USB 2740:000c): scans over
# USB with the scanner's own protocol, then auto-crops, straightens and
# turns pages upright, and exports PDFs. (Not in nixpkgs.)
{
  lib,
  buildGoModule,
  fetchFromGitHub,
  pkg-config,
  libusb1,
  makeWrapper,
  coreutils,
  tesseract,
  unpaper,
}:

let
  # Its OCR and auto-rotate run `tesseract` (with the language-independent
  # "osd" data for orientation) and `unpaper` (to straighten a page first).
  tesseract' = tesseract.override { enableLanguages = [ "eng" "osd" ]; };
in
buildGoModule (finalAttrs: {
  pname = "doxie-scanner";
  version = "1.3.0";

  src = fetchFromGitHub {
    owner = "andiapps-dev";
    repo = "doxie-scanner";
    tag = "v${finalAttrs.version}";
    hash = "sha256-6fDHpEK7k4F678VOqRdOBSHwf/SWPTMgo/1CrcRMte0=";
  };

  vendorHash = "sha256-Oa3lh5D00WrdsqL6uxla0UT41x8hyBKRbOvLRHAl8V8=";

  nativeBuildInputs = [ pkg-config makeWrapper ];
  buildInputs = [ libusb1 ];

  ldflags = [ "-s" "-w" "-X main.version=v${finalAttrs.version}" ];

  nativeCheckInputs = [ tesseract' unpaper ];

  # A test's stand-in tesseract hangs in /bin/sleep, which the build sandbox
  # doesn't have (it does have the script's /bin/sh).
  postPatch = ''
    substituteInPlace internal/orient/orient_test.go \
      --replace-fail 'exec /bin/sleep 30' 'exec ${coreutils}/bin/sleep 30'
  '';

  postInstall = ''
    wrapProgram $out/bin/doxie-scanner \
      --prefix PATH : ${lib.makeBinPath [ tesseract' unpaper ]}
  '';

  meta = {
    description = "Web app for scanning with a Doxie Pro DX400 over USB";
    homepage = "https://github.com/andiapps-dev/doxie-scanner";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "doxie-scanner";
  };
})
