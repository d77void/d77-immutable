# d77void Immutable: instalação por slots

Todas as variantes identificam o sistema como `d77void GNU/Linux` através de
`/etc/os-release`, mantendo `ID_LIKE=void` para declarar a base Void Linux. O
ficheiro aponta para o site do projeto e usa o ícone `d77void` instalado na
imagem.
Uma regra `noextract` do XBPS impede que uma atualização do `base-files`
reponha a ligação simbólica do Void; o `xbps-pkgdb -a` assinala-a como
modificada, o que é esperado.

A variante Plasma coloca o Calamares, `d77-calamares`, a configuração comum e
`immutable/calamares/` numa SquashFS exclusiva da sessão live. A SquashFS base
que é copiada para o slot não contém o instalador. Não há módulos Python
específicos do instalador imutável.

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

Em UEFI, dar sempre à VM uma NVRAM própria e gravável, por exemplo uma cópia de
`/usr/share/qemu/edk2-i386-vars.fd` por disco de teste:

```sh
cp /usr/share/qemu/edk2-i386-vars.fd vars.fd
qemu-system-x86_64 ... \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/qemu/edk2-x86_64-code.fd \
  -drive if=pflash,format=raw,file=vars.fd ...
```

Só com o ficheiro de código, a firmware (OVMF) guarda as variáveis num ficheiro
`NvVars` na ESP e regrava a ESP pela sua própria cache. Isso desfaz o `save_env`
do GRUB (a tentativa única parece não gravar), deixa a FAT suja e pode baralhar a
ordem de arranque. Uma máquina real guarda as variáveis na NVRAM e não escreve na
ESP. Se um disco de teste já tiver `NvVars` na ESP, apagá-lo.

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

## Camada exclusiva da live

O build aceita pacotes (`mklive.sh -q`) e árvores de ficheiros (`-J`) que só
entram em `LiveOS/live-layer.sqfs`. O módulo dracut `d77-live-layer` monta essa
imagem por cima da base, como segundo lower só de leitura, antes de o dracut
acrescentar o upper temporário da sessão. O `d77-calamares` copia sempre a
SquashFS original exposta em `/run/d77-base`, nunca a composição live.

Na variante Plasma esta camada contém Firefox nativo, Calamares, `rsync`, a
configuração e o branding do instalador. A base instalada conserva
`d77-install-slot`, GRUB para UEFI e BIOS e as 503 locales, mas não contém
Firefox nativo, Calamares, `rsync` nem `d77-calamares`. O Firefox instalado é o
Flatpak obtido no primeiro arranque com rede.

Em 02/10/2026, a ISO de teste arrancou até ao login em QEMU com BIOS e UEFI.
Nos dois modos a composição apresentou Firefox 157.0 e Calamares 3.4.3; o
preflight do instalador passou. A separação foi também confirmada montando as
duas SquashFS e inspecionando os initramfs. O modo `rd.live.ram` copiou as duas
imagens para RAM e conservou a composição. Depois de gravar a ISO numa pen com
checksum verificado, o Firefox nativo foi também confirmado na sessão live em
hardware real. Esse arranque detetou que a primeira cópia da camada deixava o
branding e os módulos comuns diretamente em `/etc`; o destino foi corrigido
para `/etc/calamares`, preservando integralmente o branding antigo. Um teste
offscreen confirmou que o Calamares carrega o componente `d77void` e a página
`welcome`. A ISO corrigida foi depois instalada em hardware real com Legacy
BIOS: Firefox e Calamares foram confirmados na live, e o sistema instalado não
contém Firefox nativo nem Calamares. Com rede, o serviço
`d77-firstboot-flatpak` instalou automaticamente o Firefox Flatpak no primeiro
arranque. Falta repetir o percurso completo em bare metal UEFI.

