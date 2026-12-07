# d77-immutable — Plano e decisões

Documento iniciado na sessão de planeamento de 28/09/2026 e revisto a
03/10/2026 depois da integração do Calamares, dos testes em hardware real e da
renovação do branding e da identidade do sistema. Regista as decisões, o que
foi realmente testado e o trabalho que ainda falta.

## Meta

**6 de janeiro de 2027** (aniversário do d77void): Technology Preview do **d77void Immutable**.
Critério: bootável, instalável, atualizável e recuperável. Void + runit, sem systemd.

"Imutável" aqui significa o mesmo que no Silverblue: a raiz do sistema é uma
imagem read-only, trocada inteira nas atualizações, com rollback para a anterior.
`/etc`, `/var` e `/home` continuam graváveis. Não se promete mais do que isto.

## Repositório

- Repo privado `d77void/d77-immutable` (transferido de `dani-77/d77-immutable` a 15/10/2026, a pedido do Daniel:
  é na organização que vai ser servido), cópia com histórico de `d77void/d77void`.
- Remotes: `origin` (este repo) e `d77void` (original, para trazer correções com `git cherry-pick`).
- Tornar público no lançamento.
- Regra: código novo em ficheiros novos (`immutable/`).
- ~~Mexer o mínimo nos ficheiros herdados para os merges do `d77void` continuarem limpos.~~ **Mudado a 15/10/2026
  (decisão do Daniel):** sem merges do `d77void`; o que interessa traz-se commit a commit (`git cherry-pick`). Razões: as
  pastas das outras variantes já tinham saído na poda de setembro, nunca houve um merge desde a cópia de 27/09, e os
  commits do `d77void` desde então mexem quase só em variantes que aqui não existem. O `mkd77.sh` foi cortado para
  só o Plasma imutável x86_64/glibc (de 862 para ~290 linhas; saíram as outras variantes, `--musl`, `--nc` (o
  `installer.sh` já nem existia), aarch64/asahi e `-t`). Verificado com um `mklive.sh` falso que regista o que
  recebe: pacotes, serviços, argumentos e os 4730 ficheiros incluídos (conteúdo, permissões, ligações) iguais
  antes e depois do corte. Build de teste com o `mkd77.sh` cortado (`weekly-release.sh -n`, `20261015.1`, não
  publicado): check, build, `check-update-build.sh` e os três casos do `vm-failure-tests.sh`, tudo PASS.
- O `README.md` e o `INSTALL.md` (04/10/2026) são os deste repositório, reescritos para o sistema imutável em inglês.

## Modelo

```
GRUB (tema d77, grubenv)
├── d77void          → slot ativo (A ou B)
├── d77void anterior → o outro slot (rollback manual)
└── rollback automático: boot-once no slot novo; sem boot-ok, volta ao anterior
```

- **Uma só imagem (SquashFS), variante Plasma.** Fluxbox fora.
- **Instalador: Calamares** (público-alvo inclui iniciantes), com o branding `d77void` que já existe em `common/calamares/`.
- **Zero pacotes XBPS no sistema instalado.** O XBPS só é usado no build para montar a rootfs.
- **Apps extra:** Flatpak (GUI) e distrobox (CLI/desenvolvimento), ambos sem systemd.
  O `distrobox` **não existe nos repositórios do Void** (o `podman` existe): empacotado no repositório d77
  (`d77void-pkgs` / `srcpkgs-d77`, 1.8.2.5).
  O podman rootless precisa de `/etc/subuid` e `/etc/subgid` para cada utilizador.
  O `useradd` do `shadow` atribui `100000:65536` a cada utilizador normal quando o `/etc/subuid` existe (vem do
  `base-files`). Foi assim no Void do host: a entrada do `dani77` foi escrita na instalação, sem nada à mão.
  **Confirmado na ISO de 30/09/2026 (QEMU):** o utilizador da sessão live (`anon`, criado pelo `adduser.sh` do `vmklive`)
  e o do disco de teste (criado com `useradd` no chroot, como o Calamares fará) ficam ambos com `100000:65536` no
  `/etc/subuid` e `/etc/subgid`. **Confirmado no código do Calamares 3.4.3 a 02/10/2026:** usa `useradd -m -U`; a password é gravada com `usermod -p`, sem `chpasswd`.
  O podman rootless **só funciona com o `crun`**. Sem systemd não há delegação de cgroups ao
  utilizador (`podman info` → `cgroupControllers: []`) e o `runc` falha sempre ao criar o contentor
  ("rootless needs no limits + no cgrouppath when no permission is granted for cgroups"). Visto no Void do host
  a 2026-09-30. Na imagem (feito, `include_plasma` no `mkd77.sh`; **testado em QEMU a 30/09/2026**: `podman info` com
  `crun` + `cgroupfs`; box Alpine criada, `distrobox enter` a correr comandos, `podman inspect` → `crun pid=private`;
  `distrobox stop` → `Exited (137)`, sem ficar em `Stopping`. O SIGTERM não chega ao init da box, e o podman passa ao
  SIGKILL após 10 s: funciona, mas cada `stop` demora 10 s; encurtar é cosmético):
  - `crun` no `D77_IMMUTABLE`. O `podman` do Void depende do `runc`, não do `crun`: sem isto a imagem só traz o `runc`.
  - `/etc/containers/containers.conf.d/50-d77-runit.conf` (`immutable/containers/`): `[engine]` com
    `runtime = "crun"` e `cgroup_manager = "cgroupfs"`. O runtime fica gravado em cada contentor quando é criado; um contentor criado
    com `runc` fica partido mesmo depois de instalar o `crun` e tem de ser recriado.
  - Criar as boxes com `--unshare-process`. Por omissão o distrobox usa `--pid host`, e sem cgroups o podman não
    consegue matar os processos do contentor: `distrobox stop` falha ("given PID did not die within timeout") e o
    contentor fica encalhado em `Stopping`. Com PID namespace próprio, a morte do init leva o resto.
    Por omissão para todos: `/etc/distrobox/distrobox.conf` (`immutable/distrobox/`) com `unshare_process=1`. O `distrobox-create`
    (1.8.2.5) faz source desse ficheiro depois do default `unshare_process=0`; é uma variável interna, não
    documentada, por isso confirmar a cada versão nova do distrobox.
  - Os contentores e imagens do utilizador ficam em `~/.local/share/containers` (no `/home` persistente):
    sobrevivem às atualizações de slot sem nada extra.
- **Atualizações:** imagem inteira para o slot inativo, `d77-update` + grubenv + serviço runit de boot-ok; uma imagem por mês (ver secção Atualizações).
- **Kernel, módulos e initramfs vêm sempre com o slot.** Nada de hold de `linux*`.

### Layout em disco

```
ESP (UEFI) → GRUB + tema d77 + grubenv
BIOS       → GRUB no disco; /boot na partição d77 guarda tema + grubenv
d77 (ext4) → /slots/A/{root.sqfs,vmlinuz,initramfs}
             /slots/B/...
             /state/etc   (upper + work do overlay de /etc)
             /state/var   (persistente: flatpak, logs, NetworkManager, ...)
             /state/root
             /home
```

ext4, sem btrfs. A ISO live usa exatamente a mesma `root.sqfs` que vai para o slot.

### Arranque a partir do slot (módulo dracut `d77-immutable`, testado em QEMU)

Linha do kernel `root=d77:UUID=<uuid> d77.slot=<A|B>`. O módulo (`immutable/dracut/90d77-immutable/`) monta a partição d77
e compõe a raiz a partir de `/slots/<slot>/root.sqfs`:

```
/              overlay: SquashFS + upper em tmpfs     (gravável, esquecido a cada reboot)
/usr           bind só de leitura da SquashFS          (xbps-install falha: Read-only file system)
/etc, /var     overlay: SquashFS + /state/{etc,var}    (persistentes)
/var/db/xbps   bind só de leitura da SquashFS          (o pkgdb reflete sempre a imagem)
/home, /root   binds da partição d77
/run/d77/disk  partição d77, acessível depois do arranque (para o d77-update)
```

- A raiz tem de ser um overlay gravável: o `03-filesystems.sh` do runit faz `mount -o remount,rw /` e cai na shell de emergência se falhar.
- **Entrada de fábrica** no GRUB (`d77.pristine`): `/etc` e `/var` em tmpfs, mas com as contas (`passwd`, `shadow`, `group`,
  `sudoers.d`, …) copiadas do estado, para se conseguir entrar e corrigir. As alterações voltam no arranque normal seguinte.
- `machine-id`: a imagem traz o do build; o módulo gera um por sistema na primeira vez e fica no `/var` persistente.
- O initramfs do slot é gerado no build (`mklive.sh`, `generate_initramfs`) e vai na imagem como `/boot/initramfs-<kver>.img`.
- `immutable/d77-install-slot`: `install` (slot A + `/state` + GRUB na ESP em UEFI ou no disco em BIOS, com tema, `grub.cfg` e `grubenv`),
  `mount-root`/`umount-root` (a mesma raiz composta, para o Calamares criar o utilizador).
- `immutable/tools/mkslotdisk.sh`: disco de teste em `build/` a partir de uma ISO (utilizador `anon`/`voidlinux`, como na live), ou numa pen USB
  com `--usb /dev/sdX` para testar hardware real sem tocar no disco interno (recusa discos não amovíveis ou montados).

### O que vai na imagem

