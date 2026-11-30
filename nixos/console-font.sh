# Before each text console's login prompt (getty on $1, e.g. tty2: run as
# its ExecStartPre, so again after each logout), its font, for the densest
# display connected (./desktop/output-scales.jq's "console").
#
# Not at boot: the GPU's driver, the boot splash and the login screen race
# for the first console then, and a console in graphics mode takes no font
# (and new ones copy the first's). The kernel picks one by resolution
# alone (16x32 from about 2560x1440, however large the display), so it's
# kept when no display's size is known.
# (Set by Nix: fonts, scales.)

font=$(smudgenix-drm-outputs | jq -r --arg format console -f "$scales") || exit 0
[ -n "$font" ] || exit 0
setfont -C "/dev/$1" "$fonts/$font.psf.gz"