Em 03/10/2026, o slideshow herdado foi substituído por seis imagens próprias
sobre o d77void, o sistema imutável, Plasma, Flatpak, Distrobox e o fim da
instalação. Os antigos recursos e textos do slideshow foram removidos. O
`productIcon`, `productLogo` e `productWelcome` usam agora o logótipo D77, e a
janela proposta passou para 1000×650 para melhorar a legibilidade. O Calamares
limita-a automaticamente ao espaço disponível. O QML carregou sem erros no
Calamares 3.4.3 e os seis slides foram renderizados a 800×520 sem cortes.

O atualizador e o rollback automático continuam a ser passos posteriores.

## Publicar uma atualização

Cada versão tem o formato `AAAAMMDD.N` e fica gravada na própria imagem
(`IMAGE_VERSION` e `IMAGE_ID` em `/etc/os-release`). Uma build sem `-R` fica
com `N=0` e nunca pode ser publicada.

1. Uma única vez, criar a chave de assinatura (ver `immutable/keys/README.md`).
2. Construir a imagem com a versão: `sudo ./mkd77.sh -b plasma -R 20261103.1`.
   Se existir `immutable/accounts/x86_64/plasma/`, o build mantém os UIDs/GIDs
   da versão anterior e falha se algum mudar (ver
   `immutable/accounts/README.md`).
3. Gerar a atualização a partir da ISO:
   `immutable/tools/mkupdate.sh -k ~/.minisign/d77void-update.key d77void-live-x86_64-*-plasma.iso`.
   Escreve em `release-updates/x86_64/plasma/` a `root.sqfs`, o
   `manifest.json` e o `latest.json`, ambos assinados, e atualiza
   `immutable/accounts/x86_64/plasma/`. Recusa versões `N=0`, versões já
   publicadas e versões que não sejam mais recentes do que o `latest.json`.
4. Fazer commit de `immutable/accounts/`.
5. Enviar com `-u`, por exemplo
   `-u utilizador@frs.sourceforge.net:/home/frs/project/d77void/immutable`.
   O `rsync` envia primeiro a pasta da versão e só no fim o `latest.json`.
   Depois disso, apaga do servidor e de `release-updates/` as versões além das
   3 mais recentes (`-n` muda o número; `-n 0` mantém todas). Ficheiros que não
   sejam pastas de versão nunca são apagados.

A máquina de build precisa de `xorriso`, `squashfs-tools`, `minisign` e,
para `-u`, `rsync`.

Para confirmar o que um build pôs na ISO (versão, kernel, contas):
`immutable/tools/check-update-build.sh <iso> [<versão>] [immutable/accounts/x86_64/plasma]`.
O procedimento completo de validação numa máquina real está em
`immutable/tools/VALIDAR-PASSO1.md`.

## Versão semanal

Até janeiro sai uma versão por semana, na segunda-feira, pelo GitHub Actions
(`.github/workflows/weekly.yml`), que corre o
`immutable/tools/weekly-release.sh`. O GitHub atrasa ou salta as corridas
agendadas, por isso há três horários (segunda às 03:18 e 15:18 UTC, terça às
03:18 UTC): só publica a primeira a correr, porque uma corrida agendada não
faz nada se a versão publicada tiver menos de 4 dias (`D77_MIN_DAYS`). À
mão, com "publish" marcado, publica sempre (a não ser que se dê "min_days");
sem ele, só constrói e testa. Para a hora ser certa, o cron-job.org lança-o
todas as segundas às 03:18 UTC pela API (`publish=true`, `min_days=4`):
estes pedidos o GitHub corre logo. De reserva fica o serviço runit
`d77-weekly-release` com `snooze` na máquina de build (domingo à noite;
instalação em `immutable/tools/weekly-release-sv/`).
O script faz, por ordem, e para no primeiro FAIL sem publicar: `check.sh`,
build com a versão do dia, `check-update-build.sh`, `vm-failure-tests.sh`,
publicação com o `mkupdate.sh` e verificação pelo endereço público. O resumo
fica em `build/weekly/<versão>/summary.txt`; `-n` faz tudo menos publicar.

