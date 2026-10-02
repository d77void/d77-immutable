# d77void Immutable: instalação por slots

A variante Plasma sobrepõe `immutable/calamares/` à configuração comum do
Calamares no build. O branding e as páginas habituais continuam em
`common/calamares/`. Não há módulos Python específicos do instalador imutável.

## Sequência

1. `d77-calamares preflight` verifica os módulos GRUB do modo de arranque
   (UEFI ou Legacy BIOS) e uma SquashFS live acessível,
   antes de o Calamares alterar as partições.
2. `partition` e `mount` criam e montam a partição ext4 e, em UEFI, uma ESP.
   O particionamento automático usa GPT em UEFI e MBR em BIOS. Por agora,
   não se oferecem partições adicionais, swap, LVM ou encriptação.
3. `d77-calamares prepare ROOT` desloca temporariamente essas montagens para
   `ROOT.d77-calamares/`, instala o slot A com `d77-install-slot` e monta a raiz
   composta em `ROOT`, o `rootMountPoint` do Calamares. Acrescenta os mounts
   necessários ao chroot. `/usr` e `/var/db/xbps` são só de leitura, como no boot.
4. Os módulos normais configuram machine-id, fuso horário, teclado, utilizador,
   SDDM, rede e relógio. `d77-calamares locales` grava os locales escolhidos
   em `/etc/locale.conf` e `/etc/default/locale`, sem executar XBPS.
5. `finish` verifica a conta, a existência de uma password gravada e os ranges
   de subuid/subgid. `d77cleanup` restaura as montagens iniciais e `umount`
   desmonta as partições. A limpeza também corre quando um módulo anterior falha.

Em UEFI, o `fstab` só contém a ESP; em BIOS, não contém entradas. A raiz, `/etc`, `/var`, `/home` e `/root` são compostos
pelo initramfs do slot; não devem receber entradas convencionais no `fstab`.
Os serviços já vêm configurados na imagem. A sequência não corre `unpackfs`,
`packages`, `dracut`, `services-runit`, `grubcfg` ou `bootloader` tradicionais.
O GRUB é instalado por `d77-install-slot`: `--esp` em UEFI,
`--bios-disk` em Legacy BIOS. Em BIOS, `/boot/grub` e o `grubenv` vivem na
partição ext4; o initramfs monta esse `/boot` persistente. A instalação BIOS
em GPT requer uma partição `bios_grub` existente; nunca se força blocklists.

## Línguas

A escolha de língua e de formatos regionais continua disponível no Calamares.
O build gera todos os locales UTF-8 da lista do `glibc-locales` antes de comprimir
a imagem, porque o sistema instalado não pode escrever em `/usr/lib/locale`.
A instalação apenas seleciona os locales já presentes. As traduções de cada
aplicação dependem das línguas disponibilizadas por essa aplicação.

É preciso reconstruir a imagem para obter estes locales. A ISO de 30/09/2026 só
tinha `en_US.utf8`, além de C/POSIX; sobrepor apenas a configuração do Calamares
nessa live não acrescenta locales à SquashFS que vai para o disco.

## Validação numa VM

Em 02/10/2026, uma SquashFS de ensaio com 503 locales concluiu o percurso
completo em QEMU nos dois modos:

- UEFI: GPT, ESP, GRUB removível, arranque do slot A e montagem da ESP.
- Legacy BIOS: tabela MSDOS, GRUB no MBR, `/boot` persistente e arranque do slot A.
- Em ambos: interface e locale alemães, login com a password escolhida,
  subuid/subgid, `/usr` e pkgdb só de leitura e persistência de `/etc` e `/home`
  após um segundo arranque.
- Uma falha intencional por locale ausente também confirmou a execução de
  `d77cleanup` e a desmontagem completa do destino.

O primeiro arranque UEFI expôs a ausência de `/boot/efi` no overlay efémero.
O módulo dracut passou a criar esse ponto antes de o runit processar o `fstab`.
O teste do login gráfico também expôs um binding prematuro no tema SDDM `slice`,
que enviava um nome de utilizador vazio; corrigido o binding, a sessão Plasma
Wayland abriu com a conta criada pelo Calamares.

Repetir em UEFI e em Legacy BIOS, com pelo menos 4 GiB de RAM e um disco
virtual novo de 24 GiB para cada instalação.
Não usar um disco físico do host. A instalação não precisa de rede; o Firefox
Flatpak é instalado depois, no primeiro arranque com rede.

Verificar:

- As páginas de língua, fuso horário e teclado permitem escolhas independentes.
- A instalação termina; o utilizador consegue entrar no Plasma pelo disco,
  sem a ISO. A password escolhida funciona e `sudo` exige autenticação.
- `/usr` e `/var/db/xbps` estão só de leitura. Um ficheiro em `/home` e as
  configurações em `/etc` sobrevivem a um segundo arranque.
- `locale` e `locale -a` confirmam o idioma e formatos escolhidos.
- O utilizador tem entradas em `/etc/subuid` e `/etc/subgid`, pertence a `wheel`
  e `_flatpak`, e consegue usar podman/distrobox com `crun`.
- Não há conta nem permissões administrativas herdadas da sessão live.
- Uma falha depois de `prepare` executa `d77cleanup` e não deixa mounts de
  SquashFS, tmpfs ou da partição de destino pendurados.

Se o Calamares for terminado à força (sem poder executar os jobs de emergência),
usar o caminho concreto registado no log:

```sh
sudo d77-calamares cleanup /tmp/calamares-root-XXXX
sudo umount -R /tmp/calamares-root-XXXX
```

A camada exclusiva da live (Calamares e browser fora da imagem instalada),
o atualizador e o rollback automático continuam a ser passos posteriores.
