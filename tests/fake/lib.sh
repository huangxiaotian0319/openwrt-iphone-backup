# Shared by the stand-ins for the libimobiledevice tools. The made-up world is a directory ($IBACKUP_FAKE):
#   usb, net            UDIDs connected by cable / reachable through netmuxd, one per line
#   paired              UDIDs this host is paired with
#   <udid>.env          NAME PRODUCT IOS SERIAL STATE(ready|trust|locked|denied) ENCRYPT BATTERY CAPACITY AVAILABLE
#   backup.mode         ok | fail | passcode | hang (what the next idevicebackup2 run does)
W=${IBACKUP_FAKE:?IBACKUP_FAKE is not set}
udid='' network=0 simple=0 domain='' key=''
listed() { [ -f "$W/$1" ] && grep -qx "$2" "$W/$1"; }
load() {
  NAME='' PRODUCT='' IOS='' SERIAL='' STATE=ready ENCRYPT=false BATTERY=80 CAPACITY=128000000000 AVAILABLE=64000000000
  [ -f "$W/$udid.env" ] && . "$W/$udid.env"
}
# connected the way the caller asked for? (-n needs the netmuxd address, like the real tools)
reachable() {
  if [ "$network" = 1 ]; then [ -n "${USBMUXD_SOCKET_ADDRESS:-}" ] && listed net "$udid"; else listed usb "$udid"; fi
}
