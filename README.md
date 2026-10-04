<p align="center">
  <img src="assets/logo.png" width="128" alt="d77void logo">
</p>

<h1 align="center">d77void Immutable</h1>

<p align="center">
  Void Linux imutável, com runit e sem systemd.
</p>

---

> [!WARNING]
> **Em desenvolvimento.** O objetivo é uma Technology Preview a 6 de janeiro
> de 2027. Já instala e arranca em hardware real, mas as atualizações
> automáticas ainda não estão prontas. Não usar como sistema principal.

> [!NOTE]
> Este projeto **não é afiliado nem apoiado pelo projeto Void Linux** nem
> pelos seus mantenedores.

## O que é

O d77void Immutable é uma variante do [d77void](https://github.com/d77void/d77void)
em que o sistema é uma imagem só de leitura, trocada inteira em cada
atualização, com a versão anterior sempre disponível para voltar atrás.
"Imutável" significa aqui o mesmo que no Fedora Silverblue: `/etc`, `/var` e
`/home` continuam graváveis; o resto do sistema não muda enquanto está a correr.

- **Base:** Void Linux (glibc, x86_64) com runit. Sem systemd.
- **Desktop:** KDE Plasma (a única variante da Technology Preview).
- **Instalador:** Calamares, com o branding do d77void.
- **Aplicações:** Flatpak (Discover e Flathub) para aplicações gráficas;
  Distrobox com Podman para ferramentas de linha de comando e desenvolvimento.
  O Firefox vem do Flathub e é instalado no primeiro arranque com rede.
- **Sem gestor de pacotes no sistema instalado:** o XBPS só é usado para
  construir a imagem. `xbps-install` no sistema instalado falha de propósito.

## Como funciona

```
GRUB (tema d77)
├── d77void                     → slot ativo (A ou B)
├── versão anterior (planeado)  → o outro slot
└── factory /etc                → arranque com /etc e /var de fábrica

partição d77 (ext4)
├── slots/A/root.sqfs, vmlinuz, initramfs
├── slots/B/...
├── state/etc, state/var, state/root   (persistentes)
└── home
```

- Cada slot tem uma imagem SquashFS completa do sistema, com o kernel e o
  initramfs. A ISO live usa exatamente a mesma imagem que vai para o disco.
- No arranque, o initramfs monta a imagem do slot e compõe a raiz: `/usr` só de
  leitura, `/etc` e `/var` com as alterações do utilizador guardadas em
  `/state`, `/home` persistente.
- Uma atualização vai sempre para o slot que não está em uso. Se a versão nova
  não arrancar até ao ecrã de login, o sistema volta sozinho à anterior. Esta
  parte está a ser implementada (ver `PLANO.md`, secção Atualizações).

## Diferenças em relação ao d77void

| | d77void | d77void Immutable |
|---|---|---|
| Sistema | instalação Void normal | imagem só de leitura em slots A/B |
| Variantes | dezenas de WM e DE | só Plasma (para já) |
| Instalar software | `xbps-install` | Flatpak e Distrobox |
| Atualizações | `xbps-install -Su` | imagem inteira, com rollback (em curso) |
| libc | glibc e musl | glibc |

## Documentação

- [`INSTALL.md`](INSTALL.md): construir a ISO, instalar e usar.
- [`immutable/README.md`](immutable/README.md): detalhes técnicos da
  instalação por slots, da camada da live e da publicação de atualizações.
- [`PLANO.md`](PLANO.md): plano, decisões tomadas, testes feitos e trabalho
  em falta.

## Repositório

Fork do `d77void/d77void`, que por sua vez deriva do
[void-mklive](https://github.com/void-linux/void-mklive). O código específico
do sistema imutável está em `immutable/`; os restantes ficheiros vêm do
d77void e são alterados o mínimo possível.
