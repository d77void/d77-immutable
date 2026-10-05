# Referências para as atualizações do d77void Immutable

Estudos feitos a 04/10/2026 ao código e à documentação de outros sistemas
imutáveis, para fundamentar o desenho das atualizações. Foram matéria-prima de
decisão: as decisões que deles resultaram estão no `PLANO.md`, secção
Atualizações, "Decisões fechadas", que prevalece sobre este documento.

## Flatcar e Xenia (04/10/2026)

Estudo do código-fonte dos dois projetos, para comparar com a proposta de atualizações do `PLANO.md`.

**Flatcar Container Linux** (o mais próximo da proposta):

- **Versão e destino:** a versão vem na imagem (`/usr/share/flatcar/release`);
  o servidor e o canal também (`/usr/share/flatcar/update.conf`, `SERVER=` e
  `GROUP=`), com sobreposição em `/etc/flatcar/update.conf`. `SERVER=disabled`
  desliga os downloads, mas os arranques continuam a ser confirmados. Usam um
  servidor Omaha (Nebraska); para o SourceForge basta o `latest.json` estático.
- **Rollback:** atributos GPT por partição (`priority`, `tries`, `successful`).
  Depois do download, a partição nova fica com `priority=2 tries=1`; o GRUB
  baixa `tries` ao arrancar; o `update-engine` marca `successful=1` ao fim de
  cerca de 2 minutos de funcionamento. É o modelo `d77_try`/`d77_trying` em
  atributos GPT em vez do `grubenv`.
- **Contas:** as contas de sistema ficam na imagem e são lidas pelo módulo NSS
  `usrfiles` (`passwd: files usrfiles`). Como há programas que leem o
  `/etc/group` diretamente, o `flatcar-tmpfiles` acrescenta ao `/etc` algumas
  contas e grupos da imagem (`root`, `core`, `docker`, `sudo`, `wheel`,
  `shadow`) que ainda não existam, comparando pelo nome. É a junção decidida no
  problema conhecido n.º 1. O módulo NSS não serve aqui: não está empacotado no
  Void e não funciona com musl.
- **`/etc`:** o mesmo overlay que o nosso, com `/usr/share/flatcar/etc` por
  baixo. A cada arranque apagam do upper os ficheiros iguais aos da imagem,
  para que um ficheiro regravado sem alterações não tape as atualizações
  seguintes; `/etc/.no-dup-update` desliga isto. As diferenças veem-se com
  `git diff --no-index /usr/share/flatcar/etc /etc`.

**Xenia Linux** (sobretudo exemplos do que evitar):

- Uma só imagem `root.img` e uma cópia `root.img.bak`, sem slots nem rollback
  automático: para voltar atrás edita-se a entrada do GRUB à mão.
- O `foxupdate` lê um `Manifest.toml` com variantes, ramos e nomes de ficheiro,
  mas compara a data de modificação do `root.img` local com o `Last-Modified`
  do HTTP e não verifica checksums. Confirma a versão explícita e o SHA-256 do
  nosso manifesto.
- O GRUB carrega o kernel e o initramfs de dentro do `root.img` com
  `loopback`, sem cópias à parte. Por testar com squashfs nas nossas máquinas
  e no limite do GRUB em coreboot.
- A atualização reinstala o GRUB a partir da imagem nova num chroot
  (`grub-install` e `grub-mkconfig`), por isso o próprio bootloader também é
  atualizado.
- Têm um `post_update.sh` para migrações, mas o utilizador corre-o à mão
  depois de reiniciar; não serve para iniciantes.

**Consequências para a proposta:**

1. `latest.json`: mantém-se. Servidor e canal em `/usr/share/d77/update.conf`,
   com sobreposição em `/etc` e a opção `disabled`, como no Flatcar.
2. Versão em uso: dentro da imagem, como no Flatcar; a data do ficheiro, como
   no Xenia, não serve.
3. Kernel e initramfs: o Xenia reforça a extração a partir da `root.sqfs`, ou
   o `loopback` direto, por testar.
4. `grubenv`: o modelo do Flatcar valida o desenho; um contador `tries` em vez
   de uma só tentativa é opcional.
5. Contas: confirmado pelo Flatcar.
6. Novo: o `d77-mount-root.sh` passa a apagar do upper de `/etc` os ficheiros
   iguais aos da imagem, com um ficheiro para desligar, como o Flatcar. O
   `d77-update` deve também atualizar os binários do GRUB, não só o tema e o
   `grub.cfg`, como o Xenia.

## Fedora Silverblue e openSUSE MicroOS (04/10/2026)

Estudo do código e da documentação do ostree, rpm-ostree, greenboot,
transactional-update e health-checker. Nenhum dos dois atualiza com imagens
inteiras, mas cada um resolve bem parte das nossas dificuldades.

