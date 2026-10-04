# d77void Immutable: construir, instalar e usar

> [!WARNING]
> Projeto em desenvolvimento, a caminho de uma Technology Preview em janeiro de
> 2027. As atualizações automáticas ainda não estão prontas.

## Construir a ISO

### Requisitos

- Uma máquina Void Linux x86_64 (glibc) com acesso a `sudo`.
- Pelo menos 20 GB livres no disco onde está o clone; cada build demora
  bastante.
- O repositório de pacotes do d77void, que fornece o Calamares e o Distrobox
  (este último não existe nos repositórios do Void). O comando de build abaixo
  já o inclui com `-r`.

### Obter o código

```sh
git clone https://github.com/dani-77/d77-immutable
cd d77-immutable
git submodule update --init --checkout
```

### Construir

```sh
sudo ./mkd77.sh -R AAAAMMDD.N \
	-r https://sourceforge.net/projects/d77void/files/d77void-repo \
	-b plasma -- -T d77void
```

- `-b plasma` é a única variante imutável.
- `-R AAAAMMDD.N` é a versão gravada na imagem (por exemplo `20261103.1`). Sem
  `-R`, a versão fica `<data>.0`: serve para testes e nunca pode ser publicada
  como atualização.
- O script `./d77` é um atalho para o `mkd77.sh`, com as mesmas opções.

O resultado é `d77void-live-x86_64-<data>-plasma.iso`, com cerca de 3 GB. Para
confirmar o que ficou na imagem (versão, kernel, contas de sistema):

```sh
immutable/tools/check-update-build.sh d77void-live-x86_64-<data>-plasma.iso
```

Cada linha responde `PASS` ou `FAIL`.

## Instalar

### Requisitos da máquina

- x86_64, em UEFI ou Legacy BIOS.
- Pelo menos 4 GB de RAM.
- Um disco de pelo menos 24 GB, que é **apagado por inteiro**. São precisos
  dois slots com cerca de 3 GB cada, mais o espaço do utilizador.

### Passos

1. Gravar a ISO numa pen USB (por exemplo `sudo dd if=<iso> of=/dev/sdX bs=4M
   status=progress`, confirmando antes qual é o dispositivo certo).
2. Arrancar a máquina pela pen. A sessão live abre o Plasma com o utilizador
   `anon` (password `voidlinux`).
3. Abrir o instalador e seguir os passos: língua, fuso horário, teclado,
   disco e utilizador.
4. Reiniciar sem a pen.

O instalador cria automaticamente as partições: GPT com uma partição EFI em
UEFI, MBR em Legacy BIOS. Para instalar em Legacy BIOS num disco GPT, o disco
tem de ter já uma partição `bios_grub`. Para já não há opção de encriptação,
LVM, swap nem partições adicionais. A instalação não precisa de rede.

## Depois de instalar

- **Primeiro arranque com rede:** o Firefox é instalado sozinho a partir do
  Flathub.
- **Aplicações gráficas:** pelo Discover ou com `flatpak install flathub <app>`.
  Atualizam-se a qualquer momento, sem esperar por uma imagem nova.
- **Ferramentas de linha de comando e desenvolvimento:** dentro de um
  contentor Distrobox, por exemplo:

  ```sh
  distrobox create -n void -i ghcr.io/void-linux/void-glibc-full
  distrobox enter void
  ```

  Os contentores ficam em `~/.local/share/containers` e sobrevivem às
  atualizações do sistema.
- **`xbps-install` não funciona** no sistema instalado: `/usr` é só de leitura.
  O que faz falta no sistema entra numa imagem nova.
- **Configuração em `/etc`:** as alterações são guardadas e mantêm-se entre
  arranques e atualizações.

### Recuperar

O menu do GRUB tem uma entrada **factory /etc** que arranca com o `/etc` e o
`/var` de fábrica, mantendo as contas de utilizador. Serve para entrar e
corrigir uma configuração estragada; as alterações não são guardadas e o
arranque normal seguinte volta ao estado anterior.

## Atualizações

Ainda não disponíveis. Quando estiverem prontas, o sistema descarrega a imagem
nova para o slot que não está em uso, verifica a assinatura, avisa no Plasma
que é preciso reiniciar e, se a versão nova não chegar ao ecrã de login, volta
sozinho à anterior. O desenho completo está no `PLANO.md`, secção
Atualizações; a publicação de imagens está documentada em
[`immutable/README.md`](immutable/README.md).

## Testar sem instalar num disco real

Para desenvolvimento, `immutable/tools/mkslotdisk.sh` instala a partir de uma
ISO num ficheiro de disco em `build/` (para arrancar em QEMU) ou numa pen USB
(para testar hardware real sem tocar no disco interno):

```sh
sudo immutable/tools/mkslotdisk.sh d77void-live-x86_64-<data>-plasma.iso
sudo immutable/tools/mkslotdisk.sh --usb /dev/sdX d77void-live-x86_64-<data>-plasma.iso
```

O utilizador de teste é `anon` / `voidlinux`, como na sessão live.

## Créditos

- [void-mklive](https://github.com/void-linux/void-mklive), a base dos scripts
  de build.
- [Nizarjh: blackhole-vl](https://github.com/Event-Horizon-VL/blackhole-vl):
  inspiração para o README original do d77void.