## Atualizações na máquina instalada

- **`d77-update check`** diz se há uma versão mais recente publicada:
  `available <versão>`, `current <versão>` ou `disabled`. Lê o `URL`, o
  `CHANNEL` e a `POLICY` de `/usr/share/d77/update.conf` (podem ser mudados em
  `/etc/d77/update.conf`) e só aceita ficheiros assinados com uma das duas
  chaves de `/usr/share/d77`: `d77void-update.pub` (a do Acer) e
  `d77void-update-ci.pub` (a do GitHub Actions), cada uma reserva da outra.
- **`d77-update stage`** (root) descarrega a versão nova para o slot inativo,
  verifica a assinatura, o tamanho e o SHA-256, tira o kernel e o initramfs da
  imagem, escreve o manifesto em último lugar, pede ao GRUB para a experimentar
  uma vez (`d77_try`) e deixa `/run/d77/update-ready`. Só o faz quando o slot
  em uso é o confirmado. O download retoma onde parou e, enquanto corre, a
  máquina não adormece por inatividade. Se o manifesto listar um delta a
  partir da versão em uso (`delta-<versão>.xd3`, feito pelo `mkupdate.sh` para
  as duas versões anteriores), descarrega só o delta e reconstrói a imagem
  nova com o `xdelta3`, lendo a do slot em uso; o resultado passa pela mesma
  verificação de tamanho e SHA-256. Sem delta, ou se ele falhar, descarrega a
  imagem inteira. No registo: `downloading <versão>: delta from <versão>, N MiB
  instead of M MiB`.
- **Serviço `d77-update`:** corre o `stage` 10 minutos depois do arranque e
  depois de 6 em 6 horas (30 minutos depois de uma falha). Registo em
  `/var/log/d77-update`. `POLICY=check` só verifica e deixa
  `/run/d77/update-available` para o aviso; `sudo d77-update stage --now`
  descarrega mesmo assim. `POLICY=disabled` desliga.
- **`d77-update-notify`** (sessão Plasma) mostra "Update ready", "Update
  available" (com `POLICY=check`), depois de um regresso automático "Update
  did not start" e, quando arrancou a versão anterior em vez da confirmada,
  "Previous version in use". Os avisos ficam no ecrã até serem fechados.
- **`d77-boot-ok`** (serviço runit): num arranque em experiência, espera que o
  SDDM esteja ativo há 15 s, corre os scripts de
  `/usr/lib/d77/check/required.d` e `/etc/d77/check/required.d`, e confirma o
  slot (`d77_slot`). Se o GRUB voltou ao slot anterior, regista a falha e deixa
  `/run/d77/update-failed`. Num arranque normal do slot que não é o confirmado
  (escolhido no menu ou por outro GRUB) deixa `/run/d77/previous-version`.
  Sempre que o slot em uso é o confirmado, renova o `grub.cfg` com o desta
  versão (`d77-install-slot refresh-grub-cfg`; o anterior fica em
  `grub.cfg.old`). Registo em `/var/log/d77-boot-ok`.
- **`d77-etc-diff`** lista o que difere no `/etc` persistente em relação à
  imagem, mostra as diferenças de um ficheiro e, com `--reset`, repõe a versão
  da imagem.

## Ferramentas de teste

- `immutable/tools/vm-failure-tests.sh <iso>` (sudo): atualização boa (que
  também renova um `grub.cfg` antigo), initramfs estragado e imagem estragada,
  em QEMU, com PASS/FAIL.
- `immutable/tools/d77-trial-test.sh` (sudo, numa máquina instalada): testa a
  tentativa única em hardware real, em dois passos com um reinício.
- `immutable/tools/mkslotdisk.sh`: instala uma ISO num disco de teste em
  `build/` ou numa pen USB.
- Em QEMU com UEFI, dar sempre à VM a sua NVRAM (ver "Validação numa VM").
