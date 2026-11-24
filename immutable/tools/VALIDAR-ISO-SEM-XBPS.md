# Validar a branch sem `xbps` (roteiro para o Claude no CLI do Acer)

Este ficheiro é para o Daniel dar ao Claude Code no Acer ("lê
`immutable/tools/VALIDAR-ISO-SEM-XBPS.md` e faz o que diz"). O Claude faz tudo o
que se pode fazer a partir do terminal; o Daniel só clica no instalador e
escreve as passwords. No fim há uma regra de decisão: **se tudo passar,
integra-se no `main`; se alguma coisa falhar, o `main` fica como está.**

## O que se está a validar

A branch `claude/charming-johnson-fpntb8` retira o `xbps` (os programas
`xbps`, `libxbps` e `xbps-triggers`) da imagem. Mantém a base de dados de
pacotes em `/var/db/xbps` (o arranque monta-a só de leitura). Por elegância, não
por espaço: o sistema instalado não instala pacotes. O CI do GitHub já passou
(build, `check-build` e `vm-failure-tests`, que arrancam o sistema instalado).
Falta o que o CI não faz: **arrancar a ISO live e correr o Calamares até ao
fim.** Ler antes a entrada "O `xbps` dentro da imagem" do `PLANO.md`.

Ficheiros que a branch muda em relação ao `main`: `mklive.sh` (opção `-X`),
`mkd77.sh`, `immutable/strip-xbps.sh`, `immutable/tools/check-update-build.sh`,
`immutable/tests/test-stripxbps.sh`, `immutable/tools/ppm2png.py`,
`immutable/tests/test-ppm2png.sh`, `PLANO.md` e estes roteiros.

## Regras para o Claude

- Seguir o `CLAUDE.md`. Falar com o Daniel em português europeu.
- **Não publicar nada** (nada de `mkupdate.sh -u`, nada para o SourceForge) e
  **não fazer commit nem push no `main`** antes do passo final e só se tudo
  tiver passado.
- Só discos de teste em `build/vm-iso/`. Nunca um disco físico, nunca
  `mkslotdisk.sh --usb`.
- Passwords (a do utilizador que o Daniel cria no Calamares): é o Daniel que as
  escreve na VM. Se alguma coisa pedir password ao Claude, parar.
- Registar cada resultado no `PLANO.md`, com data, na entrada do `xbps`.

## 1. Mudar para a branch

```sh
cd ~/<pasta do repositório d77-immutable>
git status --short            # tem de estar vazio; se não, parar e dizer ao Daniel
git fetch origin
git checkout claude/charming-johnson-fpntb8
git pull --ff-only origin claude/charming-johnson-fpntb8
git diff --stat origin/main   # tem de mostrar os ficheiros acima, e mais nenhum
git log --oneline -3
```

O `git diff --stat` tem de listar só esses ficheiros. Se o `main` tiver
avançado entretanto, `git rebase origin/main` e correr `immutable/tools/check.sh`
como utilizador normal antes de continuar.

## 2. Verificações automáticas (fase 1)

```sh
immutable/tools/check.sh                    # tem de acabar em ALL CHECKS PASSED
immutable/tools/weekly-release.sh -n        # build + verificações, sem publicar (~1 hora)
cat build/weekly/*/summary.txt | tail -12
```

Esperado no resumo: `PASS check`, `PASS xdelta-window`, `PASS build`,
`PASS check-build`, `PASS vm-failure-tests` e `Not published (-n)`. O `build`
precisa de vários GB livres em `build/`; se `build/` estiver em btrfs, tem de ter
`chattr +C` antes de ser populado (ver `CLAUDE.md`). A ISO fica em
`d77void-live-x86_64-AAAAMMDD-plasma.iso`, na raiz do repositório.

Se algum falhar, ir ao passo 7 (resultado). Se o `check-build` falhar por
`xbps-install` ou por falta da base de dados, é a mudança que está mal.

## 3. A ISO live numa VM (fase 2)

Dar ao Claude esta função para ver o ecrã da VM como imagem (o QEMU guarda o
ecrã num PPM e o `ppm2png.py` converte-o, sem dependências):

```sh
D=build/vm-iso; mkdir -p $D
shot() { # <nome>: guarda $D/<nome>.png com o ecrã atual da VM
	python3 - "$D/mon.sock" "screendump $PWD/$D/$1.ppm" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(0.3); s.recv(4096)
s.send((sys.argv[2] + "\n").encode()); time.sleep(1); s.close()
PY
	python3 immutable/tools/ppm2png.py "$D/$1.ppm" "$D/$1.png" && echo "$D/$1.png"
}
```

Depois, **raw** (não qcow2, para o host poder montar o disco no fim) e NVRAM
própria, como em `immutable/README.md`:

```sh
ISO=$(ls -t d77void-live-x86_64-*-plasma.iso | head -1)
truncate -s 24G $D/disk.raw
cp /usr/share/qemu/edk2-i386-vars.fd $D/vars.fd
qemu-system-x86_64 -enable-kvm -m 4G -smp 2 -cpu host -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/qemu/edk2-x86_64-code.fd \
  -drive if=pflash,format=raw,file=$D/vars.fd \
  -drive file=$D/disk.raw,format=raw,if=virtio \
  -cdrom "$ISO" -boot d -vga virtio -nic user -display gtk \
  -monitor unix:$D/mon.sock,server,nowait &
```

O Daniel vê a janela; o Claude usa `shot live1` e lê o PNG com a ferramenta de
leitura de imagens. Esperar ~2 minutos pelo arranque.

| # | Verificação | PASS se |
|---|---|---|
| 1 | A ISO arranca (GRUB e depois ambiente de trabalho) | o `shot` mostra o ambiente de trabalho |
| 2 | O Calamares abre sozinho | o `shot` mostra o assistente |
| 3 | Terminal da live: `command -v xbps-install xbps-query` | não imprime nada |
| 4 | Terminal da live: `ls /var/db/xbps/pkgdb-*.plist` | existe um ficheiro |

Os pontos 3 e 4 o Daniel escreve num terminal da VM e diz o resultado, ou o
Claude vê-os por `shot`.

## 4. Instalar com o Calamares (fase 3)

O Daniel percorre o assistente na VM (língua, teclado, disco de 24 GB, utilizador
e password, resumo) e instala. O Claude acompanha por `shot` e anota qualquer
erro que apareça.

| # | Verificação | PASS se |
|---|---|---|
| 5 | A instalação termina | o assistente diz que acabou, sem erro |

Depois desligar a VM (menu da VM ou `quit` no monitor).

## 5. O sistema instalado (fase 4)

Arrancar o mesmo disco **sem a ISO** (o mesmo comando, sem `-cdrom` e `-boot d`).
O Daniel entra no SDDM com o utilizador que criou. Depois desligar e o Claude
lê o disco a partir do host (como o `vm-failure-tests.sh`):

```sh
sudo losetup -fP --show $D/disk.raw       # anotar /dev/loopN
sudo mkdir -p /mnt/d77 && sudo mount /dev/loopNp2 /mnt/d77
sudo cat /mnt/d77/state/var/upper/log/d77-boot-ok/current | tail -5
ls /mnt/d77/slots/A/ ; sudo umount /mnt/d77 ; sudo losetup -d /dev/loopN
```

| # | Verificação | PASS se |
|---|---|---|
| 6 | Chega ao SDDM e entra | ambiente de trabalho (`shot`) |
| 7 | `grep IMAGE_VERSION /etc/os-release` (terminal da VM) | a versão da ISO |
| 8 | `command -v xbps-install` (terminal da VM) | não imprime nada |
| 9 | O registo do boot-ok (acima) | tem `slot A is the confirmed slot` ou `slot A confirmed` |
| 10 | `d77-update check` (terminal da VM, com a rede da VM) | `current <versão>` |

Opcional, se o Daniel quiser: repetir tudo em Legacy BIOS (sem os dois
`-drive if=pflash`, disco novo).

## 6. Se um ponto falhar

Não "arranjar" por conta própria. Guardar o `shot` do erro, o `dmesg` e o
registo do Calamares (`/root/.cache/calamares/session.log` na live), registar
no `PLANO.md` qual ponto falhou e porquê, e dizer ao Daniel. Os pontos 3, 4 e 8
são os do `xbps`; os restantes eram o percurso normal e já estavam validados.

## 7. Resultado e decisão

Escrever no `PLANO.md`, na entrada do `xbps`, a tabela dos 10 pontos
(PASS ou FAIL) e a data.

**Todos PASS (fase 1 e pontos 1 a 10): integrar no `main`.**

```sh
git checkout main
git pull --ff-only origin main
git merge --ff-only claude/charming-johnson-fpntb8     # se não for ff, rebase da branch e repetir check.sh
immutable/tools/check.sh                               # ALL CHECKS PASSED, como utilizador normal
git push origin main
```

Depois atualizar a documentação pública (`immutable-docs`, `src/getting-started/overview.md`,
por volta da linha 30): onde diz que o `xbps-install` está na imagem mas não
muda nada, passa a dizer que não há gestor de pacotes na imagem, nem na sessão
live, e que a base de dados em `/var/db/xbps` fica só de leitura. Commit e push
no `main` do `immutable-docs`, e registar no `PLANO.md`.

**Algum FAIL: não integrar.** O `main` fica como está, com o `xbps` na imagem.
Registar o ponto que falhou e a causa conhecida no `PLANO.md` (na branch),
deixar a branch como está e dizer ao Daniel. Só se corrige com o acordo dele.
