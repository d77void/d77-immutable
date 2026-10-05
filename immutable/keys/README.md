# Chave das atualizações

As atualizações (`manifest.json` e `latest.json`) são assinadas com
[minisign](https://jedisct1.github.io/minisign/). A chave pública,
`d77void-update.pub`, vai neste diretório e entra na imagem; o `d77-update`
recusa ficheiros que ela não valide.

A chave privada nunca entra no repositório nem sai da máquina de build. Para
a criar, uma única vez:

```sh
minisign -G -p immutable/keys/d77void-update.pub -s ~/.minisign/d77void-update.key
git add immutable/keys/d77void-update.pub
```

A chave em uso (ID `1D44737568D83ACB`, criada a 05/10/2026) foi gerada **sem
password** (`minisign -G -W`), por decisão do Daniel, para os builds e a
assinatura das atualizações correrem sem ninguém ao pé da máquina. Fica só no
Acer, em `~/.minisign/d77void-update.key`, com permissões `600`: quem conseguir
ler esse ficheiro consegue assinar atualizações.

Guarda uma cópia da chave privada (e da password, se a tiver) fora da máquina. Se a chave
se perder, as instalações existentes deixam de aceitar atualizações até
receberem uma imagem com a chave nova por outro meio.
