# d77-immutable: como trabalhar neste repositório

Fork de `d77void/d77void` (por sua vez derivado do void-mklive) que constrói o
**d77void Immutable**: Void Linux com runit, sem systemd, raiz em SquashFS só de
leitura, slots A/B, atualizações por imagem inteira e rollback. Meta: Technology
Preview a 6 de janeiro de 2027.

## Divisão de papéis

O dono do projeto, Daniel, decide a direção e as escolhas (pacotes, skel,
desktops, o que é aceitável para iniciantes) e testa o comportamento em máquinas
reais. Não lê nem afina código: não lhe pedir que reveja scripts nem que corrija
erros de shell.

O Claude escreve, testa e corrige o código, e explica cada mudança de forma que
se possa confirmar sem ler código.

## Regras

- **Língua:** responder ao Daniel e escrever a documentação interna
  (`PLANO.md`, `immutable/README.md`, runbooks) em português europeu. A
  documentação pública, que fica visível quando o repositório passar a público
  (`README.md`, `INSTALL.md`), é em inglês. Comentários no código e mensagens
  de commit em inglês, como no resto do repositório.
- **Ler primeiro o `PLANO.md`.** É a memória do projeto: decisões fechadas, o
  porquê de cada uma, alternativas rejeitadas, problemas conhecidos e a ordem de
  trabalho. As "Decisões fechadas" da secção Atualizações prevalecem sobre o
  resto do texto. Não reabrir uma decisão sem razão nova; se houver, explicá-la
  e perguntar.
- **Registar no `PLANO.md`** cada decisão nova, resultado de teste e problema
  encontrado, com data, no formato das secções existentes.
- **Explicar cada mudança em linguagem simples:** o que faz, o que pode correr
  mal e como se confirma que funciona. Sem jargão desnecessário.
- **Testes que respondem PASS ou FAIL.** Para cada peça nova, um script ou um
  comando que o Daniel corre e cuja saída se lê sem perceber o código (exemplo:
  `immutable/tools/check-update-build.sh`). Procedimentos com vários passos vão
  num runbook (exemplo: `immutable/tools/VALIDAR-PASSO1.md`).
