# Contas de sistema estáveis

Cada canal (`<arquitetura>/<variante>`, por exemplo `x86_64/plasma`) guarda
aqui o `passwd` e o `group` da última imagem publicada. O `mkupdate.sh`
atualiza-os ao publicar; é preciso fazer commit deles.

O `mkd77.sh` passa esta pasta ao `mklive.sh -A` quando existe. O build coloca
os dois ficheiros na rootfs antes de instalar os pacotes, por isso cada conta
de sistema que já existia mantém o seu UID/GID e só as contas novas recebem
números novos. O build falha se uma conta destes ficheiros desaparecer ou
mudar de número (ver `immutable/accounts.sh`).

O `shadow` e o `gshadow` não são guardados: o `base-files` gera-os com
`pwconv`/`grpconv`. Os ficheiros desta pasta não contêm passwords.

Antes da primeira publicação de um canal esta pasta não existe e o build
numera as contas como até agora.
