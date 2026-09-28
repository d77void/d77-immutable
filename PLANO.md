# d77-immutable — Plano e decisões

Resumo da sessão de planeamento de 28/09/2026. Serve de contexto para o Claude Code.

## Meta

**6 de janeiro de 2027** (aniversário do d77void): Technology Preview do **d77void Immutable**.
Critério: bootável, instalável, atualizável e recuperável. Void + runit, sem systemd.

## Repositório

- Repo privado `dani-77/d77-immutable`, cópia com histórico de `d77void/d77void`.
- Remotes: `origin` (este repo) e `d77void` (original, para trazer correções com fetch/merge).
- Tornar público ou transferir para a organização no lançamento.
- Regra: código novo em ficheiros novos (`immutable/`); mexer o mínimo nos ficheiros herdados para os merges do `d77void` continuarem limpos.

## Modelo escolhido

```
GRUB
├── d77void        → base RO + upper persistente (Plasma e tudo o resto)
├── d77void rescue → base RO + upper em tmpfs (fluxbox limpo)
└── d77void reset  → arquiva o upper e arranca com upper vazio
```

- **Base RO (SquashFS):** sistema base + Xorg + fluxbox + ferramentas de salvamento (terminal, gestor de ficheiros, rede em GUI, editor, gparted, browser leve). Menu no fluxbox com repor overlay / voltar ao snapshot anterior / rebase.
- **Overlay persistente:** Plasma e tudo o que o utilizador instalar. O XBPS funciona normalmente aqui.
- O rescue só salva porque arranca **sem** o overlay. Não é o mesmo root combinado.
- Os serviços runit vivem em `/etc/runit/runsvdir`: no modo normal o upper ativa o SDDM e o Plasma; no rescue vale o `/etc` da base.
- Atualizações da base: imagens SquashFS inteiras. Bootloader: GRUB.

### Layout em disco

```
ESP        → GRUB + grubenv
d77 (ext4) → /slots/A/{root.sqfs,vmlinuz,initramfs}
             /slots/B/...
             /state/...   (upper persistente, var)
             /home
```

ext4, não btrfs, para a base e as imagens. Snapshots do upper em btrfs ficam em aberto (ver abaixo).

## Problemas conhecidos a resolver

1. **Kernel:** o kernel e o initramfs vêm da base. No overlay tem de haver `xbps-pkgdb -m hold` para `linux*`; o kernel só muda com a base.
2. **Atualizar a base:** não reconciliar pkgdb. Fazer um `d77-rebase`: upper novo e vazio sobre a base nova, reinstalar a lista de pacotes manuais (`xbps-query -m`), trazer o `/etc` alterado, `/home` intocado.
3. **Snapshots do upper:** pontos de restauro antes de cada transação XBPS. Opções: subvolume btrfs só para o upper, ou apenas `d77-rebase` como rollback grosseiro.
4. **`hostonly="yes"` em `common/90-d77.conf`:** incompatível com uma imagem distribuída a várias máquinas. Preferência: initramfs genérico enxuto (zstd, `omit_dracutmodules`, plymouth fora), testado no T480s por causa do limite do GRUB em coreboot/Libreboot. Alternativa: gerar o initramfs no cliente.

## O que se aproveita do d77void

- **Tal como está:** lógica de variantes do `mkd77.sh` (listas de pacotes, `include_*`, serviços); variante `fluxbox` como base (sem Calamares nem CUPS); lista de pacotes da variante `plasma` como camada do overlay e lista do `d77-rebase`; skels do fluxbox e do plasma; `common/`; tema do GRUB; `mklive.sh` e módulo dracut `vmklive` para a ISO live (já usa `rd.live.overlay.overlayfs=1`).
- **Com adaptação:** `installer.sh` (derivado do void-installer; manter menus, trocar `copy_rootfs()` por cópia do slot + 3 entradas GRUB); `generate_squashfs()` (passar a SquashFS plano da rootfs, sem o `rootfs.img` ext3 aninhado); `.github/workflows/gen-images.yml` (ainda é quase o do void-mklive, serve de esqueleto).
- **Novo de raiz** (~500-800 linhas de shell): módulo dracut `d77-immutable` (montar slot, upper persistente/tmpfs, bind de `/home`); config GRUB com grubenv e as 3 entradas; `d77-update`, `d77-rebase`, `d77-snap`; serviço runit de boot-ok.

## Máquinas

- **Acer:** máquina principal de desenvolvimento, onde corre o Claude Code. **Não usar para testes destrutivos.** Está em btrfs: o diretório de build precisa de `chattr +C` antes de qualquer build (já partiu ISOs antes, por CoW com o dracut). O `build.sh` deve abortar se estiver em btrfs sem `+C`.
- **Toshiba Z930:** testes destrutivos.
- **T480s:** uso diário a partir de dezembro, quando o rollback for fiável; teste do initramfs genérico.
- **Legion:** está no 66-d77, fora deste projeto.

## Calendário

- **Outubro:** base + fluxbox em SquashFS, ISO a arrancar em QEMU, modo rescue, as 3 entradas do GRUB.
- **Novembro:** Plasma no overlay persistente, instalador em script a instalar numa VM.
- **Dezembro:** hold do kernel, snapshots, `d77-rebase`, testes a partir o upper de propósito, hardware real.
- **Até 6 de janeiro:** uso diário, só correções, documentação mínima.

## Próximos passos (primeira sessão)

1. Commit de poda: ficar só com `fluxbox`, `plasma`, `common/` e o necessário ao build.
2. `generate_squashfs()` a comprimir a rootfs diretamente + verificação do `chattr +C`.
3. Primeira ISO base + fluxbox a arrancar em QEMU.
