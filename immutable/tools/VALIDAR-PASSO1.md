# Validar o passo 1 das atualizações numa máquina real

Runbook para executar na máquina de build (não num container), de preferência
por uma sessão do Claude Code aberta no clone do `d77-immutable`. Confirma, com
um build real do Plasma, o que foi testado só com imagens de ensaio a
04/10/2026: versão gravada na imagem, contas de sistema estáveis entre builds e
`mkupdate.sh`. O desenho está em `PLANO.md`, secção Atualizações, "Decisões
fechadas".

## O que precisa de uma pessoa

Quem executa este runbook pára e pede à pessoa, sem contornar:

Desde 05/10/2026 a chave (`1D44737568D83ACB`) já existe, sem password, e o
`sudo` do Acer não pede password: o passo 1 salta-se e os restantes correm sem
ninguém presente, automaticamente, com `immutable/tools/validar-passo1.sh`.

- **`sudo`**: o `mkd77.sh` corre como root. Se o `sudo` pedir password, pedir
  à pessoa que a introduza no terminal ou que corra ela própria o comando.
- **Password da chave `minisign`** (passo 1 e passo 4): o `minisign` pede-a no
  terminal. Nunca criar a chave sem password (`-W`) sem a pessoa o decidir.
- **Envio para o SourceForge** (passo 7): publica ficheiros e usa as
  credenciais da pessoa. Só com autorização explícita, e só para uma pasta de
  teste.

A chave privada nunca entra no repositório, em logs nem em mensagens.

## Variáveis

```sh
cd ~/d77-immutable            # ajustar ao caminho do clone
D=$(date -u +%Y%m%d)           # data do build; as versões são $D.1 e $D.2
D77REPO=https://sourceforge.net/projects/d77void/files/d77void-repo
KEY=~/.minisign/d77void-update.key
PUB=immutable/keys/d77void-update.pub
```

Cada build demora bastante e ocupa vários GB em `build/`; confirmar antes que
há pelo menos 20 GB livres no disco do clone (`df -h .`).

## 0. Preparar

```sh
git pull
sudo xbps-install -Sy minisign xorriso squashfs-tools rsync
git status --short            # tem de estar limpo antes de começar
test ! -e immutable/accounts/x86_64/plasma || echo "JÁ EXISTE UMA SEMENTE DE CONTAS"
```

Se a semente de contas já existir, parar e perguntar à pessoa: o primeiro
build deste runbook tem de correr sem ela.

## 1. Chave de assinatura (só se ainda não existir)

Se `$PUB` já estiver no repositório e `$KEY` existir, saltar este passo.

```sh
mkdir -p ~/.minisign && chmod 700 ~/.minisign
minisign -G -p "$PUB" -s "$KEY"          # a pessoa escolhe a password
git add "$PUB"
git commit -m "keys: d77void update public key"
```

Lembrar a pessoa de guardar uma cópia da chave privada e da password fora da
máquina (ver `immutable/keys/README.md`).

## 2. Primeiro build, sem semente de contas

```sh
sudo ./mkd77.sh -R "$D.1" -r "$D77REPO" -b plasma -- -T d77void
ISO1=d77void-live-x86_64-$D-plasma.iso
mv "$ISO1" "${ISO1%.iso}-1.iso"; ISO1=${ISO1%.iso}-1.iso
immutable/tools/check-update-build.sh "$ISO1" "$D.1"
```

O `mv` evita que o segundo build escreva por cima desta ISO (o nome só depende
da data). Esperado: todas as linhas `PASS` (sem verificação de contas, porque
não há semente).

## 3. Gerar a atualização da versão 1

```sh
immutable/tools/mkupdate.sh -k "$KEY" "$ISO1"
minisign -Vm "release-updates/x86_64/plasma/$D.1/manifest.json" -p "$PUB"
minisign -Vm "release-updates/x86_64/plasma/latest.json" -p "$PUB"
ls -l immutable/accounts/x86_64/plasma/
```

Esperado: as duas assinaturas verificadas e `passwd` e `group` em
`immutable/accounts/x86_64/plasma/`. Confirmar que a `root.sqfs` publicada é a
da ISO:

```sh
xorriso -osirrox on -indev "$ISO1" -extract /LiveOS/squashfs.img /tmp/r1.sqfs
cmp /tmp/r1.sqfs "release-updates/x86_64/plasma/$D.1/root.sqfs" && echo IGUAL
rm -f /tmp/r1.sqfs
```

Fazer commit da semente:

```sh
git add immutable/accounts/x86_64/plasma
git commit -m "accounts: x86_64/plasma $D.1"
```

## 4. Segundo build, com a semente

Este é o teste principal: o build tem de manter todos os UIDs/GIDs.

```sh
sudo ./mkd77.sh -R "$D.2" -r "$D77REPO" -b plasma -- -T d77void
ISO2=d77void-live-x86_64-$D-plasma.iso
mv "$ISO2" "${ISO2%.iso}-2.iso"; ISO2=${ISO2%.iso}-2.iso
immutable/tools/check-update-build.sh "$ISO2" "$D.2" immutable/accounts/x86_64/plasma
```

