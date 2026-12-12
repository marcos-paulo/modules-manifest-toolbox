# modules-manifest-toolbox

Script pra clonar/atualizar módulos git de um projeto, declarados num
manifest simples (`modules-manifest.txt`).

Além dos módulos, o manifest também aceita:

- **remotos extras** por módulo (ex.: um fork, um upstream)
- **worktrees** de um módulo, apontando uma pasta pra um branch/ref
  específico

## Baixar

Baixa `modules-toolbox.sh` e um `modules-manifest.txt` modelo pro
diretório atual (só baixa arquivos, não instala nada no sistema):

```bash
curl -fsSL https://raw.githubusercontent.com/marcos-paulo/modules-manifest-toolbox/main/download.sh | sh
```

Ou copie os dois arquivos manualmente pra raiz do seu projeto.

`download.sh` baixa só `modules-toolbox.sh` (módulos). Pra worktrees do
próprio repositório, use o `download-self-worktrees.sh` (veja
[Worktrees do próprio repositório](#worktrees-do-próprio-repositório)
abaixo).

## Uso

Edite o manifest com os módulos reais (veja os comentários dentro
dele pro formato). Depois:

```bash
./modules-toolbox.sh clone                 # clona módulos, cria remotos e worktrees
./modules-toolbox.sh update                 # atualiza módulos, remotos e worktrees
./modules-toolbox.sh clone|update <nome>    # só um módulo específico
./modules-toolbox.sh --version              # mostra a versão do script
```

Se a `ref` do módulo for uma branch do remoto, o clone traz só essa
branch (`git clone --single-branch`), sem baixar as outras. Tag, commit
ou ref vazia continuam clonando tudo e fazendo checkout.

### Clone de uma branch só: o que muda no dia a dia

- **Ref que não existe:** se a ref do `modulo` não for branch nem tag do
  remoto, o `clone` falha direto e **não clona nada**. Antes ele clonava
  a branch padrão (a `main`) e só então falhava no checkout.
  - Hash de commit é a exceção: o script não consegue conferir um hash
    antes de clonar. Ele clona, tenta o checkout e, se o hash não
    existir, apaga o clone que acabou de fazer (só esse).
  - Sem rede, o script também falha direto: não dá pra saber se a ref
    existe.

- **Troca de ref:** se você mudar a ref no manifest pra outra branch, o
  `update` passa a buscar essa branch também. O clone não vira completo
  sozinho.
- **Tag ou commit que não está no clone:** se a ref (ou a ref de um
  worktree) não existir localmente, o script busca as tags e depois a
  própria ref no remoto, e tenta de novo. Se ela não existir no remoto,
  o script avisa a causa e pula só aquele módulo ou worktree. Os
  seguintes continuam.
- **Branches a mais:** se o clone já tiver mais branches do que a pedida
  (por exemplo, um clone completo feito antes), o script avisa quantas
  são e dá alguns nomes. **Nada é apagado.** Pra ficar só com a branch
  pedida, apague a pasta do módulo e rode `clone` de novo.
- **Rede:** cada `clone` e `update` com ref faz uma consulta a mais ao
  remoto (`git ls-remote`) pra saber se a ref é branch. Sem rede, o
  script cai no clone completo e o aviso de branches extras não aparece.
- **Commit por hash avulso:** buscar um hash que nenhuma tag ou branch
  alcança depende de o servidor permitir. Em repositório local (`file://`)
  funciona. Em GitHub e GitLab costuma funcionar, mas isso não foi testado.

### Url `@remote:<nome>@`

No campo url de `modulo` e `remoto`, `@remote:<nome>@` vale a url do
remoto `<nome>` do repositório onde mora o manifest
(`git remote get-url <nome>`). Exemplo: `@remote:origin@`.

- **Pra que serve:** módulo que vive no mesmo servidor do projeto, por
  exemplo uma branch órfã do próprio repo. O manifest funciona igual no
  GitHub e num servidor interno, sem fixar o endereço.
- **Sem o remoto:** o script para antes de mexer em qualquer coisa e
  explica o que falta. Só acontece se o manifest usar o marcador.
- **Sem atalho:** o nome do remoto sempre aparece escrito
  (`@remote:origin@`), pra ficar claro de onde a url vem.

### Falha em um módulo não para os outros

Se o clone, o fetch ou o checkout de um módulo falhar (rede fora, ref
que não existe...), o script avisa, segue com os próximos e, no fim,
lista o que falhou e sai com código 1. Nada do que deu certo é desfeito.

Módulos são clonados direto na raiz do projeto, em `<nome>/` (não numa
pasta `modules/` única). Adicione o nome de cada módulo ao `.gitignore`
do seu projeto -- eles não são submódulo git:

```
foo/
baz/
```

## Worktrees do próprio repositório

`modules-toolbox-self-worktrees.sh` é uma ferramenta separada: em vez de
clonar módulos, ela cria worktrees do **próprio repositório onde ela
mora** (a pasta do script precisa já ser a raiz de um repositório git).
Cada worktree nasce como pasta filha dessa raiz, irmã das outras -- nunca
um dentro do outro.

Manifest próprio, `self-worktrees-manifest.txt` (formato: linha
`worktree <pasta> <ref>`, ver comentários no arquivo).

Baixa os dois pro diretório atual (rode a partir da raiz de um
repositório git):

```bash
curl -fsSL https://raw.githubusercontent.com/marcos-paulo/modules-manifest-toolbox/main/download-self-worktrees.sh | sh
```

Uso:

```bash
./modules-toolbox-self-worktrees.sh clone                 # cria os worktrees que faltam
./modules-toolbox-self-worktrees.sh update                 # atualiza os worktrees existentes
./modules-toolbox-self-worktrees.sh clone|update <pasta>   # só um worktree específico
./modules-toolbox-self-worktrees.sh --version              # mostra a versão do script
```

Exemplo de resultado, com um worktree `dev`:

```
meurepo/
├── .git
├── modules-toolbox-self-worktrees.sh
├── self-worktrees-manifest.txt
└── dev/            <- worktree, filho da raiz, irmão do restante do repo
    └── .git
```

## Worktrees com caminho relativo

Com git 2.48 ou mais novo, os dois scripts criam worktrees com
`--relative-paths`: o link entre o repositório e o worktree fica
relativo, então continua funcionando se você mover ou sincronizar a
árvore inteira (projeto + módulos) pra outro caminho, sem precisar de
`git worktree repair`. Detectado automaticamente pela versão do git
instalada -- git mais antigo cai pro comportamento padrão (caminho
absoluto), sem precisar configurar nada.

## Limitações

- Nenhum campo dos manifests (nome, url, ref, pasta, nome-do-remoto)
  pode ter espaço -- o parsing divide a linha por espaço/tab.
- Se um `ref` de worktree já estiver em uso em outro worktree do mesmo
  repositório, a criação/atualização daquele worktree falha e é pulada
  (o script continua com os demais módulos/worktrees).

## Licença

MIT — ver [LICENSE](LICENSE).
