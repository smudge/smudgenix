# The connected displays, from sysfs, as ./output-scales.jq reads them
# (./drm-outputs.sh).
{ writeShellApplication, jq, coreutils }:

writeShellApplication {
  name = "smudgenix-drm-outputs";
  runtimeInputs = [ jq coreutils ];
  text = builtins.readFile ./drm-outputs.sh;
}
