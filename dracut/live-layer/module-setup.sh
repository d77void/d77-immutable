#!/bin/bash
# shellcheck disable=SC2154 # moddir is set by dracut when it sources this file

check() {
    return 255
}

depends() {
    echo "dmsquash-live overlayfs"
    return 0
}

installkernel() {
    hostonly='' instmods squashfs loop overlay
}

install() {
    inst_multiple mount losetup mkdir cp
    inst_hook pre-mount 00 "$moddir/d77-live-layer.sh"
}
