# The remote office's HP LaserJet MFP M140w, driverless over AirPrint: no
# HP software. Scanning works the same way (Image Capture, Preview).
{lib, ...}: let
  queue = "HP_LaserJet_M140w";
  host = "NPIB29125.local";
in {
  system.activationScripts.postActivation.text = lib.mkAfter ''
    # `-m everywhere` queries the printer: office only.
    if ! /usr/bin/lpstat -p ${queue} >/dev/null 2>&1 \
      && /usr/bin/nc -z -G 3 ${host} 631 2>/dev/null; then
      /usr/sbin/lpadmin -p ${queue} -D "HP LaserJet M140w" -L "Office" -E \
        -v ipp://${host}/ipp/print -m everywhere -o printer-is-shared=false \
        && echo "Added printer ${queue}" \
        || echo "WARNING: could not add printer ${queue}" >&2
    fi
  '';
}