Ponto de partida: variante `plasma` no `mkd77.sh`, com a lista própria
`D77_IMMUTABLE` e `kde-plasma`, `kde-baseapps`, ~~`kmail`~~ (tirado a 18/11/2026, ver "Sem cliente de
correio"), `ark`, `gwenview`,
`haruna`, `okular`, `spectacle` e `yakuake`:

- **Sai:** `octoxbps` e tudo o que só serve para gerir pacotes.
- **Entra (mínimo):** bluetooth (`bluez` + serviço `bluetoothd`; o `bluedevil` do Plasma trata da UI),
  `gimp`, `flatpak` (com Flathub configurado), `distrobox` + `podman`.
- **Browser instalado: Firefox via Flatpak** (`org.mozilla.firefox`, publicado pela própria Mozilla no Flathub). Sai o `librewolf-bin`;
  o `brave-bin` das outras variantes também não entra. Com imagens mensais, um Firefox na imagem podia ficar até 4 semanas
  sem correções de segurança; o Flatpak atualiza no próprio dia e já traz todos os idiomas (escolhe o do sistema).
  O skel aponta para `org.mozilla.firefox.desktop` (browser por omissão, lançador do painel, favoritos do menu).
  O Flathub vem pré-configurado em `/etc/flatpak/remotes.d/flathub.flatpakrepo` (ficheiro em `immutable/`), porque o `/var` não está na imagem.
  **Instalado no primeiro arranque com rede** pelo serviço runit `d77-firstboot-flatpak` (`immutable/sv/`): tenta de minuto a minuto
  até haver rede, deixa uma marca em `/var/lib/d77void/firstboot-flatpak.done` e fica parado a partir daí. Na sessão live não corre
  (a instalação só encheria a RAM). A live oferece o Firefox nativo na camada exclusiva da ISO; esse pacote não passa para o slot.
  Quem preferir outro browser desinstala o Firefox Flatpak e instala o seu no Discover.
- **Sem cliente de correio nem de notícias (decisão do Daniel, 18/11/2026):** o `kmail` sai da imagem
  (`mkd77.sh`), declaradamente, e **não se instala nenhum em troca**, nem automaticamente por Flatpak como o
  Firefox: quem quiser um cliente instala-o por Flatpak ou distrobox, ou não instala nenhum. Poupa 41 pacotes
  (o `kmail` e o que só ele puxa, `mariadb` incluído): 511 MiB instalados, 118 MiB comprimidos. Os dados que um
  utilizador já tenha do KMail ficam no `/home`, mas sem o programa não se abrem. Os wallpapers do Plasma
  (254 MiB comprimidos) ficam como estão: o meta-pacote `kde-plasma` depende deles, e tirá-los é um risco que o
  Daniel não quer correr. Antes de entrar no `main`: ver o tamanho do primeiro delta depois da remoção
  (o `xdelta3` só procura correspondências numa janela de 64 MiB) e uma corrida do GitHub sem "publish".
  **Delta depois da remoção (18/11/2026):** a `20261116.1` publicada sem os ficheiros do `kmail`, refeita com o
  `mksquashfs` do build (2597 MiB contra 2715 MiB), daria um delta de 2414 MiB com a janela de 64 MiB do
  `xdelta3` e de 37 MiB com 256 MiB ou mais: ver "Janela do `xdelta3`" (já corrigida no `main`, `2e0dcc8`).
  **Corrida do GitHub sem "publish" com o `kmail` retirado (18/11/2026, 44277507213, commit `4ca7252`):**
  `PASS check`, `PASS xdelta-window`, `PASS build` (28 min, contra 37 min com o `kmail`), `PASS check-build`,
  `PASS vm-failure-tests` (4 casos, 20 min), `Not published (-n)`. **Juntado ao `main` (18/11/2026, `dd044f8`) por
  decisão do Daniel, que achou os resultados animadores:** a versão semanal de segunda, 23/11, já sai sem
  `kmail`. Na primeira atualização depois disso o programa desaparece das máquinas (os dados ficam no `/home`);
  a documentação pública não o menciona em lado nenhum.
  **Cliente de correio em Flatpak, em avaliação (18/11/2026, Daniel, NV41):** o Aerion (`io.github.hkdb.Aerion`,
  Wails/Go, Apache-2.0, Flathub) instalou-se e configurou-se sem dificuldade, com contas Posteo (não está na lista
  de fornecedores testados do projeto) e Murena (está). Por testar: associar PGP, calendário e contactos (alpha,
  desligados por omissão), onde guarda as palavras-passe dentro do Flatpak, avisos e sincronização ao acordar da
  suspensão (elogind), e se sobrevive a uma atualização da imagem. O projeto é novo (primeiros itens de abril de
  2025) e a recertificação Google dele depende de patrocínio a partir do próximo ano. Não se recomenda na
  documentação pública antes de o Daniel o ter usado alguns dias.
- **Loja: Discover** na imagem, com o backend de Flatpak (no Void não tem backend de XBPS). Funciona desde o primeiro minuto,
  mesmo sem rede, e o notificador avisa das atualizações Flatpak, de que o Firefox depende para a segurança.
  Substitui a EasyFlatpak (`org.dupot.easyflatpak`) do `d77-welcome`. O utilizador entra no grupo `_flatpak` pelo Calamares
  (`users.conf`), como o `d77-welcome` fazia; instalar Flatpaks sem password já vem da regra polkit do Flatpak para o `wheel`.
- **Swap: zram** (decisão do Daniel, 05/10/2026). O Calamares não cria swap (só ESP + d77 em ext4), por isso a imagem traz
  o `zramen` com o serviço ligado e `/etc/sv/zramen/conf` próprio (`immutable/zram/zramen.conf`): zstd, metade da RAM,
  no máximo 8 GiB, prioridade 100, como o zram por omissão do Fedora. Swap comprimida na RAM: nada a mudar no instalador
  nem nas partições, igual em UEFI e BIOS. Não permite hibernar (precisa de swap em disco; fica para depois de janeiro).
  Testado em QEMU a 05/10/2026: com 8 GB de RAM, `/dev/zram0` de 3,9 GB com zstd, ativo como swap de prioridade 100.
- **Regra geral:** o que muda depressa ou está exposto à internet vai para Flatpak; o que é estrutural (kernel, Plasma, drivers) fica na imagem.
- **LibreOffice: fora da imagem, via Flatpak** (`org.libreoffice.LibreOffice`). O d77void tem downloads de ~130 países e
  o Void divide o LibreOffice em 123 pacotes `libreoffice-i18n-*`; o Flatpak instala só a tradução que corresponde ao locale do sistema.
- A rever com calma: o resto da lista, porque o que não estiver na imagem só se consegue via Flatpak/distrobox.

### Branding (preservar tudo)

Entra na imagem no build, através das funções `include_*`, como hoje:

- Skel (`plasma/skel`, `common/config`, temas, ícones, `.bashrc`, ...) → `/etc/skel` da imagem.
- SDDM (`slice`, `anon.face.icon`, `sddm.conf.d`), wallpapers, pixmaps, `void-artwork` → imagem.
- **GRUB:** o tema vem em `/boot/grub/themes` na rootfs; com slots o GRUB vive na ESP em UEFI, ou no `/boot` persistente da partição d77 em BIOS. O instalador copia o tema para a ESP e o `d77-update` atualiza-o.
- **Plymouth:** ver decisões em aberto.
- Branding em `/etc` (`sddm.conf.d`, `dconf`, `plymouthd.conf`): se o utilizador alterar um destes ficheiros, a cópia dele tapa a da base. O `d77-etc-diff` apanha esses casos.
- **Identidade do sistema:** todas as variantes usam `d77void GNU/Linux` em
  `/etc/os-release`, com `ID=d77void`, `ID_LIKE=void`, o endereço do projeto e
  `LOGO=d77void`. O ícone D77 é instalado no tema hicolor e em pixmaps.
- **Slideshow do Calamares:** substituído a 03/10/2026 por seis imagens próprias
  sobre o d77void, sistema imutável, Plasma, Flatpak, Distrobox e conclusão da
  instalação. Saíram todas as imagens e textos herdados, incluindo o material
  do octoXBPS. O ícone e os logótipos genéricos do Calamares foram substituídos
  pelo logótipo D77. O QML foi validado no Calamares 3.4.3 e renderizado a
  800×520 sem cortes.

### Instalador (Calamares)

As páginas que o utilizador vê ficam iguais (welcome, locale, keyboard, partition, users, summary, finished).
Muda a sequência `exec` em `settings.conf`:

- **Mantêm-se:** `partition`, `mount`, `machineid`, `locale`, `keyboard`, `users`, `displaymanager`, `hwclock`, `networkcfg`.
  O `localecfg` do pacote Void chama XBPS: é substituído por um passo shell que grava os locales escolhidos.
  Todos os locales UTF-8 são gerados no build, preservando a escolha de língua e formatos no Calamares.
  Escrevem no `/etc`, que no sistema instalado é o upper em `/state/etc`, por isso a raiz final
  (SquashFS + overlay) tem de estar montada no `rootMountPoint` antes de correrem.
- **`unpackfs` → `shellprocess`** a chamar `d77-install-slot`: copia `root.sqfs`/`vmlinuz`/`initramfs` para `/slots/A` e cria `/state`.
- **`grubcfg` + `bootloader` → passo próprio:** GRUB na ESP em UEFI; GRUB no disco e `/boot` persistente em Legacy BIOS. Ambos com tema d77, grubenv e arranque por slots.
- **UEFI e Legacy BIOS são requisitos**, não variantes diferentes da imagem. O particionamento automático usa GPT + ESP em UEFI e MBR em BIOS.
- O `fstab` tradicional e `services-runit` saem da sequência: o initramfs monta o estado, e os serviços já vêm configurados na imagem.
- **Saem:** `dracut` (o initramfs vem com a imagem), `packages` (zero XBPS), `luks*` (fora da Technology Preview).

A lógica fica em shell (`d77-calamares` + `d77-install-slot`) e não em módulos Python do Calamares: testa-se sem
reconstruir a ISO, serve de instalador de linha de comando de recurso e o `d77-update` reutiliza-a.

**Integração validada em QEMU a 02/10/2026:** configuração própria em
`immutable/calamares/`, com `d77cleanup` como job de emergência (interface
`process`, sem Python). O teste de falha por locale ausente confirmou a limpeza
completa; uma imagem de ensaio com 503 locales concluiu instalações em UEFI
(GPT + ESP) e Legacy BIOS (MBR), arrancou ambas sem a ISO e validou idioma
alemão, password do utilizador, `/usr` e pkgdb só de leitura e persistência de
`/etc` e `/home` após reiniciar. O primeiro boot UEFI revelou que `/boot/efi`
tinha de ser recriado no overlay; o hook do initramfs foi corrigido e o teste
passou. O login gráfico revelou ainda que o tema SDDM `slice` guardava um nome
vazio antes de o modelo de utilizadores carregar; a propriedade passou a seguir
o utilizador visível e o login no Plasma foi confirmado. Detalhes e procedimento
em `immutable/README.md`.

### Build limpo de referência (02/10/2026)

- Fonte: `main` no commit `41f27ff2` (`feat: integrate Calamares with immutable slots`).
- Comando: `sudo ./mkd77.sh -d 20261002 -r https://sourceforge.net/projects/d77void/files/d77void-repo -b plasma -- -T d77void`.
- Resultado: `d77void-live-x86_64-20261002-plasma.iso`, 3 185 098 752 bytes;
  SHA-256 `cfc77fdb24c6943a47b5bd77977c5893aa6a204ca3bf9267d53409633a3c5862`.
- Conteúdo confirmado diretamente no SquashFS: 503 locales, Calamares 3.4.3,
  kernel 6.18.54, meta-pacote `kde-plasma` 6.7.4, `d77-calamares`, sequência
  própria do instalador e módulo dracut `d77-immutable`. Não restam referências
  ao octoXBPS no branding do Calamares.
- Tamanhos: SquashFS 2,7 GiB, initrd da live 235 MiB e initramfs do slot 96 MiB.
- A estrutura da ISO foi validada com `file` e `xorriso`: ISO híbrida bootável,
  El Torito/ISOLINUX para PC-BIOS, MBR isohybrid, GPT e partição EFI anexada.
  A rootfs contém módulos GRUB `i386-pc` e `x86_64-efi`.
- Esta validação da ISO nova é estrutural. Os testes completos de instalação e
  arranque descritos acima foram feitos com a imagem de ensaio de 02/10, já com
  a mesma integração e os mesmos 503 locales. Falta repetir o percurso completo
  a partir desta ISO limpa.
- Os discos temporários desses testes (`install.raw`, `bios-install.raw` e
  `image-work.raw`) foram apagados depois da validação. O `build/slotdisk.raw`,
  anterior a estes testes, foi preservado.
- A ISO foi gravada com `dd` na pen Kingston DT microDuo de 14,7 GB (`/dev/sda`).
  O SHA-256 relido da pen sobre os 3 185 098 752 bytes da ISO coincide exatamente
  com o ficheiro original. Isto valida a gravação; o arranque em hardware desta
  ISO foi depois validado em bare metal.
- **Bare metal, Legacy BIOS:** instalação completa concluída sem falhas e sistema
  instalado a arrancar corretamente. A persistência dos Flatpaks funciona;
  Distrobox foi instalado e usado com sucesso; Steam arranca e funciona; Geany
  instalado dentro de uma distrobox foi exportado para o menu do Plasma e abre
  normalmente. Falta repetir a validação desta ISO em UEFI.
- **Limites confirmados nesta build:** a live não contém Firefox. Não há pacote,
  binário ou payload Flatpak na imagem e o serviço `d77-firstboot-flatpak`
  suspende-se deliberadamente quando encontra `root=live:`. O Calamares 3.4.3 e
  `d77-calamares` estão na rootfs comum e, por isso, continuam presentes no
  sistema instalado. Ambos os pontos serão resolvidos pela camada exclusiva da
  live descrita abaixo.

### Build com camada exclusiva da live (02/10/2026)

- Resultado de teste: `d77void-live-x86_64-20261002-plasma-live-layer-test.iso`,
  3 274 948 608 bytes; SHA-256
  `a1af1225cfbc2d9de84b71187662d5764dab1dd625fcc2f6f42e7ee59ba1f67f`.
- A ISO mantém MBR isohybrid, GPT, El Torito BIOS e El Torito UEFI. A imagem base
  tem 2 837 069 824 bytes e `live-layer.sqfs` tem 106 590 208 bytes.
- Inspeção direta: a base não contém os pacotes Firefox, Calamares ou `rsync`,
  nem `d77-calamares`; contém `d77-install-slot`, GRUB `i386-pc` e
  `x86_64-efi` e 503 locales. A composição live contém Firefox 157.0,
  Calamares 3.4.3, `rsync`, o helper e toda a configuração do instalador.
- O initramfs live inclui `vmklive`, `d77-live-layer`, `dmsquash-live` e
  `overlayfs`; o initramfs instalado inclui apenas `d77-immutable` deste
  conjunto. O hook live passou também a incluir `wc`, eliminando o aviso antigo
  durante a criação do utilizador `anon`.
- Arranque técnico em QEMU concluído até ao login nos modos BIOS e UEFI. A
  montagem mostrou `/run/d77-base` e `/run/d77-live-layer` como SquashFS e a
  composição final como overlay; Firefox e Calamares executaram, e
  `d77-calamares preflight` passou nos dois firmwares. A opção `rd.live.ram`
  também foi validada: base e camada foram copiadas para RAM e a composição
  manteve os dois pacotes.
- A ISO foi gravada em `/dev/sda` e o SHA-256 relido da pen coincidiu com o
  ficheiro. No primeiro arranque em hardware real, o Firefox nativo foi
  confirmado na sessão live. Esse teste expôs um erro de destino ao copiar a
  configuração live: o branding, QML e módulos comuns tinham ficado diretamente
  em `/etc`, impedindo o Calamares de abrir. O build foi corrigido para conservar
  todo o branding antigo em `/etc/calamares`, sem alterar o seu conteúdo; o
  Calamares carregou `d77void` e `welcome` num teste offscreen. Com a ISO
  corrigida, Firefox e Calamares foram confirmados na live em hardware real; a
  instalação concluiu e o sistema instalado não contém Firefox nativo nem
  Calamares. Com rede, `d77-firstboot-flatpak` instalou automaticamente o
  Firefox Flatpak no sistema instalado. Este percurso foi feito em Legacy BIOS.

### Validação do lado do build das atualizações (05/10/2026)

- Fonte: `main` no commit `b1c81eb7`, com a chave das atualizações criada no mesmo
  dia (ID `1D44737568D83ACB`, sem password por decisão do Daniel).
- Feita sem ninguém presente por `immutable/tools/validar-passo1.sh -d 20261005`,
  que corre os passos 2 a 6 do `VALIDAR-PASSO1.md`; resumo e logs em
  `build/validar-passo1/20261005/`. Resultado: **16 PASS, 0 FAIL**.
- ISOs (as duas com o nome de origem `d77void-live-x86_64-20261005-plasma.iso`,
  renomeadas com o sufixo da versão):
  - `-1.iso` (`20261005.1`, sem semente de contas): 3 285 231 616 bytes, SHA-256
    `cb6d76d2b0aefe99fdd6c6913dc315d64fbd7207e29a7f5745bcc3ade1da9011`;
  - `-2.iso` (`20261005.2`, com a semente): 3 285 245 952 bytes, SHA-256
    `f9de3ddc1fa543e8186632d8dffe61643bd7442a56e9ba1354843d48f9f9640f`.
- `check-update-build.sh`: `IMAGE_ID=d77void-plasma`, `IMAGE_VERSION` certo,
  `/etc/os-release`, kernel e initramfs em `/boot` e nenhum `.new-*` deixado pela
  semente, nas duas ISOs. Na segunda, **todas as contas da semente mantiveram o
  UID/GID** (`passwd` e `group`) e não houve contas novas.
- `mkupdate.sh`: assinaturas do `manifest.json` e do `latest.json` verificadas; a
  `root.sqfs` publicada é igual byte a byte à da ISO; semente gravada em
  `immutable/accounts/x86_64/plasma/` (15 contas: `root` e as de sistema, de
  `chrony:999` a `_uuidd:988`). Recusou republicar a `20261005.1`
  (`already exists`), publicou a `20261005.2` e o `latest.json` passou a
  apontar para ela.
- Passo 6 (QEMU, UEFI, sessão live da `-2.iso`): `IMAGE_ID="d77void-plasma"`,
  `IMAGE_VERSION="20261005.2"`, `CHANNEL=x86_64/plasma` e a chave pública em
  `/usr/share/d77/d77void-update.pub`. O `d77-update check` falhou com 404 em
  `https://downloads.sourceforge.net/project/d77void/immutable/x86_64/plasma/latest.json`,
  como esperado sem publicação: o SourceForge responde a um ficheiro que não
  existe com um 404 verdadeiro (não com uma página HTML), e o `d77-update`
  apanha-o.
- **Passo 7 (envio para o SourceForge), autorizado pelo Daniel para a pasta
  `immutable` do projeto `d77void`**, que ele criou para o efeito e é a pasta
  definitiva (`downloads.sourceforge.net/project/d77void/immutable`): a
  `20261005.2` é a primeira versão publicada do canal `x86_64/plasma`.
  - A primeira tentativa falhou antes de enviar qualquer ficheiro: o
    SourceForge corre o rsync 3.1.4, que recusa o `--mkpath`. Corrigido no
    `mkupdate.sh` com `--relative` e o marcador `/./`, que cria as pastas com
    qualquer rsync (`ea61572d`, com teste).
  - Segunda tentativa: pastas criadas, `root.sqfs` (2,8 GB) enviada em ~5 min
    a ~10 MB/s, e só depois o `latest.json` e a assinatura.
  - O `downloads.sourceforge.net` responde com um redirecionamento HTTPS (302)
    para o `master.dl.sourceforge.net`, que serve logo o `latest.json` novo.
  - **Ponta a ponta:** na sessão live da `-1.iso` (`IMAGE_VERSION=20261005.1`),
    numa VM com rede, `d77-update check` → `available 20261005.2`, com a
    assinatura verificada pela chave da imagem.
  - Não executado: o teste da retenção com quatro versões seguidas.

### Atualizações

Referências: o **Fedora Atomic** (OSTree, a migrar para bootc) descarrega só os ficheiros que mudaram, com composições quase diárias;
o **openSUSE Aeon/MicroOS** cria um snapshot btrfs novo, corre o `zypper dup` lá dentro todos os dias e usa o `health-checker` para o rollback;
o **SteamOS** é o mais parecido connosco: imagens inteiras em slots A/B (RAUC), com downloads por blocos (casync).

- **Cadência:** uma imagem por mês, mais versões extra quando houver uma falha de segurança grave no kernel ou na base.
  O Void é rolling, por isso a cadência é nossa; cada imagem são ~3 GB a construir, enviar e descarregar.
- **Publicação (tu):** build local → `root.sqfs` + `vmlinuz` + `initramfs` + manifesto (versão e SHA-256) → SourceForge.
- **Cliente (`d77-update`):** verifica periodicamente se há versão nova → descarrega para o slot inativo → verifica os checksums
  → marca boot-once no grubenv → notificação no Plasma ("Atualização pronta, reinicia").
- **Arranque:** o serviço de boot-ok confirma que o sistema chegou ao SDDM; sem confirmação, o GRUB volta sozinho ao slot anterior.
- **Apps:** o Flatpak atualiza-se à parte, a qualquer momento, sem esperar pela imagem; o notificador do Discover avisa.
- ~~**Depois de janeiro:** downloads com deltas.~~ **Adiantado a 12/11/2026 (decisão do Daniel), com o `xdelta3`:**
  ver "Deltas" mais abaixo. O casync no SourceForge é complicado (milhares de blocos pequenos) e o
  `zstd --patch-from`, a alternativa que aqui estava, não aguenta ficheiros de 2,8 GB.

#### Manifesto de atualização (decisão fechada, revista a 04/10/2026)

O formato será **JSON**, com `schema: 1`, lido e validado pelo `d77-update` com
`jq` (já incluído na imagem). A versão segue `AAAAMMDD.N`, em que `N` permite
republicar uma imagem no mesmo dia sem reutilizar a versão anterior. O primeiro
formato é:

```json
{
  "schema": 1,
  "version": "20261003.1",
  "published": "2026-10-03T18:00:00Z",
  "arch": "x86_64",
  "variant": "plasma",
  "files": {
    "root": {
      "name": "root.sqfs",
      "size": 2837069824,
      "sha256": "<64 caracteres hexadecimais>"
    }
  }
}
```

Os nomes são simples e relativos ao diretório da versão no SourceForge; o
manifesto não pode indicar URLs ou caminhos arbitrários. Todos os campos acima
são obrigatórios. O cliente recusa um `schema` desconhecido, outra arquitetura
ou variante, nomes fora da lista esperada, tamanhos que não sejam inteiros
positivos e SHA-256 que não tenham exatamente 64 caracteres hexadecimais.

Revisão de 04/10/2026, antes de qualquer publicação: o manifesto descreve um
só ficheiro, a `root.sqfs`. O kernel e o initramfs já vêm dentro dela, em
`/boot`, e o `d77-update` extrai-os depois de verificar a imagem, como faz o
`d77-install-slot`. Isto poupa cerca de 110 MB por atualização.

Cada slot conserva uma cópia do seu manifesto em
`/slots/<A|B>/manifest.json`. A imagem é descarregada com o sufixo `.new`,
verificada pelo tamanho e SHA-256 e só depois renomeada no slot inativo. O
manifesto é o último ficheiro a ser escrito, tornando o slot elegível para
arranque. O manifesto e o `latest.json` são assinados com `minisign` desde a
primeira publicação: o SourceForge serve os ficheiros por mirrors de terceiros,
e um SHA-256 num manifesto sem assinatura não protege contra um mirror
adulterado. A chave pública vai na imagem; a privada nunca sai da máquina de
build.

#### Publicação, descoberta e rollback (decidido a 04/10/2026)

O manifesto descreve uma versão, mas ainda faltam as peças que ligam o build ao
sistema instalado. Esta secção regista o percurso completo. As decisões finais
estão em "Decisões fechadas" no fim da secção e prevalecem sobre o texto da
proposta quando diferem.

```
build (tu)                       SourceForge                        sistema instalado
mkd77.sh → ISO                   .../latest.json      ◄── 1. qual é a última versão?
  LiveOS/squashfs.img ──►        .../20261103.1/
  = root.sqfs                        root.sqfs        ◄── 2. descarrega para o slot inativo
mkupdate.sh → manifest.json          vmlinuz              3. verifica tamanho e SHA-256
                                     initramfs            4. grubenv: arrancar uma vez no novo
                                     manifest.json        5. boot-ok → o novo passa a ser o normal
```

**Gerar a atualização.** A `LiveOS/squashfs.img` da ISO já é a `root.sqfs` do
slot: a live e o sistema instalado usam a mesma imagem, e o `mkslotdisk.sh` e o
Calamares instalam exatamente esse ficheiro. O kernel e o initramfs estão dentro
dela, em `/boot`. Um script novo, `immutable/tools/mkupdate.sh`:

1. extrai da ISO a `squashfs.img` como `root.sqfs`;
2. monta-a e copia `boot/vmlinuz-*` e `boot/initramfs-*.img`, como o
   `d77-install-slot` já faz;
3. calcula tamanhos e SHA-256 e escreve o `manifest.json` com `schema: 1`;
4. produz o diretório da versão, pronto a enviar. O `latest.json` só é
   atualizado depois de todos os ficheiros da versão estarem no SourceForge.

**Versão em uso.** O sistema instalado tem de saber que versão está a correr.
Hoje não sabe: o `d77-install-slot` não escreve manifesto no slot A. Proposta:

- o build grava a versão na própria imagem, como `IMAGE_VERSION=AAAAMMDD.N` no
  `os-release` (o mesmo valor do manifesto, passado ao `mkd77.sh`);
- o instalador e o `d77-update` deixam o manifesto em
  `/slots/<A|B>/manifest.json`, como já previsto; a versão do `os-release`
  serve de referência mesmo quando o manifesto falta.

**Descobrir a versão nova.** Um ponteiro pequeno e de endereço fixo, por
arquitetura e variante:

```
https://sourceforge.net/projects/d77void/files/immutable/x86_64/plasma/latest.json
{"schema": 1, "version": "20261103.1"}
```

O `d77-update`:

1. descarrega o `latest.json` e compara a versão com a que está a correr; se
   não for maior, termina. A comparação é numérica, parte a parte
   (`20261003.10` é maior que `20261003.9`), nunca de texto;
2. descarrega `<versão>/manifest.json` e valida-o com as regras acima;
3. confirma que há espaço livre na partição d77 para os três ficheiros;
4. descarrega para `/run/d77/disk/slots/<inativo>/` com sufixo `.new`, seguindo
   os redirects dos mirrors, verifica tamanho e SHA-256 e muda os nomes, com o
   manifesto em último lugar;
5. marca no `grubenv` o arranque único no slot novo e avisa no Plasma que é
   preciso reiniciar.

**Arranque único e rollback.** O `grub.cfg` atual só lê `d77_slot`. Proposta de
variáveis no `grubenv`:

- `d77_slot`: o slot confirmado, que arranca normalmente;
- `d77_try`: o slot a experimentar no próximo arranque, escrito pelo `d77-update`;
- `d77_trying`: o slot em experiência, escrito pelo GRUB.

```
load_env
if [ -n "$d77_try" ]; then
	set d77_boot=$d77_try
	set d77_trying=$d77_try
	set d77_try=
	save_env d77_try d77_trying
else
	set d77_boot=$d77_slot
fi
# linux /slots/$d77_boot/vmlinuz ... d77.slot=$d77_boot
```

O GRUB apaga `d77_try` antes de arrancar, por isso cada tentativa acontece uma
só vez. O `save_env` funciona na ESP (FAT) e no `/boot` em ext4 do modo BIOS.
O serviço runit de boot-ok corre quando o SDDM está ativo:

- se `d77_trying` for o slot em uso (`d77.slot` na linha do kernel), grava
  `d77_slot=<esse slot>` e limpa `d77_trying`: a atualização fica confirmada;
- se `d77_trying` indicar o outro slot, o arranque experimental falhou e o GRUB
  voltou ao anterior; limpa `d77_trying` e avisa que a atualização falhou.

Se o sistema novo bloquear antes do SDDM, o arranque seguinte já não tem
`d77_try` e usa o `d77_slot` antigo. Os sistemas já instalados têm o `grub.cfg`
antigo, por isso o `d77-update` tem de o reescrever (reaproveitando
`write_grub_cfg` do `d77-install-slot`) antes da primeira atualização, tal como
atualiza o tema.

**Entrada para o slot anterior.** O modelo prevê "d77void anterior → o outro
slot (rollback manual)", mas o `grub.cfg` escrito pelo `d77-install-slot` só tem
"d77void" e "factory /etc", ambas com `$d77_slot`: depois da primeira
atualização não haveria forma de arrancar o outro slot à mão. O `write_grub_cfg`
tem de acrescentar "d77void (versão anterior)": o GRUB calcula o outro slot (A
↔ B) e só mostra a entrada quando existe `/slots/<outro>/manifest.json`, para
não apresentar um slot vazio depois da instalação. É o equivalente ao submenu
"All configurations" do NixOS.

**Só funcionalidades do GRUB oficial.** O bloco `next_entry` do `00_header`
oficial (usado pelo `grub-reboot`) arranca uma entrada uma vez e apaga a marca
antes de arrancar, como o `d77_try`. O NixOS usa esse mesmo bloco com GRUB e não
tem contador nem rollback automático: escolhe-se a geração anterior no submenu.
O contador do greenboot depende dos comandos `increment`/`decrement`, que são um
patch do Fedora: não existem no GRUB oficial (verificado num mirror da versão de
desenvolvimento 2.11). O rollback automático do NixOS só existe com systemd-boot
(`boot.loader.systemd-boot.bootCounting`, *Automatic Boot Assessment* com
`systemd-bless-boot`), tal como no MicroOS com systemd-boot; depende do systemd
e não serve com runit.

**Decisões fechadas (04/10/2026):**

Princípio: cada peça faz uma só coisa e as peças comunicam por ficheiros
pequenos. Sem servidor, deltas nem contadores até à Technology Preview.

1. **Um ficheiro por versão.** O manifesto descreve só a `root.sqfs`; o
   kernel e o initramfs são extraídos dela depois de verificada.
2. **Versão dentro da imagem.** O `mkd77.sh` recebe a versão (`-R AAAAMMDD.N`)
   e grava `IMAGE_VERSION` e `IMAGE_ID` no `os-release`. Sem `-R`, a versão é
   `<data>.0`; `N=0` fica reservado a builds não publicados e o `mkupdate.sh`
   recusa-os. O manifesto no slot é só um registo.
3. **Configuração do cliente** em `/usr/share/d77/update.conf`, com
   sobreposição em `/etc/d77/update.conf`: `URL`, `CHANNEL` (por exemplo
   `x86_64/plasma`) e `POLICY` (`stage`, `check` ou `disabled`; por omissão
   `stage`).
4. **Disposição no SourceForge:** `<URL>/<CHANNEL>/latest.json` e
   `<URL>/<CHANNEL>/<versão>/{root.sqfs,manifest.json}`, cada JSON com a sua
   assinatura `.minisig`. O `latest.json` tem `schema`, `version`, `arch` e
   `variant`.
5. **Assinatura `minisign`** do manifesto e do `latest.json` desde a primeira
   publicação; chave pública na imagem.
6. **GRUB:** tentativa única com `d77_slot`, `d77_try` e `d77_trying`; entrada
   "versão anterior"; o cliente nunca escreve no slot em uso; sem contador.
7. **Boot-ok:** serviço runit que espera pelo SDDM, corre os scripts de
   `/usr/lib/d77/check/required.d` (e os de `/etc/d77/check/required.d`) e
   confirma o slot. Um slot confirmado que falhe não provoca nada automático
   na Technology Preview; resolve-se com a entrada "versão anterior".
8. **Initramfs:** a cada arranque, o `d77-mount-root.sh` junta as contas de
   sistema em falta (por nome) e apaga do upper de `/etc` os ficheiros iguais
   aos da imagem, com `/etc/.d77-no-dedup` para desligar.
9. **UIDs estáveis:** depois de cada publicação, o `passwd` e o `group` da
   imagem ficam no repo em `immutable/accounts/<CHANNEL>/`. O build seguinte
   coloca-os na rootfs antes de instalar os pacotes e falha se uma conta
   existente mudar de UID ou GID. O `shadow` e o `gshadow` não são guardados:
   o `base-files` gera-os com `pwconv`/`grpconv`.
10. **Notificação:** o `d77-update` escreve `/run/d77/update-ready`; um script
    de arranque automático da sessão Plasma mostra a notificação. A
    verificação periódica é um serviço runit com intervalo de 6 horas.
11. **Publicação:** `immutable/tools/mkupdate.sh` recebe a ISO, extrai a
    `root.sqfs`, lê a versão do `os-release` dela, gera e assina o manifesto e
    o `latest.json`, atualiza `immutable/accounts/` e, opcionalmente, envia
    por `rsync` pela ordem imagem → manifesto → `latest.json`.
12. **Retenção no SourceForge:** ficam publicadas só as últimas 3 versões de
    cada canal. O cliente só descarrega a versão mais recente; o rollback usa
    o outro slot, já no disco. Apagar versões antigas não afeta nenhuma
    instalação e limita o espaço ocupado, com ou sem camadas. A limpeza fica
    a cargo do `mkupdate.sh`, depois de o `latest.json` novo estar enviado.

13. **Deltas (12/11/2026, decisão do Daniel; revê o "sem deltas" do princípio acima e o "um ficheiro por
    versão" da decisão 1).** A imagem inteira continua a ser publicada e é sempre o recurso. Ao lado dela, só
    na versão mais recente, ficam deltas `xdelta3` a partir das 2 versões anteriores, listados no manifesto
    assinado (`deltas`, com `schema: 1`: os clientes antigos ignoram a lista). Quem está numa dessas versões
    descarrega o delta e reconstrói a imagem; o que arranca é verificado pelo mesmo tamanho e SHA-256.
    Pormenores em "Deltas".

**Verificações rápidas (05/10/2026):** `immutable/tools/check.sh` corre o
`shellcheck`, a verificação de sintaxe e os testes de `immutable/tests/` em
segundos, sem build nem root, e o GitHub Actions corre-o em cada push. Os
scripts executáveis (`mkupdate.sh`, `d77-install-slot`, `d77-calamares`)
carregam-se só com as funções quando `D77_SOURCED=1`, para as funções serem
testadas isoladamente. Na mesma ronda: o `shellcheck` ficou limpo (o
`.shellcheckrc` desliga o SC2015, porque `a && b || die` é usado de propósito,
e o SC1091, porque as bibliotecas do dracut só existem no initramfs); o
`accounts_merge_new` deixou de ler e acrescentar no mesmo ficheiro ao mesmo
tempo; e o `d77-calamares locales` deixou de exigir exatamente 10 argumentos:
exige o `LANG`, ignora categorias vazias e recusa categorias desconhecidas ou
repetidas.

**Composição da raiz verificada (05/10/2026):** a raiz é composta no arranque
pelo `d77-mount-root.sh` e, para o instalador, pelo `d77-install-slot
mount-root` (que o Calamares e o `mkslotdisk.sh` chamam). O
`immutable/tests/test-compose.sh` corre os dois com um `mount` falso que só
regista as chamadas e compara as montagens feitas na raiz, em UEFI e em Legacy
BIOS. Se um deles mudar sem o outro, o teste falha e mostra a diferença.

**Fica para depois de janeiro:** ~~deltas~~ (feitos a 12/11/2026, decisão 13), ostree, contador no GRUB, junção a
três vias do `/etc`, os três passos do health-checker, outras variantes além
do Plasma (ver "Camadas de desktop") e Plymouth no initramfs.

**Ordem de trabalho:**

1. Outubro, lado do build: `IMAGE_VERSION`, contas estáveis, manifesto
   simplificado, chave `minisign`, `mkupdate.sh`. **Código feito a
   04/10/2026:** `mkd77.sh -R`, `immutable/build.sh`, `mklive.sh -A` com
   `immutable/accounts.sh` e `immutable/tools/mkupdate.sh`. Testado fora de um
   build real: o `mkupdate.sh` com uma ISO de ensaio (extração, manifesto,
   assinaturas, `rsync` para uma pasta local e todas as recusas); as contas
   com o xbps compilado a partir do código e o `useradd` real (o `base-files`
   fica como `.new-<versão>`, as contas existentes mantêm o número, as novas
   recebem o seguinte e a verificação falha quando um número muda). **Validado num build
   real do Plasma a 05/10/2026** (ver "Validação do lado do build das
   atualizações"): chave criada, dois builds, contas estáveis, `mkupdate.sh` e
   imagem com o `d77-update`, tudo PASS. Falta só o envio de teste para o
   SourceForge (passo 7 do runbook), com autorização. Acrescentado a 04/10/2026:
   retenção das últimas 3 versões no `mkupdate.sh` (decisão 12), feita e
   testada com uma pasta local como destino do `rsync` (versões antigas
   apagadas no destino e em `release-updates/`, ficheiros que não são versões
   preservados, `-n 0` mantém todas). O teste apanhou e corrigiu um erro: um
   `latest.json` novo com o mesmo tamanho e a mesma hora do anterior não era
   enviado pelo `rsync`, que agora compara o conteúdo (`--checksum`).
2. Novembro, lado da máquina: ~~limpezas no initramfs~~ (feitas e testadas em
   arranque real a 05/10/2026, ver "Problemas conhecidos", 1), ~~`grub.cfg` novo~~
   (tentativa única e "versão anterior", `77e00ba0`, testado em QEMU a 05/10/2026;
   a falha da gravação era da VM: ver "Problemas conhecidos", 10), ~~boot-ok~~
   (feito a 05/10/2026: `immutable/d77-boot-ok` e o serviço runit `d77-boot-ok`,
   26 testes em `immutable/tests/test-boot-ok.sh`; testado em QEMU com uma
   imagem nova em quatro casos: arranque normal sem mexer em nada; atualização
   confirmada e o arranque seguinte fica no slot novo; verificação falhada em
   `/etc/d77/check/required.d`, sem confirmação, com regresso ao slot anterior e
   `/run/d77/update-failed`; e `save_env` retirado do `grub.cfg`, com o boot-ok
   a apanhar o `d77_try` por apagar e a confirmar. Espera que o SDDM esteja
   ativo há 15 s seguidos; confirmado em bare metal Legacy BIOS a 05/10/2026,
   falta UEFI), ~~`d77-update` e notificação~~ (feitos a 05 e 06/10/2026, ver abaixo). **Adiantado a 05/10/2026:** `d77-update check`
   (`immutable/d77-update`), instalado na imagem com `/usr/share/d77/update.conf`
   (canal da imagem, `URL` por omissão
   `https://downloads.sourceforge.net/project/d77void/immutable`, `POLICY=stage`)
   e com a chave pública quando existir; o pacote `minisign` entrou na imagem.
   Descarrega o `latest.json` e a assinatura, verifica a assinatura e o
   comentário assinado (canal, versão e "latest", para recusar ficheiros
   assinados para outro canal ou como manifesto), o `schema`, a arquitetura e a
   variante, e compara com o `IMAGE_VERSION` em uso. Não toca em discos nem no
   GRUB. Testado em `immutable/tests/test-update.sh` com servidores locais
   (`file://`), incluindo ponta a ponta contra o que o `mkupdate.sh` publica.
   Por confirmar no SourceForge real: se o endereço `downloads.sourceforge.net`
   serve os ficheiros por redirecionamento para mirrors em HTTPS (o `curl` só
   aceita redirecionamentos HTTPS) e quanto tempo um `latest.json` novo demora a
   chegar aos mirrors; o passo de download terá de tolerar um `latest.json` que
   aponte para uma versão ainda não replicada.
   **`d77-update stage` feito a 05/10/2026** (como root; trancado com `flock`
   em `/run/d77/update.lock`). Só prepara quando o slot em uso é o confirmado
   (`d77_slot`) e não há `d77_trying`: o slot inativo é então a versão anterior,
   nunca o slot para onde se volta. Descarrega e verifica o manifesto assinado
   (comentário "manifest" e regras do "Manifesto de atualização"), apaga o
   manifesto do slot inativo (deixa de aparecer como "versão anterior"), liberta
   a imagem antiga só se faltar espaço (ficam sempre 256 MiB livres), descarrega
   a `root.sqfs` para `root.sqfs.<versão>.part` com retoma (`curl -C -`, desiste
   se o débito ficar abaixo de 1 KiB/s durante 2 minutos), verifica tamanho e
   SHA-256, monta-a só de leitura para tirar o kernel e o initramfs e confirmar
   que o `IMAGE_VERSION` de dentro é o anunciado, muda os nomes, escreve o
   manifesto em último lugar, grava `d77_try` e deixa `/run/d77/update-ready`.
   Uma versão preparada e ainda não arrancada é substituída por outra mais nova;
   correr outra vez sem novidades não volta a descarregar. 32 testes novos em
   `immutable/tests/test-update.sh` (imagem estragada, imagem cortada, retoma,
   manifesto assinado com nome de ficheiro ou versão errados, slot por confirmar,
   live). **Teste real de ponta a ponta em QEMU (05/10/2026):** numa instalação
   da `20261005.0`, o `stage` foi buscar ao SourceForge a `20261005.2` publicada
   (2,8 GB em 11 min 47 s por cabo, cerca de 4 MB/s, pelos redirecionamentos HTTPS
   para os mirrors); o arranque seguinte foi para o slot B com essa versão; como
   ela é anterior ao boot-ok, ninguém a confirmou, e o reboot seguinte voltou
   sozinho ao A, com o boot-ok a registar "slot B failed its trial" e a deixar
   `/run/d77/update-failed`. **Serviço e notificação feitos a 06/10/2026:** o serviço runit `d77-update`
   (`immutable/sv/d77-update/`) corre o `d77-update stage` 10 minutos depois do
   arranque e depois de 6 em 6 horas (30 minutos depois de uma falha, por
   exemplo sem rede), só num arranque normal de um slot instalado; o registo
   fica em `/var/log/d77-update`. O `/usr/libexec/d77-update-notify`, lançado
   pela sessão Plasma (`/etc/xdg/autostart/d77-update-notify.desktop`), vê a
   cada minuto o `/run/d77/update-ready` e o `/run/d77/update-failed` e mostra
   cada aviso uma vez por sessão com o `notify-send`: "Update ready" (normal,
   com a versão e o pedido para reiniciar) e "Update did not start" (crítico,
   fica no ecrã: voltou-se à versão anterior, nada se perdeu). 15 testes em
   `immutable/tests/test-notify.sh`. **Testado em QEMU (06/10/2026):** o serviço
   fez a primeira verificação 10 minutos depois do arranque e registou
   `available 20261005.2` (com `POLICY=check`); as duas notificações apareceram
   no Plasma. ~~Fica por fazer: com `POLICY=check` não há aviso de "há uma versão
   nova" (só fica no registo)~~ **feito a 12/10/2026:** o `stage` deixa
   `/run/d77/update-available` e o Plasma mostra "Update available" (fica no ecrã
   até ser fechado) com o comando para descarregar, `sudo d77-update stage --now`,
   que ignora o `POLICY=check`; testado nos testes rápidos, falta ver numa máquina
   real. Fica por fazer: reescrever o `grub.cfg` dos sistemas instalados
   antes do `grub.cfg` novo (para a Technology Preview não é preciso: todas as
   instalações já o têm).
   **Segunda publicação, `20261006.1` (06/10/2026, autorizada pelo Daniel):** a
   primeira versão com tudo o que as atualizações precisam do lado da máquina
   (boot-ok, `d77-update stage`, serviço de 6 em 6 horas, notificações, zram).
   Antes de publicar: `check-update-build.sh` com 8 PASS (versão, kernel,
   initramfs, contas iguais à semente) e arranque em QEMU (versão certa, zram
   ativo, `d77-boot-ok`, `d77-update` e `zramen` a correr). Envio em 5 min
   (~10 MB/s), `latest.json` em último lugar; a semente de contas não mudou.
   Verificado pelo endereço público: `d77-update check` numa `20261005.2`
   responde `available 20261006.1`, a assinatura do manifesto é válida e o
   SHA-256 publicado (`fb1f6661…db431f`) é o da imagem. **Primeira atualização real
   em hardware real (06/10/2026, Legacy BIOS):** a máquina de teste, com a
   `20261005.0` no slot B confirmado, correu o `d77-update stage` da pen,
   descarregou a `20261006.1` do SourceForge para o slot A, arrancou-a uma vez
   e o boot-ok confirmou o slot A 15 s depois de o SDDM arrancar (06:20:40 →
   06:20:55); `IMAGE_VERSION="20261006.1"`. A partir desta versão a máquina
   procura atualizações sozinha de 6 em 6 horas.
   **Decisão do Daniel (06/10/2026): versões semanais até janeiro** em vez de
   mensais, instaladas na máquina dele, para apanhar erros inesperados e
   fragilidades do próprio mecanismo (retoma de downloads, boot-ok, `/etc`
   persistente entre versões, contas, espaço). Com a retenção de 3 versões o
   SourceForge não acumula. Autorização permanente para publicar esse ciclo
   sem perguntar, só se todas as verificações passarem (ver `CLAUDE.md`).
   **Calendário:** domingo às 22:00, a partir de 11/10/2026, pelo
   `immutable/tools/weekly-release.sh` (serviço runit `d77-weekly-release` com
   `snooze` na máquina de build). Férias do Daniel de 25/10 a 02/11: a máquina
   de build fica desligada e não há versões a 25/10 e 01/11; no primeiro
   arranque depois disso o `snooze` faz uma (só uma) por o domingo ter falhado.
   As máquinas de teste saltam então várias versões de uma vez, o caso de um
   utilizador que passa semanas sem ligar o portátil. Ficam 11 versões semanais
   até janeiro, em vez de 13.
   **Revisto pelo Daniel (15/10/2026):** com a publicação pelo GitHub Actions
   há versões a 25/10 e 01/11, nas férias; as 13 versões semanais mantêm-se.
   O domingo é o ritmo normal, não um limite: pode haver versões a meio da
   semana quando for preciso, como a `20261015.1` (passagem para as duas
   chaves) ou uma correção de segurança (kernel ou aplicação da imagem com
   uma falha conhecida já corrigida no repositório do Void). Uma versão extra
   lança-se no GitHub (Actions → weekly → Run workflow, com "publish"), também
   pelo telemóvel; passa pelas mesmas verificações e só publica se todas
   passarem.
   **UEFI e coreboot em hardware real:** o Daniel vai arranjar um NovaCustom
   NV41 (Dasharo: coreboot com interface UEFI/edk2), que cobre os dois. Precisa
   do Secure Boot desligado (o GRUB não é assinado; um shim assinado fica para
   depois de janeiro). Não substitui o teste do T480s com Libreboot, onde o
   receio é o limite de tamanho do GRUB como payload da firmware.
3. Dezembro, testes de falha em VM (atualização correta; slot novo com
   initramfs estragado volta sozinho ao anterior; corte de energia a meio do
   download; assinatura errada recusada; UID alterado faz falhar o build),
   depois Z930 e T480s e a primeira publicação real.
   **Adiantado a 06/10/2026:** `immutable/tools/vm-failure-tests.sh` (corre com
   `sudo` e uma ISO, sem ninguém presente, ~17 min) instala a ISO num disco de
   teste, prepara cada caso a partir do host, arranca a VM em UEFI com NVRAM
   própria, desliga-a e lê no disco o que o sistema fez. Com a `20261006.1`:
   **ALL FAILURE TESTS PASSED** — (1) atualização correta arrancada uma vez e
   confirmada pelo boot-ok; (2) slot novo com initramfs estragado (o kernel não
   arranca; reset, como faria uma pessoa) volta sozinho ao slot confirmado, e o
   boot-ok regista "slot A failed its trial"; (3) o mesmo com a `root.sqfs`
   estragada (o initramfs não a consegue montar). Nota do teste: depois de um
   desligar a frio o `svlogd` arquiva o `current` anterior como `@….u`, por isso
   o registo lê-se inteiro e não só o `current`.
   **"UID alterado faz falhar o build":** não se consegue provocar num build
   real sem sabotar o próprio build. A semente põe o `passwd`/`group` da versão
   anterior na rootfs antes dos pacotes, e o Void nunca muda o número de uma
   conta que já existe; o `accounts_check` é a segunda defesa para o dia em que
   algo reescrever esses ficheiros. Fica coberto pelos testes de
   `immutable/tests/test-accounts.sh` e pelas duas publicações reais, que
   mantiveram as 15 contas.
   **Assinatura errada com o servidor real (06/10/2026): PASS.** Numa VM, com
   uma chave gerada na hora em `D77_KEY`, o `d77-update check` recusou o
   `latest.json` do SourceForge ("bad signature on latest.json", saída 1); com
   a chave da imagem respondeu `available 20261006.1`.
   **Corte de energia a meio do download (06/10/2026): PASS**, depois de duas
   correções encontradas pelo próprio teste:
   - **A máquina adormecia a meio do download.** O Plasma suspende por
     inatividade ao fim de ~15 minutos, e a VM ficou suspensa com 1 GB de
     2,8 GB. Correção: o `d77-update stage` volta a correr sob um inibidor do
     elogind (`elogind-inhibit --what=sleep:idle --mode=block`). Verificado em
     VM: o inibidor aparece na lista e `loginctl suspend` é recusado com
     "Operation inhibited by d77-update … Downloading a d77void system update".
     Fechar a tampa continua a suspender (`LidSwitchIgnoreInhibited=yes`, o
     valor por omissão do elogind).
   - **Um mirror cortou a ligação aos 782 MB** ("unexpected eof") e o `curl`
     não repetiu, porque o `--retry` simples só repete erros de tempo. Correção:
     `--retry 5 --retry-all-errors --retry-delay 10`, sempre com retoma (`-C -`).
   Com as duas correções, na ISO `20261006.0`: corte de energia ao fim de um
   minuto deixou só 21 MB em `root.sqfs.20261006.1.part`, sem manifesto e sem
   `d77_try`; o arranque seguinte foi o normal, e um `stage` novo retomou e
   terminou em 3 min 49 s por cabo (`staged 20261006.1`, SHA-256 certo,
   `d77_try=B`).
   **Versões semanais:** `immutable/tools/weekly-release.sh` (build, validação,
   `vm-failure-tests.sh`, publicação e verificação pelo endereço público; para
   no primeiro FAIL) e o serviço `immutable/tools/weekly-release-sv/` com o
   `snooze` (domingo às 22:00), para instalar na máquina de build.
   **Primeira versão semanal automática, `20261012.1` (12/10/2026):** o Acer
   estava desligado às 22:00 de domingo (11/10); ao ser ligado, o `snooze`
   arrancou a versão em atraso às 00:09, sem ninguém. Tudo PASS (check,
   build, check-build, os três casos do `vm-failure-tests.sh`, publicação e
   verificação pelo endereço público) e publicada às 01:27; o `latest.json`
   público diz `20261012.1`. A semente de contas não mudou (sem commit).
   Falta confirmar nas máquinas Legacy e NV41 o aviso "Update ready" (deve
   ficar no ecrã), o reinício para a `20261012.1` e o boot-ok.
   **NV41 na `20261012.1` (12/10/2026, horas de Portugal; os registos do
   `svlogd` estão em UTC, uma hora a menos):** às 9:24 o espelho do
   SourceForge cortou a ligação (`Recv failure: Connection reset by peer`) em
   todas as tentativas, com 608 MB já no `.part`. Um reinício às 9:33 levou o
   serviço à espera normal de 10 min; retomou dos 608 MB e acabou às 9:55
   (`staged 20261012.1`). Reiniciado às 10:34, o GRUB experimentou o slot A e
   o boot-ok confirmou-o 15 s depois do SDDM; `IMAGE_VERSION="20261012.1"`.
   Já na versão nova, o Firefox (Flatpak) atualizou-se pelo Flathub e tudo
   funcionou: as Flatpaks em `/var` persistente passaram intactas.
   No mesmo dia, o Daniel criou no NV41 uma caixa distrobox do Void
   (`ghcr.io/void-linux/void-glibc-full`) com `--home ~/boxes/Void` e
   `--unshare-process`: criada e a funcionar, primeiro uso do distrobox num
   sistema instalado (podman sem root, `crun`, `subuid`/`subgid` da imagem).
   Receitas no `README.md`, incluindo um ficheiro para o `distrobox assemble`.
   Entre a falha e a retoma o registo não mostrava tentativa nenhuma, o que
   fez parecer que estava parado. Correção: o `d77-update stage` escreve no
   registo, ao começar cada download, `downloading <versão>: <N> MiB` ou
   `resuming at <M> of <N> MiB`. Entra na próxima versão semanal.
   **O mesmo corte no Librebox (12/10/2026):** o primeiro download também
   acabou em "Connection reset by peer"; o SourceForge é lento (~500 KiB/s
   por cabo, contra ~5 MB/s do repositório do Void) e corta ligações longas.
   Correções, com o acordo do Daniel: o `d77-update` insiste 10 vezes com
   30 s de intervalo (cerca de 5 min) antes de desistir por 30 min, em vez de
   5 vezes com 10 s; o `mkupdate.sh -u` tenta o envio até 5 vezes, com 1 min
   de intervalo, e o `rsync` guarda o que já chegou numa pasta escondida
   (`--partial-dir`) para a tentativa seguinte só enviar o resto, com
   `--timeout=300` para uma ligação parada. Testado com o `rsync` real: envio
   cortado aos 85 MB, retomado a partir daí, ficheiro final igual. Entram na
   versão de domingo, 18/10 (o `mkupdate.sh` já no próximo envio). Ao domingo o Acer
   fica por cabo e ligado à corrente.
   **Versão semanal no GitHub Actions (15/10/2026):** para as versões saírem
   sem depender do Acer ligado (férias ou doença do Daniel), o workflow
   `.github/workflows/weekly.yml` corre o `weekly-release.sh` num contentor
   Void privilegiado (`immutable/tools/ci-weekly.sh`) numa máquina do GitHub.
   O disco tem 72 GB, mas só 13 GB livres; apagar as ferramentas que não
   usamos (Android, .NET, …) deixa 45 GB, e no fim sobram 33 GB. Nada fica
   entre corridas: a máquina é destruída, e só os registos ficam como
   artefacto. Primeira corrida, à mão e sem publicar (`-n`), 52 min no total:
   tudo PASS (check, build em 36 min, check-build, os três casos do
   `vm-failure-tests.sh` com KVM em 12 min). Cabe nos 2000 min/mês grátis de
   um repositório privado. Para publicar faltam dois segredos no GitHub:
   - uma chave SSH do SourceForge só para o GitHub, que o Daniel junta à
     conta;
   - uma **segunda chave de assinatura**, só para o GitHub. Decisão do Daniel:
     ficam as duas ativas, de reserva uma da outra. O `d77-update` passa a
     aceitar mais de uma chave pública, e uma versão assinada pelo Acer leva
     a nova às máquinas instaladas, sem lhes mexer à mão.
   **Chaves criadas pelo Daniel (15/10/2026):** `d77void-update-ci` (minisign,
   pública em `immutable/keys/d77void-update-ci.pub`) e `~/.ssh/d77void-ci`
   (SSH, juntada à conta do SourceForge), ambas nos segredos do repositório
   (`D77_UPDATE_KEY`, `SF_SSH_KEY`). O `d77-update` aceita qualquer chave da
   lista (`D77_KEY`); a imagem leva as duas. As chaves do SourceForge
   (`frs.sourceforge.net`) ficam fixadas em
   `immutable/keys/sourceforge-known_hosts`. **Transição:** a versão de
   domingo, 18/10, publicada pelo Acer e assinada com a chave antiga, leva a chave
   nova às máquinas; só depois de ela estar no NV41, no Librebox e no T480s
   o GitHub publica (uma máquina que fique numa versão anterior recusa as
   versões do GitHub e tem de receber uma do Acer).
   **Passagem antecipada (15/10/2026, ideia do Daniel):** em vez de esperar
   pelo domingo, o Acer publicou logo a `20261015.1` com a chave antiga (tudo
   PASS; build em 12 min com a cache, envio de 2,8 GB em 4 min a ~12 MB/s,
   já por cabo direto ao router a 1 Gb/s; a `20261005.2` saiu pela regra das
   3). A imagem leva as duas chaves públicas. O GitHub publica sozinho a
   partir de domingo, 18/10, às 22:00 UTC (23:00 em Portugal até 25/10, 22:00
   depois), e o serviço semanal do Acer fica desligado
   (`/etc/sv/d77-weekly-release` instalado, sem ligação em `/var/service`),
   de reserva.
   **Segunda corrida no GitHub (15/10/2026):** as duas chaves passaram
   (assinatura confere com a pública, a SSH entra no SourceForge), o build e
   o check-build também; o `vm-failure-tests.sh` falhou porque
   `/dev/loop0p1` ainda não existia quando o `mkfs.vfat` correu (contentor
   sem udev; na primeira corrida calhou a tempo). Correção: `loop_parts` no
   `mkslotdisk.sh` e no `vm-failure-tests.sh` espera pelos nós das partições
   e, se não aparecerem, cria-os a partir do `/sys`. Testado no Acer com os
   nós apagados de propósito: recriados, `mkfs` funcionou. **Terceira corrida
   (15/10/2026), com a correção:** tudo PASS em 50 min (as duas chaves,
   check, build, check-build e os três casos do `vm-failure-tests.sh`), sem
   publicar. O GitHub fica pronto para publicar no domingo, 18/10. Regra das 3 atualizações igual (o mesmo `mkupdate.sh`). A ISO
   completa (só a mais recente) entra quando houver autorização para a
   publicar.
   **Primeiro domingo agendado (18/10/2026):** mais de uma hora depois da
   hora marcada, o GitHub ainda não tinha começado a corrida agendada, nem a
   tinha em fila. O workflow estava ativo e no
   `main`. O GitHub atrasa as corridas agendadas, e às vezes salta-as, quando
   há muita carga, sobretudo à hora certa (minuto :00).
   **Decisão do Daniel (18/10/2026): a versão semanal passa para segunda-feira
   de madrugada** (a hora exata fica só no `weekly.yml`), fora da hora certa e
   quando há menos carga na Europa e nos EUA. A versão leva a data de
   segunda-feira. O serviço do Acer, de reserva e desligado, fica com o
   domingo à noite.
   **Segunda-feira, 19/10/2026: nenhuma corrida agendada, e a corrida manual
   não publicou.** A corrida manual (06:08 UTC) foi lançada sem a caixa
   "publish": tudo PASS (as duas chaves, build em 34 min, check-build, os três
   casos do `vm-failure-tests.sh`) e terminou em "Not published (-n)", como
   deve. As corridas agendadas nunca chegaram a existir no repositório. O
   `srcpkgs-d77`, também na organização e com horário às 04:00 UTC, começou
   sempre entre as 04:25 e as 15:49 UTC: no plano gratuito o GitHub atrasa as
   corridas agendadas horas a fio, ou salta-as. A de domingo ainda estaria em
   fila quando o horário foi mudado (23:28 UTC), o que a tirou da fila.
   **Correção:** três horários de reserva (segunda às 03:18 e às 15:18 UTC,
   terça às 03:18 UTC). Uma corrida agendada só publica se a versão publicada
   tiver pelo menos 4 dias (`D77_MIN_DAYS=4`, `recent_release` no
   `weekly-release.sh`, com testes), por isso publica a primeira a correr e as
   outras param logo (alguns minutos de máquina). Uma corrida manual com
   "publish" publica sempre.
   **Hora certa com o cron-job.org (decisão do Daniel, 19/10/2026):** as
   corridas lançadas por pedido (`workflow_dispatch`) arrancam logo; as
   agendadas não. Uma tarefa gratuita no cron-job.org, conta do Daniel, faz
   todas as segundas às 03:18 UTC o pedido à API do GitHub com
   `publish=true` e `min_days=4` (entrada nova do workflow, a mesma regra
   dos 4 dias). A chave é uma "fine-grained" do Daniel só para o
   `d77-immutable` e só "Actions: read and write"; tem prazo, e quando
   expirar troca-se no cron-job.org. Os três horários do GitHub ficam de
   reserva.
   **Resultados (19/10/2026):** a `20261019.1` foi publicada pelo GitHub
   (lançada à mão com "publish", 08:14–09:08 UTC, tudo PASS), a primeira
   assinada com a chave do GitHub. A corrida agendada das 03:18 UTC chegou
   às 08:58 UTC (5h40 de atraso) e parou com "SKIPPED: 20261019.1 was
   published 0 day(s) ago". O "Test run" do cron-job.org teve resposta 204 e
   a corrida apareceu, mas o GitHub cancelou-a ainda em espera quando chegou
   a agendada (no grupo `concurrency` só fica uma corrida em espera, a mais
   recente). O mesmo pedido repetido (`publish=true`, `min_days=4`) arrancou
   logo e parou em 4 min com "SKIPPED".
   **Resultado (22/10/2026):** o NV41, o Librebox e o T480s atualizaram para
   a `20261019.1` sem problemas (Daniel): a chave do GitHub é aceite nas
   máquinas reais.
   **Resultados até 09/11/2026:** o pedido do cron-job.org às 03:18 UTC publicou
   todas as segundas (`20261026.1`, `20261102.1`, `20261109.1`, a de 09/11
   pronta às 04:07 de Lisboa); as corridas agendadas chegaram com 5 a 8 horas
   de atraso e pararam todas com "SKIPPED". A `20261109.1` entrou no NV41,
   no Librebox e no T480s sem problemas (Daniel, 09/11/2026).

#### Deltas (medição e implementação, 12/11/2026)

Pergunta do Daniel: dá para descarregar menos em cada atualização sem mexer nos slots? Medido com as três
versões publicadas (`20261026.1`, `20261102.1`, `20261109.1`, descarregadas do SourceForge e conferidas pelo
SHA-256 dos manifestos), num contentor, sem build nem máquina real.

- **A imagem nova é ~90% igual à anterior, byte a byte**, tal como o build a produz hoje (xz, blocos de
  128 KiB): 2452 de 2713 MiB da `20261109.1` existem na `20261102.1`. Não é preciso mudar o build.
- **Delta real com o `xdelta3`** (existe no Void, 3.1.0): `20261102.1` → `20261109.1` **255 MiB** em vez de
  2713 MiB; `20261026.1` → `20261102.1` 282 MiB; salto de duas versões (`20261026.1` → `20261109.1`) 307 MiB.
  Gerar: 45 s. Aplicar: 7 s e 92 MB de RAM (num disco rápido), com o resultado igual byte a byte à `root.sqfs`
  publicada. O `rdiff` (librsync) dá o mesmo (261 MiB).
- **De onde vêm os ~255 MiB:** quase tudo do kernel, que mudou nas três semanas (6.18.58 → .60 → .62):
  módulos 160 MiB, initramfs 96 MiB e `vmlinuz` 14 MiB, já comprimidos. O resto dos pacotes dessa semana
  (cups, gtk4, fontconfig, Xwayland, …) são 18 MiB. Os ficheiros alterados, sozinhos, comprimem para 291 MiB:
  o delta por blocos já está no mínimo, e uma solução por ficheiros (ostree, camadas) não descarregaria menos.
- **`zstd --patch-from` (a ideia registada acima) não serve:** recusa ficheiros de referência acima de 2 GB
  (testado, sai com erro) e pediria 2 GB de RAM na máquina. `casync`/`desync` não existem no Void; o `zsync`
  do Void (0.6.2) não fala HTTPS, que o SourceForge e o `d77-update` exigem.
- **Decisão do Daniel (12/11/2026): fazer já**, antes de janeiro, com uma condição: sem um extra grande no
  SourceForge. Por isso os deltas ficam **só na versão mais recente** (as máquinas só atualizam para essa): o
  extra é fixo, 2 deltas, ~0,6 GB no total, e não cresce com as versões guardadas.
- **Feito (12/11/2026):**
  - Publicação (`mkupdate.sh`, opção `-D`, por omissão 2): para cada uma das 2 versões anteriores publicadas,
    vai buscar a imagem (à pasta `release-updates/` ou, se lá não estiver, ao SourceForge por `rsync`),
    confere-a pelo SHA-256 do manifesto dela, gera `delta-<versão>.xd3`, aplica-o para confirmar que dá a
    imagem nova e lista-o no manifesto assinado (`deltas`: `from`, `name`, `size`, `sha256`). Um delta que
    não se consiga fazer, que não reconstrua a imagem ou que passe de metade dela fica de fora com um aviso:
    a versão é publicada na mesma. Depois de publicar, apaga os deltas das versões anteriores (no servidor
    e em `release-updates/`). O resumo semanal ganha uma linha: `PASS  deltas from …` ou `WARN  no deltas`.
  - Máquina (`d77-update stage`): se o manifesto listar um delta a partir da versão em uso e não houver já um
    download da imagem inteira a meio, descarrega o delta (mesma retoma), reconstrói a imagem nova no slot
    inativo com o `xdelta3`, lendo a do slot em uso (nunca escreve nela), e confere tamanho e SHA-256 do
    manifesto assinado. Daí em diante é o caminho de sempre. Delta que já não está no servidor, sem espaço,
    estragado ou que dê outra imagem: descarrega a imagem inteira, na mesma corrida; um delta que falhou
    fica marcado (`delta.<versão>.failed`) para não ser tentado outra vez.
  - Imagem: entra o `xdelta3` (`mkd77.sh`); o `check-update-build.sh` falha se faltar.
  - Não muda: slots, GRUB, boot-ok, arranque, instalador, rollback, formato da imagem, `schema: 1`.
- **Testado (12/11/2026):** `check.sh` com 69 verificações novas (delta publicado, listado e exato; atualização
  por delta; retoma; máquina sem delta; download inteiro já a meio; imagem em uso diferente da publicada; delta
  desaparecido, estragado; delta e imagem estragados, nada fica para arrancar; 2 versões atrás; deltas antigos
  apagados; imagem anterior estragada na publicação). **À escala real, num contentor,** com a `20261102.1` e a
  `20261109.1` publicadas: o `mkupdate.sh` gerou o delta de 255 MiB (62 s ao todo) e o `d77-update stage`
  reconstruiu no slot B a `20261109.1` igual byte a byte (9 s, com o delta lido do disco), sem tocar no slot A.
  Repetido com o script tal e qual (root, `set -e`, montagem real da imagem): por delta e por imagem inteira,
  os dois com o slot B igual à imagem publicada. Foi este ensaio que encontrou o problema 16.
  O pedido de 1 byte que o cliente faz antes do delta foi experimentado no SourceForge real (206 para um
  ficheiro que existe, 404 para um que não).
- **Por testar:** um build real com o `xdelta3` na imagem; a publicação pelo GitHub Actions (ir buscar as 2
  imagens anteriores ao SourceForge por `rsync`, ~6 GB; se falhar, a versão sai sem deltas e o resumo diz
  `WARN`); a limpeza dos deltas antigos no `rsync` 3.1.4 do SourceForge (testada só com o `rsync` local);
  uma atualização por delta numa máquina real, por rede. **Calendário natural:** a primeira versão semanal
  com este código já publica deltas, que as máquinas (ainda com o `d77-update` antigo) ignoram, e é
  descarregada inteira; a seguinte é a primeira que as três máquinas recebem por delta.
- **Primeira publicação com deltas, `20261112.1` (12/11/2026, corrida manual com "publish" a pedido do Daniel,
  GitHub Actions, 12:40–13:40 UTC, tudo PASS):** o manifesto assinado (chave do GitHub) lista dois deltas, a partir
  da `20261109.1` (263 MiB) e da `20261102.1` (293 MiB); os dois estão no SourceForge e o SHA-256 de cada um é o
  do manifesto. A ida buscar as duas imagens anteriores ao SourceForge por `rsync` funcionou no GitHub. A
  `20261026.1` saiu pela regra das 3, e as versões `20261109.1` e `20261102.1` ficaram só com a imagem
  (o delta que a `20261109.1` guardava, `delta-20261102.1.xd3`, foi apagado: 404; a limpeza no `rsync` 3.1.4
  do SourceForge funciona). Os 3 manifestos públicos continuam a ser aceites pelo formato (`deltas: []` nos
  antigos). Por ver: a primeira atualização por delta numa máquina real (a `20261116.1`, depois de as máquinas
  passarem à `20261112.1` com o empurrão do problema 16).
- **Primeira atualização por delta numa máquina real (16/11/2026, T480s, Daniel):** a `20261116.1` (publicada às
  04:17 UTC, a corrida de segunda do cron-job.org) traz deltas a partir da `20261112.1` (115 MiB) e da
  `20261109.1` (325 MiB), contra 2715 MiB da imagem inteira. No T480s, com `sudo d77-update stage` às ~10:04 de
  Lisboa, o ecrã mostra `downloading 20261116.1: delta from 20261112.1, 115 MiB instead of 2715 MiB`,
  `rebuilding the image from 20261112.1` e `staged 20261116.1`: **4,2% do download**, num disco por USB.
  **Reiniciado (16/11/2026):** `IMAGE_VERSION="20261116.1"`, ou seja, a imagem reconstruída por delta arrancou
  numa máquina real. O `stage` foi corrido à mão, por isso as linhas do delta não estão em
  `/var/log/d77-update/current` (só o serviço escreve lá): os tempos de cada fase ficam por medir até uma
  atualização apanhada pelo serviço. O registo do T480s dá a referência da imagem inteira, de download
  até `staged`: `20261019.1` 26 min, `20261102.1` 62 min, `20261109.1` 13 min (os mirrors variam muito).
  **Confirmado pelo boot-ok (16/11/2026, registo do T480s, UTC = hora de Lisboa em novembro):** `10:02:46 slot A
  is the confirmed slot` (o arranque em que correu o `stage`), `10:08:01 slot B on trial, waiting for SDDM` e
  `10:08:16 slot B confirmed`, 15 s depois, como previsto. **Tempo do delta no T480s (disco por USB):** o
  boot-ok do slot A é das 10:02:46 e o ecrã do `stage` já mostrava `staged` com o relógio nas 10:04, portanto
  escrever o comando, a password, o download de 115 MiB, a reconstrução e a verificação couberam em menos de
  2 min 15 s (limite superior; o relógio só mostra minutos). A reconstrução propriamente dita ficará medida
  na primeira atualização apanhada pelo serviço, que a regista com a hora.
  **O aviso "Update ready" apareceu no T480s (16/11/2026, Daniel)** depois do `stage` corrido à mão: o
  notificador vê `/run/d77/update-ready`, que qualquer `stage` bem-sucedido escreve, por isso é o mesmo caminho
  do serviço. Era o que faltava a 12/11 (problema 16). 
  **Primeira atualização por delta apanhada pelo serviço (16/11/2026, Librebox LT1000, registo do
  `d77-update`):** `10:05:45 downloading 20261116.1: delta from 20261112.1, 115 MiB instead of 2715 MiB`,
  `10:07:02 rebuilding the image from 20261112.1`, `10:07:24 staged 20261116.1`, com o aviso "Update ready" no
  ecrã. **Download do delta 77 s (~1,5 MiB/s); reconstrução, verificação e preparação do slot 22 s; total 1 min
  39 s.** Na mesma máquina a imagem inteira levou 37 min (`20261019.1`), 3 h 17 min com cortes (`20261102.1`) e
  46 min (`20261109.1`): 20 a 120 vezes mais depressa. O serviço chegou 1 h 48 min depois de a versão ser
  publicada (04:17 UTC), dentro do ciclo de 6 horas. **O Librebox reiniciou na `20261116.1` e o boot-ok
  confirmou-a (16/11/2026): `10:21:34 slot B on trial, waiting for SDDM`, `10:21:49 slot B confirmed`.** O
  arranque anterior foi às 09:55:35 e o download começou às 10:05:45, ~10 min depois: a `20261112.1` ainda tinha
  a espera antiga, por isso os 3 minutos novos (que chegaram na `20261116.1`) ainda não foram observados; vê-se
  no próximo arranque do Librebox ou do T480s com uma versão nova à espera (a `20261123.1`).
  **Estado das três máquinas (18/11/2026):** T480s, Librebox e NV41 na `20261116.1`, todas no slot confirmado.
  O NV41 (fotografia do Daniel, `IMAGE_VERSION="20261116.1"`, boot-ok com `slot A is the confirmed slot` a
  16/11 22:25, 22:27 e 18/11 13:20) passou da `20261109.1` com o empurrão. Todas recebem a `20261123.1` por delta.
  A página `slots-ab.md` do `immutable-docs` perdeu a frase "não verificado numa instalação real".
- **Primeira versão sem `kmail` e com a janela nova, `20261123.1` (23/11/2026):** publicada às 04:18 UTC pelo
  cron-job.org. A imagem tem **2599 MiB** (menos 116 MiB que a `20261116.1`, os 118 MiB comprimidos previstos
  para o `kmail`). Deltas: **345 MiB** a partir da `20261116.1` e **390 MiB** a partir da `20261112.1`, ou seja,
  **a janela de 512 MiB funcionou em produção**: com a de 64 MiB a remoção teria dado ~2,4 GB e o `mkupdate.sh`
  deitaria o delta fora. A retenção funcionou: a `20261109.1` já não está no servidor e o
  `delta-20261112.1.xd3` da `20261116.1` foi apagado. **T480s, apanhada pelo serviço (registo do `d77-update`):**
  `10:06:19 delta from 20261116.1, 345 MiB instead of 2599 MiB`, `10:06:51 rebuilding the image`, `10:07:17
  staged 20261123.1`: download 32 s (~11 MiB/s), reconstrução, verificação e preparação do slot 26 s, **total
  58 s**. Por ver: o reinício e a confirmação pelo boot-ok, `command -v kmail` sem resultado, e a hora do
  arranque para confirmar os 3 minutos (o registo do boot-ok dá a hora do arranque).
- **Caso 4 do `vm-failure-tests.sh` (12/11/2026):** o `d77-update` da
  própria imagem, dentro da VM, atualiza por delta e o slot reconstruído arranca e é confirmado. O servidor é
  local, na partição d77 (`file://`, chave de teste, que só esse serviço aceita); a imagem diz ser de uma versão
  antiga (`20200101.1`) e o servidor não tem `root.sqfs`, só um delta a partir dela: se o delta não for usado,
  o caso falha. O delta é entre duas imagens iguais (a do slot em uso), por isso é minúsculo e o caso é rápido
  (+5 min no total); o que prova é a integração na imagem real (o `d77-update` e o `xdelta3` que lá estão,
  montagens, troca de slot), não o tamanho. Corre depois do caso 3, por isso também repara o slot A que o
  caso 3 deixou estragado. Peças em `immutable/tools/vm-delta-case.sh`; `immutable/tests/test-vmdelta.sh` corre
  o servidor e o lado da máquina com o `d77-update` verdadeiro numa imagem pequena (20 verificações, sem VM).
  **Validado numa VM com uma ISO real (12/11/2026):** a corrida do GitHub sem "publish", a partir do ramo
  (commit `b38242b`, build de 37 min, `vm-failure-tests` de 20 min, contra os ~12 min dos três casos antigos):
  `PASS check`, `PASS build`, `PASS check-build`, `PASS vm-failure-tests`, `Not published (-n)`. O script só
  sai com sucesso se todas as verificações dos quatro casos passarem; as linhas de cada verificação e o
  `delta-test.log` estão no artefacto `weekly-logs`, que esta sessão não consegue descarregar; o Daniel colou
  o `vm-failure-tests.log`: **o caso 4 passou as 8 verificações** (o `d77-update` da VM terminou com
  `staged 20261112.2`, "delta from 20200101.1" e "rebuilding the image", `exit=0`; a imagem do slot A igual à
  publicada, manifesto escrito, `d77_try=A`, o slot A reconstruído arrancou e o boot-ok confirmou-o). **Tempo
  dentro da VM (KVM, disco virtio): 38 s** entre o início do `stage` e o fim (reconstruir, confirmar o
  SHA-256 de 2714 MiB, montar, tirar o kernel, gravar), com o delta lido do disco; é a medida mais próxima de
  uma máquina real que temos até ao T480s. A linha do registo diz "0 MiB instead of 2714 MiB" porque o delta
  deste caso tem poucos bytes (duas imagens iguais). A primeira corrida (`28b2c11`) tinha
  falhado antes, no build, por um timeout do SourceForge; a segunda já levava a repetição do build, que não
  chegou a ser precisa (não há linha `RETRY` no resumo). Passou ao `main` com o aval do Daniel.
- **Janela do `xdelta3` (18/11/2026): defeito dos deltas publicados, corrigido.** O `xdelta3` só procura
  correspondências numa janela de 64 MiB da imagem antiga à volta de onde está. Se um pacote cresce ou encolhe
  mais do que isso, o resto da imagem desloca-se para fora da janela e o delta fica quase do tamanho da imagem:
  o `mkupdate.sh` deita-o fora (passa de metade) e todas as máquinas descarregam a imagem inteira. Medido sobre
  a `20261116.1` publicada, à qual se tiraram 118 MiB comprimidos de pacotes (simulação): delta de **2414 MiB**
  com a janela de 64 MiB e de **37 MiB** com `-B 256`, `-B 512` ou `-B 1024` (MiB), todos a reconstruir a
  imagem exatamente. O descodificador aplica-os sem opção nenhuma, em 2 s e com ~85 MB de RAM; o codificador usa
  0,3 a 1,2 GB (no GitHub há 16 GB). Até agora os deltas foram bons porque as semanas mexeram no mesmo sítio
  (kernel, módulos); uma semana com um pacote grande a mudar de tamanho teria dado imagem inteira sem aviso.
  **Correção (`mkupdate.sh`, `make_xdelta`):** `-B 536870912` (512 MiB, `D77_DELTA_WINDOW`).
  **Compatibilidade com o `xdelta3` 3.1.0 da imagem** (a que descodifica no cliente): o ensaio local usou a
  3.0.11 do Ubuntu; compilar a 3.1.0 a partir do código-fonte descarregado foi recusado pelo ambiente e não se
  contornou. `immutable/tools/check-xdelta-window.sh` (PASS/FAIL, 23 s) faz um ficheiro de 160 MiB e outro com
  80 MiB inseridos a meio, exige delta ≤ 90 MiB (janela de omissão: 116 MiB; 512 MiB: 80) e que o `xdelta3 -d`
  sem opções o reconstrua; o `weekly-release.sh` corre-o antes do build, no contentor Void, com a mesma versão
  da imagem, e uma versão não é publicada se falhar. Clientes já instalados descodificam sem `-B` (é o que o
  `d77-update` faz); se falhasse, o recurso é a imagem inteira, como sempre.
  **Verificado no contentor Void (18/11/2026, corrida do GitHub sem "publish" 44277507213):** `PASS
  xdelta-window` em 19 s com o `xdelta3` 3.1.0, a versão da imagem: a janela grande é aceite e o `xdelta3 -d`
  sem opções reconstrói o ficheiro. A mesma corrida passou o build, o `check-build` e os 4 casos de VM.
- **Tempos do serviço (decisão do Daniel, 12/11/2026):** a primeira verificação passa de 10 para **3 minutos**
  depois do arranque e o recomeço depois de uma falha de 30 para **10 minutos** (`sv/d77-update/run`; o intervalo
  normal de 6 horas fica). Os 10 minutos nunca tiveram uma razão medida: o comentário dizia só "esperar que a
  sessão e a rede assentem". Dois motivos para não ir a zero: a rede (Wi-Fi ainda por ligar) e o `d77-boot-ok`, que
  só confirma um slot em experiência 15 s depois do SDDM, e o `stage` recusa-se a correr antes disso; com o
  recomeço em 10 minutos, uma tentativa cedo demais custa pouco. Com os deltas, o atraso passou a ser a maior parte
  do tempo até ao aviso "Update ready". Testado só no `check.sh` (o texto do serviço); por ver numa máquina real
  (registo do `d77-update`: a primeira linha deve aparecer ~3 min depois do arranque). Chega às máquinas com a
  primeira versão que o traga e se veja na atualização seguinte.
- **Corrida sem "publish" do caso 4 falhou no build (12/11/2026, 13:58 UTC):** o `build.log` termina com
  `failed to download calamares-3.4.3_1 signature from …/d77void-repo: Connection timed out` e
  `Failed to install live-only packages`: o SourceForge deixou a ligação expirar a meio da instalação dos
  pacotes da camada live, e o `xbps` não repete. Não era do código (o mesmo código tinha construído a
  `20261112.1` de manhã). **Correção (decisão do Daniel, 12/11/2026):** o `weekly-release.sh` repete o
  **build** uma só vez, ao fim de 60 s, quando o fim do log mostra um erro de rede (timeout, ligação reposta,
  DNS, rede inalcançável, ligação recusada); o primeiro log fica em `build-1.log` e o resumo diz `RETRY build:
  network error (…)` e depois `PASS  build (second try)`. Nenhum outro passo repete, e um erro que não seja de
  rede falha logo, como antes. 23 verificações novas em `test-weekly.sh` (o fim do log, o que não conta, uma
  só repetição, o log da primeira tentativa). **Por ver num build real:** a segunda tentativa começa na mesma
  pasta de trabalho; se sobrar estado da primeira, falha e o resumo diz FAIL como hoje.
 descarrega a imagem inteira, como sempre. Um delta a partir de
  uma versão mais antiga (por exemplo de há um mês) é possível, mas obriga a guardar essa imagem; por decidir.
- **Limites da medição:** três semanas calmas (sem Qt, KDE ou mesa novos); numa semana dessas o delta será
  bem maior, por medir. Aplicar o delta num disco lento (HDD, SSD por USB) não foi medido. Quem ficar mais de
  2 versões para trás descarrega a imagem inteira.
- **Reparado pelo caminho:** a imagem leva `/var/lib/mysql` criado no build (o `ib_logfile0` tem 96 MiB de
  zeros); não pesa no download, mas muda em cada build.

#### Camadas de desktop (primeiro passo depois de janeiro, 04/10/2026)

Com dois desktops (Plasma e Niri com DMS), imagens inteiras obrigam a
construir e publicar todos os meses duas imagens quase iguais (cerca de 2,7 GiB
cada no caso do Plasma), quase metade em duplicado no SourceForge. A
alternativa é uma base imutável partilhada com uma camada imutável por desktop.

**O mecanismo já existe.** A camada exclusiva da live (`live-layer.sqfs`) é
montada pelo dracut como segundo lower só de leitura por cima da `root.sqfs`, e
o build gera-a instalando pacotes num overlay sobre a rootfs. Foi validada em
QEMU e em hardware real. O `systemd-sysext` (usado pelo Flatcar) segue a mesma
ideia: extensões montadas por cima do `/usr` que declaram para que versão do
sistema foram feitas e só são aceites se coincidir.

**Limites no Void (rolling):**

- **Bibliotecas:** os desktops ligam-se a centenas de bibliotecas da base (Qt,
  mesa, ICU, ffmpeg, openssl, pipewire) que mudam de soname com frequência. Uma
  camada construída sobre uma base pode deixar de funcionar sobre a seguinte.
- **Ficheiros inteiros que tapam a base:** ao instalar o desktop por cima da
  base, ficam na camada cópias inteiras de `ld.so.cache`, caches de MIME,
  ícones, fontes e esquemas do GLib, `passwd`, `group` e a base de dados do
  XBPS. Com uma base nova, essas cópias antigas tapam as novas, e não podem ser
  regeneradas no arranque porque o `/usr` é só de leitura.

Por isso base e camadas são sempre **construídas e validadas em par**, no
mesmo build e a partir do mesmo estado dos repositórios. Uma camada que fique
meses sem mudar só seria possível congelando a base.

**Desenho:**

- Um build produz `base.sqfs` e uma camada por desktop (`plasma.sqfs`,
  `niri-dms.sqfs`). Tudo o que os desktops partilham (Qt6, mesa, pipewire,
  NetworkManager, Flatpak, locales) vai para a base.
- Um `schema: 2` do manifesto lista a base e a camada; cada camada declara a
  versão da base para que foi feita e o cliente recusa combinações que não
  coincidam. O slot A/B, o GRUB e o boot-ok mantêm-se.
- O cliente descarrega só a base e a camada do seu desktop, e não descarrega
  ficheiros com o mesmo SHA-256 que já tem. Na prática a camada muda quase
  sempre que a base muda: o download de cada utilizador fica parecido com uma
  imagem inteira.
- Uma só ISO com a base e as camadas; o Calamares pergunta que desktop
  instalar.
- **Candidata a camada própria (Daniel, 12/10/2026):** o ecossistema d77, algo
  como **wasp + qsd77 + utumno ou quickshell-d77** (a escolher quando chegar a
  altura). Os componentes vêm do repositório d77 e ficam em `/usr`, só de
  leitura: atualizam-se com a imagem e as definições do utilizador (`~/.config`)
  persistem. Para desenvolver, corre-se o clone do git a partir da home (ou um
  build em `~/.local`, ou num distrobox), sem tocar na imagem. É a resposta ao
  problema 8 (deploy manual).

**Estimativa do tamanho da base e da camada Plasma (18/11/2026, sem build, sobre a `20261116.1` publicada).**
Separação feita pela base de dados de pacotes do `xbps` que vai dentro da imagem (966 pacotes, 87 instalados à
mão): "base" é tudo o que se alcança a partir dos pacotes que não são do desktop; "camada" é o que só o Plasma
puxa (319 pacotes, 2442 MiB instalados; `kde-plasma`, `kde-baseapps`, `kmail`, `discover`, `sddm`, `ark`,
`gwenview`, `haruna`, `okular`, `spectacle`, `yakuake`, `qt5-graphicaleffects` como raízes). Tamanhos
**comprimidos** medidos com o mesmo `mksquashfs` (xz) do build, sobre os ficheiros desses pacotes:
- **Camada Plasma: 600 a 939 MiB** (22 a 35% dos 2715 MiB da imagem). O limite alto é tudo o que só o Plasma
  puxa; o baixo só os pacotes com nome KDE/Plasma (`kf6*`, `plasma*`, `kde*`, `breeze*`, `akonadi`, `mariadb`,
  `sddm`, …), isto é, com o Qt6 (335 MiB instalados), fontes e o resto genérico na base, como o plano prevê.
- **Base: 1776 a 2115 MiB** (65 a 78%). O limite realista é o baixo da camada, porque um segundo desktop
  (Niri com DMS) também precisa do Qt6.
- **Poupança de uma segunda variante com camadas, em vez de dois canais:** uma base por versão, ou seja, cerca
  de 1,8 a 2,1 GB por versão guardada, 5,3 a 6,3 GB nas 3 versões, de ~16 GB para ~10 GB (mais 3 camadas do
  segundo desktop, por medir). No cliente quase nada muda: nas semanas calmas o delta é quase todo da base
  (kernel, módulos, initramfs: 255 MiB entre `20261102.1` e `20261109.1`, dos quais só ~18 MiB eram pacotes).
- **Por medir:** a camada do Niri/DMS; o tempo de build com base partilhada; pacotes sem dono (`/etc`, skel,
  initramfs) estão na base. A subdivisão por pacote do `xbps` é uma aproximação (a compressão de subconjuntos
  perde partilha de blocos, para cima).
- **Medido (18/11/2026) o que poupariam o `kmail` e os wallpapers do Plasma, sobre a mesma imagem:** sem o
  `kmail` saem 41 pacotes (`mariadb` 361 MiB, `kmail` 24, `kf6-akonadi` 17, `kdepim-runtime` 16, `messagelib` 14,
  …): 511 MiB extraídos, **118 MiB comprimidos**. O `plasma-workspace-wallpapers` (necessário ao meta-pacote
  `kde-plasma`, por isso só se tira à mão no build) são 256 MiB extraídos e **254 MiB comprimidos**: são imagens
  já comprimidas. **Juntos: 767 MiB instalados mas só 372 MiB comprimidos**, 14% dos 2715 MiB (a imagem
  passaria a ~2343 MiB). Os "quase 600 MB" são tamanho instalado (361 + 255 MiB); no download e no servidor
  contam os 372 MiB. **Não mexe nos deltas semanais**: estes pacotes quase não mudam, por isso só se nota na
  imagem inteira (instalação, máquinas atrasadas, ISO), no servidor (3 × 372 MiB) e no disco (767 MiB por slot).
  **Geary em vez do `kmail`:** o `geary` precisa de 16 bibliotecas GTK/GNOME que a imagem não tem
  (`libwebkit2gtk41`, `gcr`, `gmime3`, `libgee08`, `gnome-online-accounts`, `folks`, `gspell`, `enchant2`,
  `ytnef`, `libhandy1`, `libpeas`, `gsound`, `libstemmer`, `gnome-keyring`, `appstream-glib`, …) e o motor web
  do GTK costuma ser das maiores; por medir (o índice do Void está bloqueado nesta sessão), e comeria parte da
  poupança. Alternativa a avaliar, como o Firefox: o cliente de correio em Flatpak, sem nada na imagem.
- **Achados de pacotes, para o Daniel decidir (escolha de produto):** `mariadb` (361 MiB instalados) só entra
  por causa do `kmail`; `libllvm21` e `libclang-cpp21` (188 MiB) só entram pelo `qt6-tools`;
  `plasma-workspace-wallpapers` ocupa 255 MiB.

**Ganhos:** espaço no SourceForge (a base é publicada uma vez por versão e
cada desktop acrescenta só a sua camada), tempo de build e uma só base para
testar. Os tamanhos reais medem-se separando a imagem atual num build.

**Build em camadas com cache (ideia de 06/10/2026, a medir depois de janeiro):** o
[blinc-void](https://github.com/kwshi/blinc-void) de **kwshi** constrói o Void como
imagem de contentor (`buildah`) em fases com cache (rootfs → base → pacotes → home →
final) e só reconstrói a fase cujas entradas mudaram. Encaixa na base partilhada com
uma camada por desktop e pode encurtar os ~12 min de cada build completo; o custo é
perder o build sempre do zero, que hoje garante imagens limpas e reproduzíveis. Se a
ideia for usada, **dar crédito ao kwshi** (README e notas da versão).

**Plano:** a Technology Preview sai só com o Plasma em imagem inteira
(`schema: 1`). Depois de janeiro, o Niri com DMS entra logo como camada, sem
nunca existir como imagem inteira duplicada, e o Plasma passa para camada no
mesmo passo.

#### Referências de outros sistemas

Os estudos do Flatcar, Xenia, Fedora Silverblue e openSUSE MicroOS (publicação,
versões, rollback, `/etc` e contas) estão em `docs/referencias-atualizacoes.md`.
As decisões que deles resultaram estão nas "Decisões fechadas" acima.

### Camada só da ISO

A ISO live e o sistema instalado usam a mesma `root.sqfs`, por isso o Calamares não pode desinstalar nada dela.
O que só faz sentido na sessão live vai numa segunda SquashFS, montada por cima da base só na ISO:

```
ISO live:   [camada live: firefox (sem línguas) + calamares]  ← só existe na ISO
            [root.sqfs: o sistema]                             ← vai para o slot
Instalado:  [root.sqfs: o sistema] + Firefox Flatpak no 1.º arranque
```

- **Mecanismo:** o módulo `d77-live-layer` preserva a SquashFS base em
  `/run/d77-base`, monta `live-layer.sqfs` em `/run/d77-live-layer` e expõe
  `lowerdir=/run/d77-live-layer:/run/d77-base` ao overlay temporário normal do
  dracut. O instalador copia diretamente a imagem que sustenta `/run/d77-base`.
- **Build:** o `mklive.sh` instala `firefox`, `calamares` e `rsync` num upper à
  parte por cima da rootfs, acrescenta a configuração live e comprime só esse upper.
- **Ganhos:** browser na sessão live; Calamares fora do sistema instalado; o slot só leva o que o sistema precisa.
- **Custo:** ~100 MB a mais na ISO (Firefox sem línguas ~293 MB instalado) e mais uma peça no arranque para testar.

Na ISO de referência de 02/10 esta camada ainda não existia. Foi implementada e
validada numa nova ISO de teste no mesmo dia, incluindo a instalação em hardware
real e a confirmação de que os dois pacotes exclusivos da live não passam para
o sistema instalado.

### d77-welcome

Fica **fora** da Technology Preview: todos os scripts em `lib-d77-welcome/` usam `xbps-install`.
Depois de janeiro: reescrever como ferramenta de backup ao estilo Time Machine
(`d77-backup`). O sistema em si não precisa de backup, porque a imagem é reproduzível.
O que interessa guardar é `/home`, `/state/etc` e a lista de Flatpaks.
Candidato natural em ext4: `rsync --link-dest` para um disco externo (snapshots incrementais com hardlinks).

## Problemas conhecidos a resolver

1. **`/etc` persistente por cima de uma base nova:** o overlay faz o merge dos diretórios, mas
   ao nível do ficheiro a cópia do utilizador ganha sempre. Casos críticos:
   - `passwd`/`group`/`shadow`/`gshadow`: se a imagem nova trouxer utilizadores/grupos de sistema novos, ficam escondidos.
     **Decidido a 04/10/2026:** o `d77-mount-root.sh` junta as contas a cada arranque, logo depois de montar o
     overlay do `/etc` e antes do runit. Compara `$d77/base/etc/<ficheiro>` com `$NEWROOT/etc/<ficheiro>`
     e acrescenta ao fim cada entrada da imagem cujo **nome** ainda não exista; nunca altera nem apaga entradas.
     Se o UID/GID já estiver ocupado por outra conta, não acrescenta e regista um aviso. Só atua quando o
     ficheiro está no upper; sem upper, já se vê o da imagem.
     - Não depende do `d77-update`: cobre também slots instalados à mão ou com o `mkslotdisk.sh`.
     - Num rollback, as contas extra ficam sem pacote mas não fazem mal.
     - **Rejeitado: `passwd` como symlink para outro sítio.** O problema é juntar duas origens num só
       ficheiro, não o sítio onde ele está. Além disso, o shadow-utils (`lib/commonio.c`) e o `pam_unix`
       escrevem num temporário e fazem `rename()` por cima do caminho, por isso a primeira mudança de
       password trocava o symlink por um ficheiro normal.
     - Fora do âmbito: meter o utilizador humano num grupo novo que a imagem passe a exigir. Trata-se
       caso a caso no mesmo passo, se acontecer.
     - **Feito a 05/10/2026** (`9d4c241e`, `d77_merge_accounts` em
       `immutable/dracut/90d77-immutable/d77-etc-lib.sh`, 22 testes em `immutable/tests/test-etc.sh`).
       **Testado em arranque real (QEMU, UEFI):** com a conta `chrony` retirada dos quatro ficheiros
       persistentes, o arranque devolveu-a com o mesmo UID 999 e GID 998 da imagem, também no `shadow`
       e no `gshadow`, e o login continuou a funcionar.
   - Configs alteradas pelo utilizador que a base muda depois: para a Technology Preview basta `d77-etc-diff`; o merge a 3 vias fica para depois.
     Proposta de 04/10/2026, como no Flatcar: apagar do upper, a cada arranque, os ficheiros iguais aos da imagem (ver `docs/referencias-atualizacoes.md`).
     **`d77-etc-diff` feito a 06/10/2026** (`/usr/bin/d77-etc-diff`, 20 testes em `immutable/tests/test-etc-diff.sh`):
     lista o que difere da imagem (`changed`, `added`, `deleted`; as contas marcadas como esperadas), mostra o
     `diff -u` de um ficheiro e, com `--reset`, repõe a versão da imagem pelo próprio overlay (copia o ficheiro
     da imagem para `/etc`, ou apaga um acrescentado; o arranque seguinte apaga a cópia igual), nunca no upper
     montado; recusa repor as contas. **Testado em QEMU:** alterar `sudo.conf`, apagar `issue` e criar
     `mytest.conf` apareceram como `changed`/`deleted`/`added`; depois do `--reset` saíram da lista e, depois do
     reinício, do upper. A lista revelou que o `acpi-gpe-guard` (serviço herdado do d77void) guardava o estado do
     runit (`supervise/`) no `/etc` persistente: agora a imagem aponta-o para `/run` (`d77_supervise_in_run` em
     `immutable/build.sh`) e o initramfs apaga do upper as pastas `supervise/` antigas quando a imagem tem a
     ligação (`d77_etc_drop_supervise`). Testado como uma atualização sobre um disco com as pastas antigas: as
     ligações ficaram para `/run`, o serviço a correr e nada de `sv/` no `d77-etc-diff`.
     **Feito a 05/10/2026** (`d77_etc_dedup`, antes de montar o overlay do `/etc`, porque o upper não pode
     mudar debaixo de um overlay montado; iguais em conteúdo, permissões e dono; `/etc/.d77-no-dedup`
     desliga; não corre no arranque de fábrica). **Testado em arranque real:** uma cópia do `sudo.conf`
     igual à da imagem saiu do upper e o `hostname` alterado ficou. Também saíram as cópias `group-` e
     `gshadow-` que o `useradd` deixa, por serem iguais às da imagem.
2. ~~**`/var/db/xbps` no `/var` persistente**~~ → resolvido: bind só de leitura da imagem por cima do `/var`.
3. **Initramfs do slot:** era de 202 MB, metade dela o firmware GSP da NVIDIA que o `nouveau` puxa. Agora sem o `nouveau`
   (as NVIDIA dos portáteis são quase sempre a segunda GPU; carrega da imagem logo a seguir, com o `efifb` a segurar o ecrã):
   **96 MiB**, confirmado de novo na ISO de 02/10. O `amdgpu` fica (máquinas só AMD, como o Acer com Barcelo, precisam dele cedo); sem ele seriam 62 MB.
   ~~Falta testar no T480s por causa do limite do GRUB em coreboot/Libreboot.~~ **Testado a 06/10/2026:** a
   live `20261005.0` (initramfs da live de 234 MiB, mais do dobro dos 96 MiB do slot) arrancou no T480s com
   Libreboot até ao ambiente de trabalho pelos dois caminhos: SeaBIOS e a entrada do GRUB da própria
   Libreboot. Pelo SeaBIOS o sistema instalado segue o caminho Legacy BIOS já validado em hardware real; a
   instalação no T480s, quando se fizer, vai numa pen USB (`mkslotdisk.sh --usb`), sem tocar no NVMe com o sysvd77.
   **12/10/2026:** o `mkslotdisk.sh` só fazia discos UEFI, que o SeaBIOS do T480s não arranca. Ganhou `--bios`
   (MBR, uma partição d77 ext4 com o GRUB em `/boot`, como o Calamares faz em BIOS); o `d77-install-slot` aceita
   também o disco de teste (`loop`), o Calamares continua a exigir um disco inteiro. Testado em QEMU com SeaBIOS
   e a ISO `20261012.1`: arranque até ao SDDM, e uma experiência do slot B confirmada pelo boot-ok 15 s depois do
   SDDM (`d77_slot=B`). O modo UEFI continua igual. Para o T480s: `mkslotdisk.sh --usb /dev/sdX --bios <iso>`,
   num NVMe antigo do Daniel numa caixa UGREEN USB-C 10 Gbps, ligada a uma porta USB-A (a USB-C Thunderbolt pode
   não arrancar pelo SeaBIOS). Antes de gravar: `smartctl` ao disco e o "podes gravar" do Daniel para esse disco.
   **Gravado a 14/10/2026** (com a ordem do Daniel): SSD NVMe Lenovo 256 GB (`LENSE30256GMSP34MEAT3TA`, SMART
   PASSED, 7% de desgaste, 0 erros de dados) numa caixa UGREEN (ponte Realtek RTL9210), com a `20261006.1` em
   BIOS, em 33 s. A caixa diz-se "não removível", por isso o `mkslotdisk.sh --usb` passou a exigir só um disco
   inteiro ligado por USB (`TRAN=usb`), não a flag `removable`.
   **Testado a 14–15/10/2026 (Daniel):** o T480s arrancou do SSD por USB pelo SeaBIOS da Libreboot, a frio;
   descarregou sozinho a `20261012.1`, que arrancou e ficou em uso. Terceiro firmware com a atualização
   automática confirmada em hardware real (UEFI/Dasharo no NV41, coreboot/SeaBIOS no Librebox e no T480s).
4. **Tamanho das imagens:** a ISO imutável de 02/10 tem 3,0 GiB, portanto contar com imagens nessa ordem.
   Publicação no **SourceForge** (como o d77void), não no GitHub. Consequências: o `d77-update` descarrega
   por mirrors do SourceForge (seguir redirects, verificar checksum); cada atualização são ~3 GB de download;
   e o disco precisa de espaço para dois slots (~6 GB) + `/state` + `/home`. ~~Deltas ficam fora do âmbito.~~
   **12/11/2026:** com deltas, quem está até 2 versões atrás descarrega ~250–300 MiB (decisão 13).
5. ~~**sshd desativado por omissão:** fica instalado, mas uma imagem para iniciantes (e a ISO live) não deve expor ssh.~~ → confirmado a 10/10/2026 na imagem `20261006`: `/etc/sv/sshd` existe mas não está em `runsvdir/default`.
6. ~~**Menu do GRUB sem contagem visível**~~ → não é problema (05/10/2026): o menu espera 5 s antes de arrancar e o tema mostra essa contagem numa barra de progresso. O aspeto fica como está, por decisão do Daniel.
7. **`chpasswd` do Void sem `--crypt-method`** vai pelo PAM e, num chroot, devolve sucesso sem escrever a password.
   Confirmado a 02/10: o Calamares 3.4.3 evita este caminho, usando `usermod -p` com o hash. O helper de teste continua a usar `chpasswd --crypt-method SHA512`.
8. **Deploy manual deixa de funcionar:** no T480s, `sudo install ... /usr/share/...` (ex. `fabric-d77`) já não se pode fazer na raiz. Testar dentro de um distrobox ou construir uma imagem nova.
   **Encaminhado a 12/10/2026:** o software do Daniel entra "de fábrica" numa camada de desktop própria depois de
   janeiro (ver Camadas de desktop: wasp + qsd77 + utumno ou quickshell-d77); o desenvolvimento corre a partir do
   clone na home ou num distrobox. Na Technology Preview (só Plasma) não se faz nada.
9. **UIDs/GIDs de sistema mudam entre builds:** no `system_accounts` do Void o UID fixo é opcional. Só alguns pacotes o fixam
   (`dbus:22`, `avahi:23`); `polkitd`, `_flatpak`, `sddm`, `_pipewire`, `colord`, `cups` e `rtkit` recebem o próximo livre,
   pela ordem de instalação. Como cada imagem é construída do zero, a mesma conta pode mudar de número. A junção por nome
   mantém a entrada antiga do utilizador, mas os ficheiros da imagem nova pertencem ao número novo e os de `/var` ao antigo.
   Proposta (como o `preserve-passwd` do rpm-ostree): antes de instalar os pacotes, o `mkd77.sh` põe na rootfs o `passwd`,
   `group`, `shadow` e `gshadow` da versão publicada anterior, guardados a cada versão; o build falha se o UID ou GID de
   uma conta existente mudar, como o `check-passwd`.
10. ~~**Tentativa única: gravação do GRUB perdida em 2 de 5 sessões de teste (05/10/2026).**~~ → **causa
   encontrada a 05/10/2026: artefacto da VM, não do GRUB.** O QEMU arrancava só com o ficheiro de código da
   firmware (`edk2-x86_64-code.fd`), sem NVRAM. Assim a OVMF guarda as suas variáveis num ficheiro `NvVars` na
   ESP e regrava a ESP a partir da sua cache, o que desfaz o `save_env` (o GRUB devolvia 0 e lia os valores
   novos, mas nenhum bloco da partição mudava). Também deixou a FAT suja e acabou por pôr o arranque pela rede à
   frente do disco. Com uma NVRAM gravável (`-drive if=pflash,file=vars.fd`, cópia de
   `edk2-i386-vars.fd`), a gravação ficou em **11 de 11** arranques: SATA (AHCI) 3/3, NVMe 3/3, virtio 5/5, e
   o `NvVars` não voltou a aparecer. Procedimento corrigido em `immutable/README.md` ("Validação numa VM").
   **Confirmado em bare metal a 05/10/2026** (Legacy BIOS, grubenv no `/boot` em ext4, com `immutable/tools/d77-trial-test.sh`): o GRUB arrancou o slot B em experiência, gravou sozinho que o tomou, e o boot-ok confirmou o B 15 s depois de o SDDM arrancar. Falta o mesmo teste numa máquina UEFI. A proteção do boot-ok fica, como
   segunda defesa. Registo original: O `grub.cfg` novo
   (`77e00ba0`) foi testado em QEMU (UEFI) com o slot A copiado para o B e `d77_try=B` escrito no grubenv:
   - **Passou:** o menu mostra "d77void (previous version)" só com o `manifest.json` no outro slot; o B arranca uma
     vez; o grubenv fica com `d77_try=` vazio e `d77_trying=B`, visto diretamente no disco durante o arranque, na
     sessão e depois do reboot; o arranque seguinte volta sozinho ao A. Repetido 3 vezes seguidas num disco novo
     (login e `sudo reboot` incluídos), mais 5 arranques avulsos, todos certos.
   - **Falhou antes disso:** em duas sessões (um disco acabado de criar e um segundo disco), o B arrancou duas e três
     vezes seguidas e o grubenv continuava com `d77_try=B`: o `save_env` do GRUB não ficou no disco. O Linux não toca
     na ESP (não está montada; vigiado a cada 10 s) e a causa não se reproduziu. Pode ter sido o procedimento de
     teste (houve uma VM esquecida ligada enquanto se mexia no disco no host), mas não está provado.
   - **Consequência se for real:** uma atualização estragada seria tentada em todos os arranques. "boot=corrupt" não
     resolve, porque um sistema estragado não escreve nada.
   - **Proposta, a fazer com o boot-ok:** logo no início do arranque (antes do SDDM), se o grubenv ainda tiver
     `d77_try` igual ao slot em uso, o GRUB não gravou; o sistema apaga `d77_try` e grava `d77_trying`. Cobre a falha
     vista (o sistema arrancou), não um kernel que nem arranca. Continuar a vigiar o grubenv nos testes de falha
     de dezembro e nas máquinas reais.

11. **Ordem de arranque UEFI com outro sistema já instalado (06/10/2026, NV41).** O `d77-install-slot`
   instala o GRUB só no caminho removível (`EFI/BOOT/BOOTX64.EFI`, `--removable --no-nvram`), que qualquer
   firmware arranca. No NovaCustom NV41 (Dasharo), que tinha Gentoo, a entrada antiga da NVRAM continuou à
   frente: o Daniel teve de mudar a ordem no Dasharo e apagar a entrada anterior. Um iniciante não saberia.
   Proposta (rejeitada, ver abaixo): o instalador criar também uma entrada "d77void" na NVRAM
   (`efibootmgr`) em primeiro lugar, mantendo o caminho removível como reserva. Resto da instalação no NV41 (UEFI, Dasharo/coreboot, Secure Boot desligado): sem problemas.
   **Decidido pelo Daniel (06/10/2026): fica como está** (só o caminho removível, sem entrada na NVRAM):
   quem usa UEFI está habituado a mexer na ordem de arranque. O `INSTALL.md` deve ter uma linha a avisar
   que, se outro sistema arrancar primeiro, se muda a ordem de arranque na firmware (feito a 10/10/2026).
   **Primeira atualização automática em UEFI/coreboot reais (06/10/2026, NV41):** instalada a
   `20261006.0` (com as correções do inibidor e das repetições do `curl`), o serviço `d77-update`
   descarregou sozinho a `20261006.1` por Wi-Fi, com a máquina a suspender pelo meio, e acabou às 14:07
   (`staged 20261006.1`, imagem com o tamanho publicado). Depois do reinício o boot-ok confirmou o slot B
   15 s depois do SDDM (14:09:36 → 14:09:51), `IMAGE_VERSION="20261006.1"`. Única falha: o aviso "Update
   ready" foi mostrado (o notificador gravou `ready-20261006.1`), expirou enquanto o Daniel não estava a
   olhar e não ficou no histórico do Plasma. **Corrigido no mesmo dia** (`005b8a10`): os avisos usam
   `notify-send -t 0` e ficam no ecrã até serem fechados (decisão do Daniel); testado em QEMU, o aviso
   continuava visível passados 2 minutos.
12. **Uma linha acrescentada ao `/etc/fstab` não ficou gravada (12/10/2026, Librebox LT1000).** (A primeira
   versão desta nota, escrita noutra sessão, dizia que o sistema não chegava ao ambiente de trabalho: estava
   errada.) No primeiro arranque depois da atualização para a `20261012.1`, o Daniel acrescentou com
   `sudo vi` uma linha `vfat` para montar o iPod (`IPOD-D77`) na home, gravou e reiniciou pelo menu do
   Plasma; o SDDM e o ambiente de trabalho apareceram normalmente, mas a linha tinha desaparecido.
   - **Verificado:** o `fstab` do upper (`/run/d77/disk/state/etc/upper/fstab`) tinha 58 bytes e a hora
     da instalação (10:05:54): a gravação nunca chegou ao disco. O registo do boot-ok tem todos os
     arranques do dia (10:33, 13:15 em experiência, 13:32, 14:13), nenhum "factory /etc". Com
     `echo '#teste d77' | sudo tee -a /etc/fstab` o upper passou a 80 bytes com a hora certa e a linha
     ficou depois de um reinício pelo menu do Plasma; a partição d77 está `rw`. Reproduzido no Acer o
     mecanismo (overlay com upper em ext4, `vim` a acrescentar uma linha, depois o `d77_etc_dedup`): a
     linha fica. Conclusão: o `/etc` persistente funciona; a gravação do `vi` dessa vez não aconteceu.
     O Daniel acha provável ter saído do `vi` sem gravar. Não é um problema do sistema.
   - **Encontrado pelo caminho:** o `d77-etc-diff --reset fstab` repunha o `fstab` da imagem (o do Void),
     que em UEFI perde a linha da ESP e com ela o `grubenv`. **Corrigido:** o `--reset` recusa o `fstab`,
     como já recusava as contas.
13. **O T480s arrancou uma vez o slot A, a versão anterior, sem ninguém o escolher (15/10/2026, 00:26 UTC).**
   **Resolvido (15/10/2026), ver "Causa encontrada" abaixo; confirmado no T480s a 22/10/2026.**
   Registos do boot-ok e do `d77-update` (UTC): a 14/10, às 23:37, ficou pronta a `20261012.1` no slot B; às
   23:57 arrancou à experiência e foi confirmada (`d77_slot=B`); às 00:16 houve um arranque normal no B. Às
   00:26 arrancou o **A** (`d77.slot=A`) sem experiência pendente, e às 00:36 o `d77-update` desse arranque
   leu `d77_slot=B` no `grubenv`. Hoje, às 10:10, voltou a arrancar o B normalmente. O Daniel não escolheu
   "previous version" no menu.
   - **Primeira hipótese (errada quanto à causa):** nesse arranque o GRUB não conseguiu ler o `grubenv` (no T480s está em
     `/boot/grub` da partição d77, num SSD por USB lido pelo SeaBIOS), e o `grub.cfg` usa então `A` por
     omissão (`if [ -z "$d77_slot" ]; then set d77_slot=A; fi`). Não se perde nada (o `/etc`, o `/var` e a
     `/home` são os mesmos nos dois slots), mas arranca a versão errada sem aviso.
   - **Mensagem corrigida:** o boot-ok registava esse arranque como "slot A is the confirmed slot", o que
     parecia um regresso automático. Passa a dizer "chosen in the GRUB menu (previous version), the
     confirmed slot stays B".
   - **O arranque das 00:26 foi a frio** (confirmado pelo Daniel: o T480s estava desligado). Os das 23:57 e
     00:16 terão sido reinícios (não confirmado). **Por investigar:** vários arranques a frio do T480s depois da `20261015.1`, a
     ver qual o slot que arranca (`cat /proc/cmdline`).
   - **Termo de comparação, Librebox LT1000 (15/10/2026):** mesmo firmware (coreboot com SeaBIOS) e mesma
     instalação BIOS, mas disco interno. Atualizou do B (`20261012.1`) para o A (`20261015.1`) e, em 5
     arranques a frio seguidos, arrancou sempre o A. O T480s também: do B para o A, 5 arranques a frio no
     A. Inconclusivo: depois desta atualização o confirmado é o A, que é também o que se arranca sem
     `grubenv`.
   - **Causa encontrada (15/10/2026, pista do Daniel):** a frio, o SeaBIOS do T480s nem sempre vê o SSD
     por USB, e o Daniel arranca então pelo GRUB da Libreboot, que mostra um erro do `grubenv`. Esse GRUB
     (`~/lbmk/config/data/grub/config/default`, `try_user_config`) procura o `grub.cfg` em cada disco e
     carrega-o com `configfile`, mas o seu `$prefix` fica na ROM (`(memdisk)/boot/grub`). O nosso
     `grub.cfg` fazia `load_env` sem caminho, ou seja, lia `$prefix/grubenv`, que não existe ali: sem
     `d77_slot`, arrancava o A. Com o B confirmado, isso é a versão anterior. Reproduzido em QEMU (SeaBIOS,
     disco BIOS com `d77_slot=B`, um GRUB intermédio que faz `search --label d77` e `configfile`):
     arrancou o A.
   - **Correção:** o `grub.cfg` lê tudo da sua própria pasta (`$config_directory`, ou `$prefix` num GRUB
     sem ela): `load_env -f`, `save_env -f`, letras e tema. Em QEMU, pelo mesmo GRUB intermédio, arrancou
     o B confirmado.
   - **Decisão do Daniel (15/10/2026): as atualizações renovam o `grub.cfg`**, para a correção chegar às
     máquinas instaladas. O `d77-boot-ok`, só quando o slot em uso é o confirmado (depois de confirmar
     uma versão nova ou num arranque normal; nunca em experiência, recuo, versão anterior escolhida no
     menu ou arranque de fábrica), corre `d77-install-slot refresh-grub-cfg`: gera o `grub.cfg` dessa
     versão com o UUID e os argumentos extra do que está instalado (agora gravados em linhas
     `# d77-uuid:` e `# d77-append:`; nos antigos, lidos da entrada principal), e só o troca se passar no
     `grub-script-check` e mantiver o UUID, guardando o anterior em `grub.cfg.old`, numa única mudança
     de nome. Se algo falhar, o `grub.cfg` antigo fica e o arranque segue. O `vm-failure-tests.sh` passa
     a prová-lo em cada versão: o caso 1 começa com um `grub.cfg` "antigo", confirma que é renovado, e
     os casos 2 e 3 arrancam com o renovado. Chega às máquinas com a primeira versão que o traga, depois
     de confirmada.
   - **Aviso no Plasma (decisão do Daniel, 15/10/2026):** um arranque normal do slot que não é o
     confirmado (versão anterior escolhida no menu, ou outro GRUB) passava despercebido; o Daniel viu-o só
     numa linha do registo e não sabia que slot era o esperado. O `d77-boot-ok` deixa
     `/run/d77/previous-version` e o `d77-update-notify` mostra "Previous version in use", com as duas
     versões e o conselho de reiniciar se não foi escolhido no menu.
   - **Testado (15/10/2026):** `check.sh` com testes novos (renovação, recusa de um `grub.cfg` estranho ou
     de um novo que falhe o `grub-script-check`, aviso). Em QEMU com SeaBIOS e disco interno (virtio): o
     `grub.cfg` antigo pelo GRUB intermédio arrancou o A com o B confirmado; o corrigido arrancou o B pelo
     GRUB intermédio e pelo nosso; uma experiência (`d77_try=B`) pelo GRUB intermédio arrancou o B e foi
     confirmada. Ou seja, não depende do USB: qualquer arranque pelo GRUB da Libreboot (ROMs que arrancam
     logo pelo GRUB) tinha o erro. Build completo `20261015.2` (não publicado): tudo PASS, incluindo no
     `vm-failure-tests.sh` "and refreshed grub.cfg from it" e os casos 2 e 3 com o `grub.cfg` renovado.
     Chega às máquinas com a `20261019.1` (a primeira feita pelo GitHub).
   - **Confirmado no T480s (22/10/2026):** depois de confirmada a `20261019.1`, o registo do boot-ok diz
     "grub.cfg refreshed from this version" e o `grub.cfg` tem a linha `# d77-uuid:` (Daniel). O
     problema 13 está fechado também nas máquinas instaladas.
14. **Download retomado com SHA-256 errado depois de um reinício forçado (02/11/2026, Librebox LT1000).**
   Registo do `d77-update` (hora local): às 17:17 começou a `20261102.1` (2713 MiB); sem nenhuma linha de
   erro a seguir, a máquina ficou "suspensa" e o Daniel reiniciou-a; às 18:28 o `stage` retomou nos
   1487 MiB; às 19:02 acabou com "root.sqfs of 20261102.1 does not match its SHA-256". O `.part` foi
   apagado, nada foi instalado, e às 19:32 recomeçou do zero, como previsto. Perderam-se 1,5 GB.
   - **Verificado:** a `20261102.1` foi publicada uma só vez (manifesto `published` 04:03 UTC; a execução
     das 11:16 UTC do GitHub não publicou), por isso o ficheiro do servidor não mudou a meio.
   - **O reinício foi pelo menu do Plasma** (Daniel), não pelo botão. Um reinício limpo grava tudo no disco
     (o `/etc/runit/3` faz `umount -r -a` e `sync`), por isso a hipótese de um corte de energia fica fraca.
     A causa continua desconhecida: um mirror do SourceForge com dados errados, ou algo ligado ao estado
     "suspenso" em que a máquina ficou. Durante o download apareceu uma notificação que o Daniel fechou sem
     querer; não era do d77void (com `POLICY=stage` não há avisos durante o download) e fechar uma
     notificação não mexe no download.
   - **Por esclarecer:** o Librebox não tem tampa, e o inibidor do elogind devia impedir a suspensão
     durante o download. Ou o inibidor não estava ativo, ou a máquina bloqueou em vez de suspender.
     Confirmar com `elogind-inhibit --list` durante um download. A 02/11, depois da atualização, a lista não tinha
     `d77-update`, como esperado sem download a correr. O Daniel prefere confirmar no próximo download
     real (a linha `d77-update` com `block`, e `loginctl suspend` recusado).
     **Confirmado (09/11/2026):** durante o download da `20261109.1` o Librebox não suspendeu (Daniel).
     O inibidor funciona.
   - **Feito (02/11/2026), para os cortes de energia:** durante o download, de 10 em 10 s, o `d77-update`
     força o `.part` para o disco e anota em `<part>.ok` quantos bytes estão garantidamente gravados. Ao
     retomar, corta o `.part` até esse ponto (regista "dropping N MiB not known to be on disk"); sem
     anotação válida, recomeça do zero. Um `.part` maior do que a imagem recomeça do zero (antes ficava
     preso a falhar), e um `.part` já completo só é verificado. Não teria salvo este caso se a causa foi
     um mirror: aí continua a valer a verificação final, que apaga e recomeça. Testado em
     `tests/test-update.sh` (fim estragado com e sem anotação, anotação estragada ou maior do que o
     ficheiro, anotação que confia no lixo falha o SHA-256, o ciclo de fundo atualiza a anotação). Os
     testes apanharam um erro pelo caminho: o ciclo de fundo, morto logo ao nascer, corria o `trap` de
     saída herdado e apagava a pasta de trabalho; o `trap` passou a só atuar no processo que o criou.
     Falta: um build real e o download numa máquina.
   - **Resultado (02/11/2026):** o download recomeçado às 19:32 terminou, e depois do reinício o Librebox
     corre a `20261102.1` (`IMAGE_VERSION` no `/etc/os-release`, Daniel).
   - **Esperado, não é erro:** enquanto o slot inativo está a ser substituído, o GRUB só mostra o slot em
     uso e o "factory": o manifesto do outro slot é apagado no início do download e só volta no fim. No
     Librebox, depois da falha das 19:02, o segundo slot desapareceu do menu por isso; voltou depois de
     confirmada a `20261102.1` (Daniel, 02/11/2026).

15. **O build reescrevia o `grub.cfg` do computador que o corre (08/11/2026).** Encontrado no d77orphaned, que herda o mesmo `mklive.sh`.
   - **Causa:** o `mklive.sh` instala o `memtest86+` numa pasta auxiliar sem `/bin/sh`. Sem shell não há `chroot`, por isso o XBPS corre no próprio computador o script de pós-instalação desse pacote, e esse script corre `grub-mkconfig -o /boot/grub/grub.cfg` (com `os-prober`). Vem do void-mklive. Reproduzido numa VM do d77orphaned com um `grub-mkconfig` falso.
   - **O que acontecia:** o `grub.cfg` era regenerado com o que já há no computador, igual a um `update-grub`, por isso nunca se notou. Só perde quem tenha editado o ficheiro à mão.
   - **Correção:** `d77_guard_host_boot` (`immutable/build.sh`) corre o `mkd77.sh` num namespace de montagem privado com um `tmpfs` vazio em `/boot`: o script não encontra `/boot/grub` e não faz nada. O build falha se o `grub.cfg` mudar na mesma.
   - **Como se confirma:** `immutable/tests/test-build.sh` (6 verificações novas, `check.sh` passa) e um build real de 08/11/2026 (`d77void-live-x86_64-20261108-plasma.iso`, versão `.0`, não publicada): `grub.cfg` do Acer igual e nenhum "Generating grub" no log.
   - **Por testar:** o build no GitHub Actions (`weekly.yml`), que corre num contentor privilegiado; o `unshare` tem de funcionar lá. A verificação acontece na próxima versão semanal. A ISO construída não foi arrancada: a alteração só muda onde o build corre, não o conteúdo da imagem.
   - **Confirmado (09/11/2026):** a versão semanal `20261109.1`, construída no GitHub Actions com esta correção, passou tudo (o `unshare` funciona no contentor; se falhasse, o build falhava) e arrancou nas três máquinas do Daniel.

16. **A `20261109.1` não consegue instalar a atualização seguinte (encontrado a 12/11/2026).**
   - **O que acontece:** o `d77-update` dessa versão descarrega a imagem inteira e termina logo a seguir
     (saída 143), antes de a verificar e instalar. Trinta minutos depois retoma, descarrega o fim que faltava
     e termina outra vez no mesmo ponto, sem parar. O sistema em uso não é afetado, mas a máquina nunca
     chega a mostrar "Update ready".
   - **Causa:** a correção de 02/11 (problema 14, `a6c156d`) pôs um ciclo de fundo a anotar o que já está
     gravado; no fim do download o script mata esse ciclo e espera por ele (`wait`), que devolve 143, e o
     script corre com `set -e`, que o termina aí. A `20261102.1` foi construída antes dessa correção e por
     isso instalou a `20261109.1` sem problemas; a `20261109.1` é a primeira versão com o erro, e ainda não
     teve de instalar nenhuma. Os testes não o apanhavam porque corriam as funções sem `set -e`, e os
     testes em VM não fazem downloads.
   - **Como se confirmou:** com o `d77-update` tirado da própria `20261109.1` publicada, num contentor, sobre
     imagens reais: saída 143 depois do download, três vezes seguidas; o da `20261102.1`, no mesmo ensaio,
     instala. Não foi visto numa máquina real (a próxima versão ainda não saiu).
   - **Correção:** `|| true` nesses dois comandos. Os testes do `stage` passam a correr com o mesmo
     `set -euo pipefail` do script instalado: sem a correção falham 36, com ela passam todos. O script
     corrigido, corrido tal e qual (root, `set -e`, montagem real) sobre as imagens reais, instala pelos dois
     caminhos (imagem inteira e delta).
   - **As máquinas na `20261109.1` precisam de um empurrão à mão, uma vez** (o script com o erro está na
     imagem em uso e só uma atualização o troca). Depois de o registo (`/var/log/d77-update/current`) mostrar
     um download da versão nova:
     `sudo sh -c 'p=$(ls /run/d77/disk/slots/*/root.sqfs.*.part) && stat -c %s "$p" >"$p.ok" && d77-update stage'`
     Se responder `staged <versão>`, reinicia-se como sempre. Se o download ainda não tinha acabado, não
     responde nada: repete-se o comando. Se disser "another d77-update is running", espera-se uns minutos.
     A imagem é verificada pelo SHA-256 assinado como sempre; o comando só diz ao script que o ficheiro
     está todo no disco. Experimentado com o script da `20261109.1` no contentor: `staged`.
   - **Confirmado numa máquina real (12/11/2026, T480s, Daniel):** a `20261112.1` foi descarregada, não
     apareceu o aviso "Update ready" e foi preciso o comando do empurrão para a instalar. É o comportamento
     descrito acima, por isso o erro era o do script e não do aviso do Plasma. A partir da `20261112.1` a
     máquina já tem o `d77-update` corrigido.
   - **A versão seguinte tem de levar a correção** (tem de estar no `main` antes da versão semanal), senão
     repete-se o mesmo na semana a seguir.

## O que se aproveita do d77void

- **Tal como está:** lógica de variantes do `mkd77.sh` (listas de pacotes, `include_*`, serviços); skel do plasma; `common/`; tema do GRUB, SDDM e plymouth; `mklive.sh` e módulo dracut `vmklive` para a ISO live.
- **Com adaptação:** `common/calamares/` (ver secção Instalador); `generate_squashfs()` (SquashFS plana da rootfs, sem o `rootfs.img` ext3 aninhado); `.github/workflows/gen-images.yml` (opcional: os builds são locais e a publicação é no SourceForge).
- **Novo de raiz:** `d77-install-slot` (lógica de instalação em shell, chamada pelo Calamares); módulo dracut `d77-immutable` (montar slot, overlay de `/etc`, binds de `/var`, `/root` e `/home`); config GRUB com grubenv e rollback; `d77-update`, `d77-etc-diff`; serviço runit de boot-ok.

## Decisões em aberto

- ~~**Plymouth no initramfs:** é branding, mas pesa no initramfs e no limite do GRUB no T480s com coreboot. Medir antes de decidir.~~
  **Fechado (15/10/2026):** o Plymouth (tema `d77-spinner`) já está no initramfs do slot (97 MiB na `20261012.1`)
  e funciona; o T480s com Libreboot arrancou e atualizou-se com ele (14–15/10). Esta entrada estava desatualizada.
- **O `xbps` dentro da imagem (24/11/2026, decisão do Daniel: por elegância, não por espaço).** "Zero pacotes
  XBPS" quer dizer que o sistema não instala pacotes, mas os 3 pacotes `xbps`, `libxbps` e `xbps-triggers` iam na
  imagem (por dependência do `base-system`) e o `/var/db/xbps` também. **Tamanho (medido na `20261123.1`):** os 3
  pacotes são 1,1 MiB instalados e 244 KiB comprimidos; o `/var/db/xbps` são 70 MiB e 10,5 MiB comprimidos
  (0,4% dos 2599 MiB), com 2,2 MiB de índices de repositórios em cache (até `aarch64` e `musl`) e o resto listas
  de ficheiros por pacote. **Feito no ramo (por validar):** `mklive.sh -X`, passado pelo `mkd77.sh`, corre
  `d77_strip_xbps` (`immutable/strip-xbps.sh`) **no fim**, depois do initramfs, das locales e da camada live,
  antes do squashfs, porque até aí o build usa o `xbps` dentro da rootfs (`xbps-reconfigure`, os triggers da
  camada live). Retira os 3 pacotes pela base de dados (`xbps-remove -r "$ROOTFS" -y -F -f xbps libxbps
  xbps-triggers`), apaga índices, chaves, cache e configuração do `xbps`, e **mantém o pkgdb**: o initramfs monta
  o `/var/db/xbps` só de leitura sobre o `/var` em cada arranque (`d77-mount-root.sh:72-73`, `d77-install-slot:
  291-292`), e é o inventário da imagem (foi com ele que se mediu o `kmail`). O passo falha se o `xbps-install`
  ficar ou se o pkgdb desaparecer. `check-update-build.sh` passa a exigir "sem `xbps-install` na imagem" e "pkgdb
  em `/var/db/xbps`"; 20 verificações novas em `test-stripxbps.sh`, com uma rootfs e um `xbps-remove` falsos.
  **Rejeitado:** apagar também o pkgdb (guardar só uma lista em texto): obrigava a mexer no arranque e no
  instalador por ~8 MiB. **Por testar:** o build real (o `xbps-remove -F -f` do anfitrião sobre a rootfs), o
  arranque dos slots (`vm-failure-tests`), e a ISO live, cuja camada leva um pkgdb próprio com as entradas do
  `xbps` (a camada foi feita antes do passo): só se vê na sessão live, onde o `xbps-query` deixou de existir.
  Na sessão live deixa de ser possível o `xbps-install` para a RAM.
  **Corrida do GitHub sem "publish" com o `xbps` retirado (24/11/2026, 45300897899, commit `a210d45`):** `PASS
  check`, `PASS xdelta-window`, `PASS build` (31 min), `PASS check-build` (inclui "sem `xbps-install` na imagem" e
  "pkgdb em `/var/db/xbps`"), `PASS vm-failure-tests` (4 casos: os slots arrancam com o pkgdb só de leitura),
  `Not published (-n)`. Não houve repetição do build. Por ver: a sessão live (o CI não a arranca) e o pkgdb da
  camada live. Falta o Daniel decidir juntar ao `main`.
  **O que o CI não cobre e o runbook cobre (`immutable/tools/VALIDAR-ISO.md`, 10 pontos PASS/FAIL):** arrancar a
  sessão live da ISO e correr o Calamares até ao fim. Nada do que corre na live ou no Calamares chama o `xbps`
  (verificado no código: a sequência do `immutable/calamares/settings.conf` não tem `packages` nem `localecfg`;
  o `data/issue` não é instalado, a linha do `mklive.sh:780` está comentada; o `d77-welcome` e o resto de
  `common/` com `xbps-install` não vão na imagem; o `.auto.sh` só o nomeia num comentário); o initramfs da ISO é
  gerado antes do passo e continua igual. Mesmo assim fica como verificação obrigatória antes da ISO de
  6 de janeiro. **Alternativa "tirar do PATH" avaliada e rejeitada:** os programas estão em `/usr/bin`, que está
  no PATH de todos; escondê-los obrigava a movê-los (o mesmo passo, no mesmo sítio do build, e quem os chamasse
  por nome falhava igual), só valia para shells interativas (não para `sudo` nem scripts) e deixava os ficheiros
  na imagem. O risco é o mesmo que apagar e a complexidade maior.
  **Decisão do Daniel (24/11/2026): testar a ISO antes de integrar.** Roteiro para o Claude no CLI do Acer:
  `immutable/tools/VALIDAR-ISO-SEM-XBPS.md` (mudança de branch, fase 1 automática, ISO live, Calamares, sistema
  instalado, 10 pontos PASS/FAIL, e a regra: **tudo PASS integra no `main`; algum FAIL o `main` fica com o
  `xbps`**). Para o Claude ver a VM, `immutable/tools/ppm2png.py` converte as capturas do QEMU em PNG (4 testes
  em `test-ppm2png.sh`; o teste apanhou um ciclo infinito com ficheiros que não são PPM, corrigido).
  **Validação da ISO sem `xbps` no Acer (24/11/2026, roteiro `VALIDAR-ISO-SEM-XBPS.md`, versão `20261124.1`,
  QEMU UEFI, disco raw de 24 GB):** fase 1 (`weekly-release.sh -n`): `PASS check`, `PASS xdelta-window`,
  `PASS build`, `PASS check-build`, `PASS vm-failure-tests`, `Not published (-n)`.

  | # | Verificação | Resultado |
  |---|---|---|
  | 1 | A ISO arranca até ao ambiente de trabalho | PASS |
  | 2 | O Calamares abre sozinho | FAIL, problema antigo (abaixo) |
  | 3 | Live: `command -v xbps-install xbps-query` vazio | PASS (sai com 1) |
  | 4 | Live: `/var/db/xbps/pkgdb-*.plist` existe | PASS (`pkgdb-0.38.plist`) |
  | 5 | Calamares (Erase disk) até ao fim | PASS ("All done.") |
  | 6 | SDDM e entrada na sessão | PASS |
  | 7 | `IMAGE_VERSION` | PASS (`20261124.1`) |
  | 8 | Instalado: `command -v xbps-install` vazio | PASS (e `calamares` também não existe) |
  | 9 | Registo do boot-ok | PASS (`slot A is the confirmed slot, nothing to do`) |
  | 10 | `d77-update check` | PASS (`current 20261124.1`) |

  **Ponto 2, causa (não vem desta branch):** o `.auto.sh` (abre o Calamares e o `d77-welcome`) é copiado para o
  `/etc/skel` e para a pasta do utilizador live, mas **nada o corre no Plasma**: procurado na imagem construída
  (base, camada live e initramfs da ISO, incluindo o `01-adduser.sh` que cria o `anon`), não há entrada em
  `autostart` nem outra chamada; o `d77-welcome` só o apaga. A janela de boas-vindas também não aparece. O Daniel
  confirmou que esta ISO não tem entrada para ele. A branch não mexe no `.auto.sh`, portanto o `main` tem o mesmo
  comportamento. A corrigir à parte (por exemplo, um `.desktop` em `/etc/xdg/autostart` só na camada live).
  **Outros reparos:** a VM esteve ~45 min parada antes da primeira captura e o ecrã estava desligado
  ("Display output is not active"), sem acordar com teclas enviadas pelo monitor do QEMU; depois de um
  `system_reset` arrancou normalmente. O `ppm2png.py` dava capturas inclinadas quando a largura × 3 não é
  múltipla de 4 (o QEMU acrescenta 2 bytes por linha com 738 px); corrigido, com teste novo (falha sem a
  correção, passa com ela).
  **Integrado no `main` (24/11/2026, decisão do Daniel):** o único FAIL (ponto 2) não vem desta branch, por
  isso integra-se apesar da regra do roteiro. Documentação pública atualizada no mesmo dia (`immutable-docs`
  `d11f1d2`: `overview.md`, `troubleshooting/index.md`, `choosing-method.md`): não há gestor de pacotes na
  imagem, nem na live; a lista de pacotes fica em `/var/db/xbps`, só de leitura.
  **`.auto.sh` e `d77-welcome` (verificado na ISO `20261124.1`):** o `.auto.sh` está no `/etc/skel` da **base**,
  por isso vai para a pasta de todos os utilizadores, na live e nos sistemas instalados; nada o corre. O
  `d77-welcome` e o `lib-d77-welcome/` **não estão na imagem** (nem na base nem na camada live), mas o
  `.auto.sh` chama `d77-welcome --open`. As outras duas linhas (`xdg-user-dirs-update`) já são feitas pelo
  `/etc/xdg/autostart/xdg-user-dirs.desktop` do pacote.
  **Decisão do Daniel (24/11/2026): sai o `.auto.sh`; na live, ícone "Install d77void" no ambiente de trabalho**
  (em vez de abrir o Calamares sozinho). O `mkd77.sh` deixa de copiar o `.auto.sh` para o `/etc/skel` e põe
  `immutable/live/install-d77void.desktop` (`Exec=sudo -E calamares`, como o lançador do pacote) em
  `/etc/skel/Desktop/` **da camada live**, com permissão 755 (sem ela o Plasma pergunta se se confia no ícone).
  Só chega ao `anon`: a camada live está montada no `pre-mount` (`dracut/live-layer/d77-live-layer.sh`) e o
  utilizador é criado depois, no `pre-pivot` (`01-adduser.sh`); o sistema instalado não tem a camada. O
  ambiente de trabalho do Plasma é uma vista de pasta (`org.kde.plasma.folder`), que mostra o `~/Desktop`.
  `check-update-build.sh` ganhou 3 verificações (sem `.auto.sh` no skel, sem ícone na imagem instalada, ícone
  executável na camada live); na ISO `20261124.1` dão FAIL nas duas esperadas, como devem.
  **Validado no Acer no mesmo dia (24/11/2026, novo build `20261124.1` do commit `8766961`, a pedido do Daniel):**
  `weekly-release.sh -n` todo PASS, incluindo as 3 verificações novas. VM UEFI com disco novo de 24 GB, os 10
  pontos de `VALIDAR-ISO.md`: **todos PASS**. Ponto 2: o ícone "Install d77void" aparece na live e o duplo
  clique abre o Calamares sem perguntar se se confia no ícone. Na live e no sistema instalado não há `.auto.sh`
  na pasta pessoal nem `xbps-install`/`xbps-query`; o sistema instalado não mostra o ícone; `IMAGE_VERSION`,
  boot-ok (`slot A is the confirmed slot`) e `d77-update check` (`current 20261124.1`) corretos.
  **Sem instalação numa máquina extra (decisão do Daniel, 24/11/2026):** as mudanças não dependem do hardware.
  **Publicada a `20261130.1` (30/11/2026, 04:29 UTC, a primeira sem `xbps`):** imagem de **2625 MiB** (mais 26 MiB
  que a `20261123.1`, apesar de já não ter o `xbps`: a semana trouxe mais) e deltas de **465 MiB** a partir da
  `20261123.1` e **511 MiB** a partir da `20261116.1`. O Librebox e o NV41 foram atualizados nesse dia (o
  Daniel forçou o início do `stage`, por rapidez); os resultados nas máquinas ficam abaixo, quando chegarem.
  **T480s (fotografia do Daniel, 02/12/2026):** `IMAGE_VERSION="20261130.1"`, `command -v xbps-install` sem
  resultado (saída 1), boot-ok `09:33:40 slot B on trial, waiting for SDDM` e `09:33:55 slot B confirmed`
  (15 s, como sempre): **primeira versão sem `xbps` confirmada numa máquina real.** O registo do `d77-update`
  (`current`) não tem nenhuma linha da `20261130.1` (a última é `staged 20261123.1`, de 23/11): o `stage` desta
  versão não passou pelo serviço, ou a máquina esteve desligada entre 30/11 e 02/12. Por isso os 3 minutos e o
  aviso sozinhos continuam por ver. Librebox e NV41: atualizadas segundo o Daniel, sem saída ainda.
  **Explicação do registo (02/12/2026, Daniel):** o `stage` do T480s foi corrido à mão (a saída vai para o
  terminal, não para o registo do serviço) e interrompido com Ctrl-C a 01/12 porque a rede estava muito lenta,
  mesmo por cabo; retomou a 02/12 de onde ficara. É o comportamento desenhado (o `.part` e o `.part.ok` guardam
  o que está seguro no disco). **SourceForge lento:** a 24/11 mediu-se cada espelho a 15–110 KB/s; a esse ritmo o
  delta de 465 MiB leva mais de uma hora e uma imagem inteira de 2,6 GB horas. Ponto a ter em conta quando se
  decidir onde alojar as imagens depois da Technology Preview; os deltas é que tornam o ritmo suportável.
  **Barra de progresso no `stage` à mão (02/12/2026, pedido do Daniel, branch própria):** quem corre
  `sudo d77-update stage` num terminal fica sem ver se o download anda ou está parado. O `fetch_big` passa a
  mostrar o medidor do `curl` (percentagem, velocidade, tempo que falta) **só quando o stderr é um terminal**; o
  serviço, cujo registo não é um terminal, continua mudo e o registo não muda. `D77_PROGRESS=always|never` força.
  Retoma, tentativas e limite de paragem iguais. Testado: 5 verificações novas em `test-update.sh` (com um `curl`
  de ensaio) e à mão, com o `curl` verdadeiro, num pseudo-terminal (mostra o medidor) e num pipe (0 bytes de
  saída), com o ficheiro final igual ao de origem. Por ver: numa máquina real, com um download lento.
  **Integrado no `main` (02/12/2026, `e6070dd`, decisão do Daniel)**, sem build de teste do GitHub (o ambiente
  recusou lançá-lo; a mudança só atua com um terminal, o serviço e os testes em VM não têm). Chega às máquinas
  com a primeira versão semanal que o traga.
  **Pendente para segunda, 30/11/2026:** depois da atualização semanal de domingo (a primeira sem `xbps`), o
  Daniel corre nas três máquinas `grep IMAGE_VERSION /etc/os-release`, `command -v xbps-install` (vazio) e
  `sudo tail -2 /var/log/d77-boot-ok/current` (slot confirmado), e regista-se aqui o resultado.
  **`vkpurge` (24/11/2026, lido no `base-files` do Void; não se inspecionou a imagem publicada, os espelhos
  estavam a ~100 KB/s):** é um script do `base-files` (`/usr/bin/vkpurge`, essencial, não sai com o `xbps`). Apaga
  de `/boot` os kernels que não são o que está a correr nem de um pacote instalado (para saber isto chama
  `xbps-query -o`), os módulos em `/usr/lib/modules/<versão>` e corre os `kernel.d/*-remove`. **Sem o `xbps-query`
  perde essa verificação** e trata qualquer outro kernel como removível, mas só há um (o build instala o meta
  `linux`, que resolve num `linuxX.Y`, e cada imagem é feita do zero) e é o que corre, por isso não lista nem
  apaga nada; `/usr` é só de leitura e o `/boot` da raiz é volátil, e o kernel que arranca é a cópia em
  `/slots/X/vmlinuz`, fora da raiz. **Falta (não é imposto por nada):** `d77-install-slot:85-86` e
  `d77-update:368-369` usam `kernels[0]`, e o `check-update-build.sh` e o `mkupdate.sh` só exigem pelo menos um
  `vmlinuz`; uma imagem com dois kernels usaria o primeiro por ordem alfabética. Guarda possível: recusar
  imagens com mais de um `vmlinuz` ou de um `initramfs`.
- **Layering de pacotes XBPS** (à la `rpm-ostree install`): não entra na Technology Preview. Reavaliar depois de janeiro.
- **Camada exclusiva da live:** implementada e validada estruturalmente, no
  arranque BIOS/UEFI em QEMU e numa instalação Legacy BIOS em hardware real;
  Firefox e Calamares aparecem na live e ficam fora da base instalada.
- **Encriptação (LUKS):** fora da Technology Preview.
- ~~**Assinatura das imagens:** para a Technology Preview basta um checksum~~ → decidido a 04/10/2026: assinatura `minisign` desde a primeira publicação (decisão 5 das "Decisões fechadas").
- ~~**`e2fsck -p` em cada arranque:** o `d77-mount-root.sh` verifica a partição d77 sempre que arranca. É o comportamento correto, mas falta medir quanto atrasa o arranque no T480s; só se muda alguma coisa com números.~~
  **Fica como está (15/10/2026):** no T480s, com o sistema num SSD por USB, o Daniel não notou diferença
  significativa no arranque (no máximo 5–10 s, a olho). Numa partição limpa o `e2fsck -p` só lê o superbloco.

## Máquinas

- **Acer:** máquina principal de desenvolvimento. **Não usar para testes destrutivos.** Está em btrfs: o diretório de build precisa de `chattr +C` **antes** de ser populado (a flag só vale para ficheiros novos; já partiu ISOs antes, por CoW com o dracut). O build deve abortar se estiver em btrfs sem `+C`.
- **Parque a 12/10/2026:** Acer (d77void), NV41 e Librebox LT1000 (d77void Immutable), Vaio Core 2 Duo (devXd77),
  X61 (btw-d77), Z930 (au-d77), Legion (a77ien), T480s (sysvd77), MacBook Pro 8,1 (66-d77). Um sistema por máquina.
- **Toshiba Z930:** testes destrutivos. Foi a máquina Legacy BIOS das primeiras instalações e atualizações
  (05–06/10/2026); desde 12/10/2026 está com o au-d77, outro projeto do Daniel.
- **Librebox (LibreTrend, coreboot em modo Legacy):** substitui o Z930 como máquina Legacy de teste a partir de
  12/10/2026, instalada com a ISO `20261006.1` para receber as atualizações automáticas a partir daí.
  **LibreTrend Librebox LT1000, 12/10/2026:** instalação completa a partir da pen e arranque do disco interno pelo
  coreboot em Legacy sem problemas; primeira instalação em hardware com coreboot/SeaBIOS. Atualizou-se sozinho para
  a `20261012.1` (o primeiro download também foi cortado pelo SourceForge e retomou): às 13:15 o GRUB experimentou o
  slot B e o boot-ok confirmou-o 15 s depois do SDDM. O `grubenv` da tentativa única funciona com coreboot e SeaBIOS.
- **NovaCustom NV41 (Dasharo: coreboot com UEFI):** máquina de teste UEFI; atualizações automáticas confirmadas
  para a `20261006.1` e a `20261012.1`.
- **T480s:** está com o sysvd77 (12/10/2026). Uso diário do imutável a partir de dezembro, quando o rollback for fiável;
  teste do initramfs genérico, pela pen USB sem tocar no NVMe.
- **Legion** (NVIDIA + Intel, Legacy e UEFI): está com o a77ien (12/10/2026), outro projeto do Daniel; entra nos testes pela pen USB (`mkslotdisk.sh --usb`),
  sem tocar na instalação. Testa o `nouveau` fora do initramfs (ecrã pela Intel) e o arranque Legacy/BIOS, agora incluído e validado em VM na integração do instalador.
- **MacBook Pro 13" 2011** (MacBookPro8,1, só Intel HD 3000, EFI 64 bits da Apple; está com o 66-d77 desde 12/10/2026): as ISOs do d77void deixam-no **cinzento,
  sem chegar ao menu da tecla Option** (a do devXd77, só MBR/syslinux, chega lá). Suspeita: o layout híbrido do `mklive.sh`
  (`-isohybrid-gpt-basdat -isohybrid-apm-hfsplus`: MBR + GPT + APM, com o `xorriso` a reportar a GPT como *overlapping*).
  **Resultado a 29/09/2026:** com a pen Kingston DT microDuo (a Cruzer Blade deixa o firmware cinzento) e o layout novo
  da ISO, a live **arranca**: ecrã, teclado, trackpad e som funcionam; o GRUB é muitíssimo lento (os `insmod usbms` e
  `usb_keyboard` na configuração embebida passam a leitura para o driver USB do GRUB, e o `search --file` percorre todos
  os discos). Falta o wifi (`b43`). Com o GRUB corrigido (`837e7ca1`) o arranque ficou muito mais rápido no Mac:
  validado. Layout da ISO + GRUB levados também para o d77void (`497f3121`); a ISO `fluxbox` do d77void arranca
  perfeitamente neste Mac (29/09/2026), a primeira ISO do d77void a consegui-lo.
  Rede por cabo (BCM57765, `tg3`): o driver carrega e a interface sobe, mas fica em `NO-CARRIER` (`Link detected: no`),
  mesmo com o EEE desligado. O mesmo cabo funciona no Acer e o 66-d77 também não tinha rede por cabo neste Mac:
  provável avaria da porta Ethernet do Mac, não da distro (confirmar com o macOS, se estiver instalado).
  Com o cabo ligado ao arrancar, o firmware parece tentar o NetBoot e não chega ao rEFInd; ligar o cabo depois.
  Nota: o initrd da **live** tem 234 MB (o `nouveau` puxa o firmware GSP da NVIDIA, como no slot antes); tirá-lo, e
  eventualmente zstd em vez de xz (descomprime muito mais depressa em CPUs antigos), tornaria a live ainda mais rápida.
  **O 66-d77 arranca neste Mac** e usa o layout do Arch (`iso-builder/scripts/build-iso.sh`, `_make_iso`): `-partition_offset 16`,
  ESP anexada como partição GPT (`-append_partition 2 <ESP GUID> … -appended_part_as_gpt`, `-e --interval:appended_partition_2:all::`),
  sem APM. Correção: levar esse layout para o `mklive.sh` (imutável e d77void) e testar no Mac.
  Wifi: BCM4331 → driver `b43` + firmware extraído pelo `b43-fwcutter` (no 66-d77 foi posto à mão em `/lib/firmware`).
  No imutável `/usr/lib/firmware` é só de leitura, e o firmware não deve ir na imagem (a Broadcom não o deixa
  redistribuir: o Debian só o extrai na máquina do utilizador, com o `firmware-b43-installer`).
  **Decisão:** este Mac é plataforma de teste da live e do instalador (apanha os firmwares mais caprichosos), não alvo de
  uso diário do imutável. No 66-d77 o firmware teve de chegar por pen USB (sem wifi e com a porta Ethernet avariada).
  **Ideia para depois de janeiro:** firmware extra por máquina em `/var` (persistente), com `firmware_class.path=` na
  linha do kernel; serve para este `b43` e para outro hardware raro, sem mexer na imagem.
- **Testes em hardware real:** sempre por pen USB primeiro; a instalação no disco interno fica para o Z930.

## Calendário

- **Outubro:** poda, SquashFS plana, verificação do `+C`, imagem Plasma com branding e módulo dracut `d77-immutable` concluídos a 29/09. Integração do Calamares concluída e testada em VM em UEFI e Legacy BIOS a 02/10; primeiro build limpo concluído no mesmo dia e depois instalado com sucesso em bare metal Legacy BIOS. A camada exclusiva da live com Firefox + Calamares também ficou implementada, arrancou em BIOS/UEFI em QEMU e foi instalada em hardware real: ambos aparecem na live e ficam fora da base instalada. Falta repetir o percurso completo em bare metal UEFI.
- **Novembro:** testes em hardware real. O slideshow ficou fechado a 03/10. A instalação por slots, `/state`, ESP/BIOS, GRUB com tema, overlays persistentes e Flatpak/distrobox já foi antecipada e validada em VM.
- **Dezembro:** `d77-update` + boot-ok + rollback automático, publicação das imagens no SourceForge, hardware real (Z930, depois T480s), testes partindo coisas de propósito.
- **Até 6 de janeiro:** uso diário, só correções, documentação mínima.

## Documentação para utilizadores (15/10/2026)

Repositório público `d77void/immutable-docs` (local em `~/Remaster/immutable-docs`), em inglês, licença
CC BY-SA 4.0, gerado com mdBook e publicado em https://d77void.github.io/immutable-docs/ pelo GitHub Pages
(workflow `pages.yml`). Segue o plano do Daniel (`PLANO_D77VOID_IMMUTABLE_DOCS.md`: Markdown como fonte
única, só leitura, sem IA nem leitor próprio por agora). Primeira entrega: "What d77void Immutable is",
"A/B slots and updates", "Checking an update" e "Where to install applications", confrontados com o código
e a imagem `20261015.1`; correr uma AppImage numa instalação real está marcado como não verificado.
Segunda entrega no mesmo dia: "What is kept", "Recovery", "Services" e "Common problems" (a recuperação pela
entrada de fábrica marcada como não verificada). **Cópia na wiki do SourceForge** (pedido do Daniel): o workflow
`wiki.yml` corre `tools/sf-wiki-sync.py` a cada mudança em `src/` no `main` e escreve cada página como
"Immutable - <título>", mais o índice "Immutable Docs"
(https://sourceforge.net/p/d77void/wiki/Immutable%20Docs/), com o token `SF_WIKI_TOKEN` criado pelo Daniel. Só
num sentido: escreve-se no GitHub, a wiki é sobrescrita. A wiki põe `h-` antes dos ids das secções; o script
converte as ligações, e todas foram verificadas nas páginas publicadas.
**Terceira entrega (12/11/2026, a pedido do Daniel, escrita como se o esquema já estivesse em uso há um
mês, sem marcas de versão, porque ainda não há ISOs para ninguém descarregar):** deltas, primeira verificação
aos 3 minutos e repetição aos 10 (`d77void/immutable-docs`, commit `d0b3e14`): `slots-ab.md` (passos 1 a 3),
`verify-update.md` (passos 5 e 6, com as linhas novas do registo) e `troubleshooting/index.md`. Confrontado com o
`d77-update` (as mensagens do registo são as do código). Marcado como não verificado numa instalação real: a
atualização por delta (frase na própria página, como a regra do repositório pede). O tempo de reconstrução
"cerca de 10 segundos" é o medido num contentor com disco rápido. Os fluxos `pages` e `wiki` arrancaram com o push.
**Regra:** uma mudança no d77-immutable que se veja do lado do utilizador (mensagens dos registos, avisos,
menu do GRUB, comandos, caminhos) atualiza a página respetiva no mesmo dia.

## Próximos passos

1. ~~Instalação em bare metal Legacy BIOS com a ISO limpa de 02/10~~ concluída:
   arranque, instalação, persistência de Flatpaks, Distrobox, Steam e integração
   de aplicações do contentor no Plasma validados. Falta repetir em UEFI quando
   houver hardware disponível; não repetir este percurso em máquina virtual.
2. ~~Instalar a ISO com a camada live em hardware real e confirmar a separação~~
   concluído: Firefox e Calamares estão na live; Firefox nativo e Calamares não
   estão na base instalada; o Firefox Flatpak foi instalado automaticamente no
   primeiro arranque com rede. O percurso UEFI continua incluído no ponto 1.
3. ~~Substituir as imagens herdadas do slideshow por conteúdo próprio~~
   concluído: seis slides próprios apresentam apenas funções existentes e o
   branding usa agora o logótipo D77 em vez do ícone genérico do Calamares.
4. Implementar as atualizações segundo as "Decisões fechadas" da secção
   Atualizações (~~definir o formato do manifesto~~; ~~fechar a proposta de
   publicação, descoberta e rollback~~): lado do build em outubro, lado da
   máquina em novembro, testes de falha em VM em dezembro. A publicação real
   será feita no SourceForge.
5. ~~Testar em hardware real pela ordem definida: Z930, Legion e T480s; medir o
   initramfs no T480s/coreboot antes de decidir sobre Plymouth.~~ Feito com outras
   máquinas (o Z930 e o Legion passaram a outros projetos): NV41, Librebox LT1000 e
   T480s por USB, todos com a atualização automática confirmada; Plymouth incluído.

### 07/12/2026: o weekly 20261207.1 falhou no passo `check` na CI (por diagnosticar)

O run agendado de 07/12 parou em `FAIL check` e não publicou (as máquinas ficam
na 20261130.1; nada se estraga). O `check.sh` passa aqui (639 PASS, `main` em
e31d253), por isso a causa deve ser uma ferramenta mais nova no contentor Void
da CI (suspeita: shellcheck 0.12). Para a próxima vez o log mostrar a causa sem
descarregar o artefacto, o `weekly-release.sh` passa a imprimir as últimas 30
linhas (sem PASS) do passo que falha. Falta: ver o `check.log` do artefacto
`weekly-logs` ou correr de novo com esta alteração.

Causa confirmada (07/12/2026, `check.log` do artefacto): o shellcheck 0.12 da CI
tem avisos novos que o 0.9 local não tem: SC2336 (`cp -r` → `cp -R`, em
`d77-install-slot` e `test-update.sh`), SC2115 (`rm -rf "$var/..."` → `${var:?}`,
em `test-update.sh` e `test-weekly.sh`) e SC2337 (`grep -q` num pipe, em
`test-update.sh`). Corrigido. O 0.12 não está instalado na máquina de
desenvolvimento, por isso a confirmação final é o próximo run na CI.

07/12/2026, segundo run sem publish (47772986562): o shellcheck passou (as
correções do 0.12 resultaram), mas falharam os testes de deltas em
`test-update.sh` e `vmdelta` no contentor da CI. O primeiro erro ficou fora do
excerto do log (só as últimas 30 linhas). O `weekly-release.sh` passa a mostrar
as primeiras 40 linhas sem PASS. Causa por apurar com o `check.log`.

07/12/2026, `check.log` do segundo run: 93 FAIL em testes que assinam com o
minisign; o primeiro é "newer version available" por falta de
`latest.json.minisig`. Na CI o `minisign -S` não deixa a assinatura (causa por
apurar; aqui o minisign é o 0.11). Acrescentado em `test-update.sh` um teste
que assina um ficheiro e, se falhar, escreve a versão do minisign e o erro.
Aviso à parte: Node 20 obsoleto em `actions/checkout@v4` e
`actions/upload-artifact@v4` (só aviso; subir versão depois).

Causa confirmada (07/12/2026, terceiro run): o contentor da CI instalou o
**minisign 2.0.0** (lançado a 05/12). Sem `-E`, o `minisign -G` cria chaves
pós-quânticas (SLH-DSA) e as assinaturas vão para `<ficheiro>.minisig2`, que o
minisign 0.12 e anteriores não verificam. As nossas chaves reais (Acer e CI) são
Ed25519 e continuam a dar `.minisig`; só os testes geravam chaves novas sem `-E`
(`test-update.sh`, `vm-delta-case.sh`). Corrigido com `-G -E` (com alternativa
para o 0.11). O que fica por verificar: que o minisign 2.0 assina com a chave
real Ed25519 em `.minisig` e que o `d77-update` o verifica; o run da CI mostra-o.
Ao gerar chaves de atualização no futuro, usar sempre `-E` (`keys/README.md`).

### 07/12/2026: 20261207.1 publicada (run #45) depois de três falhas de CI

O weekly de 07/12 falhou três vezes na CI por mudanças nas ferramentas do
contentor Void (que atualiza tudo a cada run), não por código nosso:
1. **shellcheck 0.12**: avisos novos SC2336, SC2115, SC2337 (corrigidos).
2. **minisign 2.0.0** (lançado a 05/12): `minisign -G` sem `-E` cria chaves
   pós-quânticas e assina para `.minisig2`, que o minisign 0.12 e anteriores
   não verificam. As chaves reais são Ed25519 e não mudam; os testes passaram a
   gerar chaves com `-G -E`. Chaves de atualização novas: sempre com `-E`.
3. O diagnóstico exigiu ver o início do `check.log`: o `weekly-release.sh`
   passou a imprimir as primeiras 40 linhas sem PASS do passo que falha.

Run #44 (sem publish) e #45 (com publish), commit 440501b: `check`,
`xdelta-window`, `build`, `check-build`, `vm-failure-tests`, `publish` e
`public-check` todos PASS. O minisign 2.0 assinou com a chave Ed25519 da CI em
`.minisig` e a verificação pública passou. Deltas: 515 MiB desde 20261123.1 e
328 MiB desde 20261130.1.
Por fazer: subir `actions/checkout` e `actions/upload-artifact` (aviso Node 20);
confirmar nas máquinas a atualização 20261130.1 → 20261207.1 pelo delta.