- **Nunca enviar código não testado.** Antes de cada commit correr
  `immutable/tools/check.sh` (shellcheck, sintaxe e testes de
  `immutable/tests/`, em segundos) e só avançar com `ALL CHECKS PASSED`. Lógica
  nova leva testes novos em `immutable/tests/test-*.sh`; scripts executáveis
  ficam carregáveis só com as funções (`D77_SOURCED=1`) para poderem ser
  testados. Reler o diff à procura do que pode falhar.
  Dizer sempre o que foi testado e o que ficou por testar (por exemplo, "só num
  container, falta um build real").
- **Simplicidade antes de completude.** Shell simples, poucas peças, nada que
  dependa de systemd ou de patches de outras distros (por exemplo, o
  `increment` do GRUB do Fedora). O que não é preciso para a Technology Preview
  fica registado no plano para depois.
- **Código novo em ficheiros novos** dentro de `immutable/`. Desde 15/10/2026
  (decisão do Daniel) não se fazem merges do `d77void/d77void`: o que interessa
  de lá traz-se commit a commit (`git cherry-pick`) e adapta-se. Os ficheiros
  herdados (`mklive.sh`, `lib.sh`, `common/`, …) podem ser limpos do que esta
  imagem não usa; o `mkd77.sh` já só constrói o Plasma imutável.

## Parar e pedir ao Daniel

- Passwords que apareçam (qualquer pedido de password). Nunca contornar.
  Decidido pelo Daniel a 05/10/2026, para os builds e as validações correrem
  sem ele presente: o `sudo` do Acer não pede password, e a chave das
  atualizações (`~/.minisign/d77void-update.key`) não tem password; o Claude usa
  as duas sem perguntar. Criar ou substituir chaves privadas continua a ser
  feito pelo Daniel.
- Publicar ou apagar fora da máquina: envio para o SourceForge, ações no GitHub
  além de commits e push no `main`, mensagens a terceiros.
  **Exceção permanente (Daniel, 06/10/2026):** a publicação semanal de teste
  do canal `x86_64/plasma` em `d77void/immutable` no SourceForge (com o
  `mkupdate.sh`, incluindo a limpeza das versões antigas que ele faz) não
  precisa de autorização caso a caso, desde que antes passem todas as
  verificações: `check.sh`, `check-update-build.sh`, o arranque em VM e
  `vm-failure-tests.sh`. Se algum falhar, não se publica e avisa-se o Daniel.
  Tudo o resto (outros canais, outras pastas, apagar à mão, ISOs para
  download) continua a precisar de autorização.
- Escolhas de produto: pacotes, desktops, aspeto, o que fica fora da imagem.
- Qualquer ação destrutiva num disco que não seja uma imagem ou VM de teste.

## Git

- Trabalhar e fazer push diretamente no `main`, como é hábito neste repositório.
- Mensagens de commit no estilo `feat:`, `fix:` e `docs:`, em inglês.
- Nunca fazer commit de ISOs, imagens, `build/`, `release-updates/` ou chaves
  privadas (`*.key`). A chave pública das atualizações fica em
  `immutable/keys/d77void-update.pub`.

## Mapa rápido

- `PLANO.md`: plano, decisões e estado (português).
- `docs/referencias-atualizacoes.md`: estudos de outros sistemas imutáveis
  que fundamentaram as decisões de atualização.
- `mkd77.sh`: constrói a imagem Plasma imutável (`-b plasma`, `-R AAAAMMDD.N` para a versão).
- `mklive.sh`: monta a rootfs, o initramfs e a ISO (`-A` para as contas estáveis).
- `immutable/`: tudo o que é específico do sistema imutável.
  - `d77-install-slot`, `d77-calamares`, `calamares/`: instalação nos slots.
  - `dracut/90d77-immutable/`: composição da raiz no arranque.
  - `build.sh`, `accounts.sh`, `accounts/`: versão na imagem e UIDs estáveis.
  - `keys/`: chave pública das atualizações.
  - `tools/mkupdate.sh`: gera, assina e publica uma atualização, com deltas
    (`xdelta3`) a partir das duas versões anteriores.
  - `tools/check-update-build.sh`, `tools/VALIDAR-PASSO1.md`: validação do
    lado do build das atualizações; `tools/validar-passo1.sh` corre o runbook
    sozinho (dois builds reais, sem ninguém presente).
  - `d77-boot-ok`, `sv/d77-boot-ok/`: confirma o slot em experiência depois do arranque.
  - `d77-update` (`check`, `stage`), `sv/d77-update/`, `d77-update-notify`, `autostart/`:
    verificação de 6 em 6 horas, download para o slot inativo e avisos no Plasma.
  - `zram/`: configuração da swap comprimida em RAM (`zramen`).
  - `d77-etc-diff`: o que difere do `/etc` da imagem, e reposição.
  - `tools/mkslotdisk.sh`, `tools/d77-diag.sh`, `tools/d77-trial-test.sh`: testes e
    diagnóstico (o último testa a tentativa única em bare metal).
  - `tools/vm-failure-tests.sh`: testes de falha das atualizações em VM, PASS/FAIL.
  - `tools/weekly-release.sh`, `tools/weekly-release-sv/`: versão semanal de teste
    (domingo às 22:00, com `snooze` na máquina de build).
  - `tools/check.sh`, `tests/`: verificações rápidas, também no GitHub Actions
    (`.github/workflows/check.yml`) em cada push.

## Construir

```sh
sudo ./mkd77.sh -R AAAAMMDD.N -r https://sourceforge.net/projects/d77void/files/d77void-repo -b plasma -- -T d77void
```

Cada build demora bastante e precisa de vários GB livres em `build/`. Testes de
instalação e de falha fazem-se em VM (QEMU, UEFI e BIOS), nunca num disco do
host.
