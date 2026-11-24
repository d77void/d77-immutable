# Validar a ISO e a instalação (sem `xbps`)

> Para validar a branch que retira o `xbps` com o Claude no CLI, usar
> `immutable/tools/VALIDAR-ISO-SEM-XBPS.md`: é este roteiro, com a mudança de
> branch, as capturas de ecrã e a decisão de integrar ou não.

O que o CI **não** testa: arrancar a sessão live e correr o Calamares. O
`vm-failure-tests.sh` instala a ISO com o `d77-install-slot` e arranca o disco,
mas nunca abre a ISO. Este runbook cobre essa parte, na máquina de build
(Acer), sem ninguém a tocar em discos reais: tudo em QEMU com discos de teste.
Corre-se antes de cada ISO que se vá distribuir (a de 6 de janeiro, no mínimo).

## 1. Construir a ISO e correr as verificações

```sh
immutable/tools/weekly-release.sh -n
```

Faz o build, o `check-update-build.sh` e o `vm-failure-tests.sh`, sem publicar
(cerca de uma hora). No fim: `PASS build`, `PASS check-build` e `PASS
vm-failure-tests`. A ISO fica em `d77void-live-x86_64-AAAAMMDD-plasma.iso`.

## 2. Arrancar a sessão live numa VM (UEFI)

```sh
ISO=d77void-live-x86_64-AAAAMMDD-plasma.iso
mkdir -p build/vm-iso
qemu-img create -f qcow2 build/vm-iso/disk.qcow2 24G
cp /usr/share/qemu/edk2-i386-vars.fd build/vm-iso/vars.fd
qemu-system-x86_64 -enable-kvm -m 4G -smp 2 -cpu host -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/qemu/edk2-x86_64-code.fd \
  -drive if=pflash,format=raw,file=build/vm-iso/vars.fd \
  -drive file=build/vm-iso/disk.qcow2,if=virtio \
  -cdrom "$ISO" -boot d -vga virtio -nic user
```

Cada ponto responde PASS ou FAIL:

| # | Verificação | PASS se |
|---|---|---|
| 1 | O GRUB da ISO aparece e arranca | chega ao ambiente de trabalho |
| 2 | Ícone "Install d77void" no ambiente de trabalho; duplo clique | abre o assistente de instalação, sem perguntar se se confia no ícone |
| 3 | Num terminal: `command -v xbps-install xbps-query` | não imprime nada |
| 4 | Num terminal: `ls /var/db/xbps/pkgdb-*.plist` | existe um ficheiro |
| 5 | O Calamares percorre todas as páginas e instala no disco de teste | termina sem erro |

## 3. Arrancar o sistema instalado (sem a ISO)

```sh
qemu-system-x86_64 -enable-kvm -m 4G -smp 2 -cpu host -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/qemu/edk2-x86_64-code.fd \
  -drive if=pflash,format=raw,file=build/vm-iso/vars.fd \
  -drive file=build/vm-iso/disk.qcow2,if=virtio -vga virtio -nic user
```

| # | Verificação | PASS se |
|---|---|---|
| 6 | Chega ao SDDM e entra com o utilizador criado | ambiente de trabalho |
| 7 | `grep IMAGE_VERSION /etc/os-release` | a versão da ISO |
| 8 | `command -v xbps-install` | não imprime nada |
| 9 | `sudo tail -n 3 /var/log/d77-boot-ok/current` | `slot A confirmed` ou `slot A is the confirmed slot` |
| 10 | `d77-update check` | `current <versão>` (usa a rede da VM) |

Repetir em Legacy BIOS (sem os dois `-drive if=pflash`, com um disco novo) se se
quiser cobrir o outro caminho de arranque.

## Se algo falhar

Guardar o ecrã, `dmesg` e o registo do Calamares (`/root/.cache/calamares/` ou
`/var/log/` na sessão live) e dizer ao Claude qual dos pontos falhou. Os pontos
3, 4 e 8 são os que dizem respeito ao `xbps`; os restantes são o percurso
normal e já estavam validados antes.