Esperado: o build termina sem `accounts: the image changed system accounts`
e todas as linhas são `PASS`, incluindo `passwd keeps every seed account` e
`group keeps every seed account`. Contas novas aparecem como `(new: ...)` e
não são erro.

## 5. Recusas do `mkupdate.sh`

```sh
immutable/tools/mkupdate.sh -k "$KEY" "$ISO1"; echo "rc=$?"   # já publicada: tem de falhar
immutable/tools/mkupdate.sh -k "$KEY" "$ISO2"; echo "rc=$?"   # mais recente: tem de passar
```

Esperado: o primeiro falha com `already exists; a version is never
republished`; o segundo cria `release-updates/x86_64/plasma/$D.2/` e atualiza
o `latest.json` para `$D.2`. Fazer commit da semente outra vez se mudou
(`git status immutable/accounts`).

## 6. Arranque da imagem

A versão nova não pode mudar o comportamento da imagem. Arrancar a `$ISO2`
numa VM (QEMU, UEFI) até ao SDDM e, num terminal da sessão live:

```sh
grep IMAGE_ /etc/os-release
```

Esperado: `IMAGE_ID="d77void-plasma"` e `IMAGE_VERSION="$D.2"` (com a data
real). Não é preciso instalar.

Confirmar também que o `d77-update` vem na imagem, com o canal certo:

```sh
grep CHANNEL /usr/share/d77/update.conf     # CHANNEL=x86_64/plasma
ls -l /usr/share/d77/d77void-update.pub      # a chave do passo 1
d77-update check                             # erro de download é normal sem publicação
```

## 7. Envio para o SourceForge (opcional, só com autorização)

Só depois de a pessoa autorizar e indicar uma pasta de teste, por exemplo
`/home/frs/project/d77void/immutable-test`:

```sh
immutable/tools/mkupdate.sh -k "$KEY" -o /tmp/upd-test \
	-u "<utilizador>@frs.sourceforge.net:/home/frs/project/d77void/immutable-test" "$ISO2"
```

Objetivo: confirmar se o `rsync --mkpath` funciona no SourceForge (exige
rsync 3.2.3 ou mais recente nos dois lados). Se falhar por causa do
`--mkpath`, registar o erro; a correção é criar a pasta antes por `sftp`.

Depois do envio, confirmar que o `d77-update` consegue ler a pasta de teste
pelos mirrors do SourceForge, a partir da sessão live da `$ISO1` (versão mais
antiga) numa VM com rede:

```sh
sudo mkdir -p /etc/d77
echo 'URL=https://downloads.sourceforge.net/project/d77void/immutable-test' |
	sudo tee /etc/d77/update.conf
d77-update check      # esperado: available $D.2
```

Se falhar, registar a mensagem e a saída de
`curl -sSIL https://downloads.sourceforge.net/project/d77void/immutable-test/x86_64/plasma/latest.json`,
que mostra os redirecionamentos.

Confirmar também a retenção, que usa `rsync --list-only` e `--delete` com um
filtro por versão: publicar para a mesma pasta de teste quatro versões
seguidas (`$D.3` a `$D.6`, construídas ou reaproveitando a `$ISO2` com
`-R` diferente) e verificar com `rsync --list-only` que ficam só as 3 mais
recentes, o `latest.json` e a sua assinatura.

## Registar o resultado

No fim, acrescentar ao `PLANO.md`, a seguir a "Build com camada exclusiva da
live", uma secção no formato de "Build limpo de referência":

- data, commit de partida e comandos usados;
- nomes, tamanhos e SHA-256 das duas ISOs (`sha256sum`);
- saída das duas execuções do `check-update-build.sh`;
- contas novas entre as duas versões, se houver;
- resultado dos passos 5, 6 e 7 (ou "não executado").

Atualizar também o ponto 1 da "Ordem de trabalho" em "Decisões fechadas": de
"Falta: ... confirmar tudo num build real do Plasma" para o resultado.

Fazer commit de `PLANO.md` e de `immutable/accounts/` e enviar para o `main`.
Nunca fazer commit de ISOs, de `release-updates/` (está no `.gitignore`) nem
da chave privada.

## Se algo falhar

- **`accounts: the image changed system accounts`**: copiar a lista que o
  build imprime antes desta linha (contas e números) e não apagar a semente
  para forçar o build. É exatamente o problema que esta verificação apanha.
- **`invalid release`**: a versão tem de ser `AAAAMMDD.N`, com `N` sem zeros à
  esquerda.
- **Uma linha `FAIL` no `check-update-build.sh`**: registar a saída completa.
- Em qualquer falha, guardar o fim do log do build (`tail -n 100`) e parar
  antes de passar ao passo seguinte.

## Limpeza

```sh
rm -rf release-updates /tmp/upd-test
```

As ISOs podem ser apagadas depois de registado o resultado. A semente de
contas e a chave pública ficam no repositório.
