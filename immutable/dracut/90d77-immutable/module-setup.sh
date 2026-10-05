#!/bin/bash
# shellcheck disable=SC2154 # moddir is set by dracut when it sources this file
# dracut module: boots d77void Immutable from the image in a slot on the
# d77 partition (root=d77:<device> d77.slot=<A|B>). Only included when
# asked for (dracut --add d77-immutable), never on its own.

check() {
    return 255
}

depends() {
    echo base
}

installkernel() {
    hostonly='' instmods squashfs loop overlay ext4
}

install() {
    inst_multiple losetup e2fsck cp tr awk cmp stat find tail cat
    inst_simple "$moddir/d77-etc-lib.sh" /lib/d77-etc-lib.sh
    inst_hook cmdline 30 "$moddir/parse-d77.sh"
    inst_hook mount 30 "$moddir/d77-mount-root.sh"
}