**Fedora Silverblue (ostree):**

- **Publicação:** o repositório ostree são ficheiros estáticos por HTTP. O
  ficheiro `refs/heads/<ramo>` tem o checksum da versão atual, com um `summary`
  assinado; o cliente compara e descarrega só os ficheiros que mudaram, ou um
  delta estático entre versões. É o modelo do `latest.json`. O `ostree` existe
  no Void (2026.4).
- **Atualização automática:** `AutomaticUpdatePolicy=` no `rpm-ostreed.conf`,
  com `none`, `check` (só verifica), `stage` (descarrega e prepara o próximo
  arranque) e `apply` (também reinicia).
- **`/etc`:** junção a três no deploy. Os ficheiros não alterados seguem os
  novos valores da imagem; os alterados ficam como o utilizador os deixou. O
  nosso overlay, com a limpeza de ficheiros iguais do Flatcar, é equivalente.
  `ostree admin config-diff` corresponde ao `d77-etc-diff`. Como o ostree copia
  o `/etc` no deploy, precisa de repetir a junção ao desligar (*staged
  deployments*); o nosso `/etc` é partilhado entre slots e não precisa disso.
- **Contas:** contas de sistema em `/usr/lib/passwd`, lidas pelo `nss-altfiles`
  (não serve no Void nem com musl). No build, o `preserve-passwd` reutiliza o
  `passwd` da versão anterior para manter UIDs/GIDs entre builds, e o
  `check-passwd` faz o build falhar se uma conta mudar. Ver o problema
  conhecido n.º 9.
- **Rollback automático (greenboot, não vem ligado no Silverblue):** antes do
  reinício, `boot_counter=3` e `boot_success=0` no grubenv. O GRUB baixa o
  contador a cada arranque; ao chegar a 0, arranca a entrada anterior e marca
  `boot_counter=-1`, e o sistema completa o rollback. Se as verificações
  passarem, `boot_success=1` e o contador é apagado. As verificações são
  scripts em `check/required.d` (falha o arranque) e `check/wanted.d` (só
  avisa), com `green.d` e `red.d` para depois do resultado. O script do GRUB
  usa o módulo `increment`, um patch do GRUB do Fedora (`rhboot/grub2`) que não
  existe no GRUB oficial.

**openSUSE MicroOS e SLE Micro (transactional-update):**

- **Atualização:** sem imagens. Cria um snapshot btrfs da raiz, corre o
  `zypper dup` lá dentro e marca-o para o próximo arranque; a versão nova vem
  dos metadados dos repositórios, com um timer diário.
- **`/etc` e contas:** o `/etc` faz parte de cada snapshot (subvolume btrfs
  desde a versão 5.0; antes um overlay). Como os pacotes são instalados numa
  cópia do sistema real, as contas novas vão para o `passwd` verdadeiro. As
  alterações feitas entre o snapshot e o reinício são recuperadas com o
  `etc.syncpoint` e o serviço `transactional-update-sync-etc-state`. Não se
  aplica a nós, que não corremos XBPS no cliente.
- **Rollback (health-checker):** três passos que evitam ciclos de rollback.
  (1) Snapshot novo que nunca arrancou bem falha uma verificação: volta ao
  último snapshot bom. (2) Snapshot que já funcionou falha: provavelmente é
  temporário, reinicia uma vez. (3) Volta a falhar: para os serviços
  verificados e deixa a máquina ligada para se poder entrar e corrigir. Com
  GRUB sem BLS, guarda o último snapshot bom em
  `/var/lib/misc/health-check.state` e usa `health_checker_flag` no grubenv
  para detetar um arranque que não chegou ao fim.

**Consequências para a proposta:**

1. O ficheiro de ramo do ostree confirma o `latest.json` estático.
2. `update.conf` com política `none`, `check` ou `stage`; por omissão `stage`
   com notificação no Plasma.
3. `/etc`: com a limpeza de ficheiros iguais ficamos equivalentes ao ostree;
   não é preciso *staging*.
4. Contas: a junção por nome mantém-se e acrescenta-se a estabilidade dos UIDs
   no build (problema conhecido n.º 9).
5. Boot-ok: verificações em scripts, nossas em `/usr/lib/d77/check/` e do
   utilizador em `/etc`, divididas em `required.d` e `wanted.d`.
6. Rollback: os três passos do health-checker. Imagem nova falha → slot
   anterior; slot confirmado falha → reinicia uma vez; depois para e espera.
7. Contador no GRUB: manter `d77_try`. O `increment` é um patch do Fedora e
   não existe no GRUB oficial (ver "Só funcionalidades do GRUB oficial"); um
   contador, se for preciso, faz-se com uma cadeia de `if`.
8. ostree no d77: daria downloads só do que mudou no SourceForge, mas é uma
   mudança de arquitetura. Hipótese para depois de janeiro.
