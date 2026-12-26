#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Marcos Paulo de Almeida Lima
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in
# all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
# THE SOFTWARE.
#
# modules-toolbox.sh — clona/atualiza módulos git listados em modules-manifest.txt,
# incluindo remotos extras e worktrees declarados pra cada módulo.
#
# Uso:
#   modules-toolbox.sh clone                  # clona módulos, cria remotos e worktrees
#   modules-toolbox.sh update                 # atualiza módulos, remotos e worktrees
#   modules-toolbox.sh clone|update <nome>    # só um módulo específico (e seus remotos/worktrees)
#   modules-toolbox.sh --version|-v           # mostra a versão do script
#
# Variáveis de ambiente opcionais:
#   MODULES_MANIFEST=/caminho/modules-manifest.txt  (padrão: ao lado deste script)
#   MODULES_DIR=/caminho/onde/clonar                 (padrão: ao lado deste script)
#
# Convenção: módulos são clonados direto na raiz do projeto (mesma pasta
# deste script), em <nome>/, um por módulo. Adicione o nome de cada módulo
# ao .gitignore do host -- eles não são submódulo git nem vivem numa pasta
# única "modules/".
#
# Formato do manifest: ver modules-manifest.txt (linhas "modulo"/"remoto"/"worktree").
#
# Marcador @remote:<nome>@ (ex.: @remote:origin@): no campo url de "modulo"
# e "remoto", vale a url do remoto <nome> do repositório onde mora o
# manifest. Útil pra módulos que vivem no mesmo servidor do projeto (ex.:
# branch órfã do próprio repo), sem fixar o endereço no manifest.
#
# Falha em um módulo (clone, fetch, checkout...) não impede os próximos: o
# script segue, lista os que falharam no fim e sai com código 1.
#
# Ref que não existe no remoto: o clone falha direto, sem clonar a branch padrão.

set -euo pipefail

MODULES_TOOLBOX_VERSION="0.5.0"

PATH_SCRIPT=$(dirname "$(readlink -f "${BASH_SOURCE[0]:-$0}")")
MANIFEST="${MODULES_MANIFEST:-$PATH_SCRIPT/modules-manifest.txt}"
MODULES_DIR="${MODULES_DIR:-$PATH_SCRIPT}"

function log(){
  echo "[modules-toolbox] $*" >&2
}

# Nomes (e etapas) que falharam; main imprime o resumo e sai com 1 se houver.
FALHAS=()
# Pares "nome<TAB>url" dos remotos do repo do manifest citados em
# @remote:<nome>@; só preenchido se o manifest usar o marcador.
REMOTOS_DO_PROJETO=""

# Roda um passo (função + args) sem derrubar o script. Se falhar, guarda
# o rótulo em FALHAS e segue. Dentro de função chamada assim o set -e não
# vale, então os passos que podem falhar usam '|| return 1' explícito.
function tentar(){
  local rotulo="$1"; shift
  if ! "$@"; then
    log "$rotulo: FALHOU, seguindo com os próximos"
    FALHAS+=("$rotulo")
  fi
  return 0
}

# Se o manifest usa @remote:<nome>@, descobre a url de cada remoto citado no
# repo onde ele mora. Remoto inexistente (ou manifest fora de repo git): erro
# claro e sai.
function resolver_remotos_do_projeto(){
  local nomes nome url dir
  nomes=$(grep -vE '^[[:space:]]*(#|$)' "$MANIFEST" \
    | grep -oE '@remote:[^@[:space:]]+@' | sort -u || true)
  [ -n "$nomes" ] || return 0
  dir=$(dirname "$(readlink -f "$MANIFEST")")
  while read -r nome; do
    nome="${nome#@remote:}"; nome="${nome%@}"
    if ! url=$(git -C "$dir" remote get-url "$nome" 2>/dev/null); then
      log "o manifest usa @remote:$nome@, mas '$dir' não está num repo git com o remoto '$nome'. Troque o marcador por uma url ou adicione o remoto (git remote add $nome <url>)"
      exit 1
    fi
    REMOTOS_DO_PROJETO+="$nome	$url"$'\n'
  done <<< "$nomes"
}

# Imprime, por linha, os campos (sem a palavra-chave) de todas as linhas do
# tipo pedido ("modulo", "remoto" ou "worktree"), ignorando comentários e
# linhas vazias.
function linhas_do_tipo(){
  local tipo="$1"
  [ -f "$MANIFEST" ] || { log "manifest não encontrado: $MANIFEST"; exit 1; }
  grep -vE '^[[:space:]]*(#|$)' "$MANIFEST" \
    | awk -v t="$tipo" -v r="$REMOTOS_DO_PROJETO" '
        BEGIN {
          n = split(r, linhas, "\n")
          for (k=1; k<=n; k++) {
            if (split(linhas[k], par, "\t") == 2) mapa["@remote:" par[1] "@"] = par[2]
          }
        }
        $1==t {
          for (i=2; i<=NF; i++) if ($i in mapa) $i=mapa[$i]
          $1=""; sub(/^[ \t]+/,""); print
        }'
}

# Resolve um caminho relativo a partir da raiz do projeto (onde fica o
# manifest); caminho absoluto é devolvido como está.
function resolver_caminho(){
  local caminho="$1"
  case "$caminho" in
    /*) echo "$caminho" ;;
    *) echo "$PATH_SCRIPT/$caminho" ;;
  esac
}

# --- módulos ---------------------------------------------------------------

# Retorna 0 se a ref for uma BRANCH do remoto (não tag nem commit).
# Qualquer falha na consulta (rede, url, ref vazia) retorna 1, e quem chama
# cai no comportamento antigo.
function ref_eh_branch_remota(){
  local url="$1" ref="$2"
  [ -n "$ref" ] || return 1
  git ls-remote --exit-code --heads "$url" "refs/heads/$ref" &>/dev/null
}

# Retorna 0 se a ref for uma TAG do remoto. Mesma regra de falha da função acima.
function ref_eh_tag_remota(){
  local url="$1" ref="$2"
  [ -n "$ref" ] || return 1
  git ls-remote --exit-code --tags "$url" "refs/tags/$ref" &>/dev/null
}

# Retorna 0 se a ref tem cara de hash de commit (7 a 40 hexadecimais). Um hash avulso
# não dá pra conferir no remoto antes de clonar, então só esse caso clona sem checar.
function ref_parece_commit(){
  [[ "$1" =~ ^[0-9a-fA-F]{7,40}$ ]]
}

# Clone single-branch só busca a branch original. Se a ref for outra branch do
# remoto, inclui ela no refspec do origin (o fetch seguinte passa a trazê-la).
function incluir_branch_no_origin(){
  local dir="$1" url="$2" ref="$3"
  if ref_eh_branch_remota "$url" "$ref" && ! refspec_ja_no_origin "$dir" "$ref"; then
    git -C "$dir" remote set-branches --add origin "$ref"
  fi
}

# Retorna 0 se a branch já está coberta por remote.origin.fetch: ou o refspec
# exato dela, ou o curinga '+refs/heads/*:refs/remotes/origin/*' (clone completo).
# O 'set-branches --add' não deduplica, então quem chama checa antes.
# Guarda a saída numa variável (sem pipe) pra o pipefail não atrapalhar
# quando a chave não existe.
function refspec_ja_no_origin(){
  local dir="$1" ref="$2" atuais
  atuais=$(git -C "$dir" config --get-all remote.origin.fetch || true)
  grep -qxF -e "+refs/heads/$ref:refs/remotes/origin/$ref" \
    -e "+refs/heads/*:refs/remotes/origin/*" <<< "$atuais"
}

# Avisa (sem mudar nada) quando o clone tem branches além da 'ref' do manifest.
# Só vale pra ref que é branch do remoto; ref vazia/tag/commit = clone completo
# de propósito, sem aviso. Nunca falha: o aviso não muda o código de saída.
function avisar_branches_extras(){
  local nome="$1" dir="$2" url="$3" ref="${4:-}"
  ref_eh_branch_remota "$url" "$ref" || return 0
  local nomes extras total exemplos
  nomes=$({
    git -C "$dir" for-each-ref --format='%(refname)' refs/remotes/origin \
      | sed 's#^refs/remotes/origin/##'
    git -C "$dir" for-each-ref --format='%(refname)' refs/heads \
      | sed 's#^refs/heads/##'
  } | sort -u || true)
  extras=$(awk -v r="$ref" '$0!="" && $0!="HEAD" && $0!=r' <<< "$nomes")
  [ -n "$extras" ] || return 0
  total=$(awk 'END{print NR}' <<< "$extras")
  exemplos=$(head -n 3 <<< "$extras" | paste -sd, - | sed 's/,/, /g')
  [ "$total" -gt 3 ] && exemplos="$exemplos, ..."
  log "$nome: AVISO: além de '$ref' existem $total branch(es) a mais neste clone (ex.: $exemplos). Nada foi apagado. Se quiser só a branch pedida, apague a pasta '$dir' e rode 'clone' de novo."
  return 0
}

# Retorna 0 se a ref (branch, tag ou commit) já resolve num commit local.
# Aceita também 'origin/<ref>', que é como uma branch só-remota aparece.
function ref_resolve_local(){
  local dir="$1" ref="$2"
  git -C "$dir" rev-parse -q --verify "${ref}^{commit}" &>/dev/null \
    || git -C "$dir" rev-parse -q --verify "origin/${ref}^{commit}" &>/dev/null
}

# Garante que a ref (tag ou commit) existe localmente. Clone single-branch só
# traz o histórico de uma branch; tag/commit de outra linha de histórico precisa
# ser buscado. Ref vazia ou já presente: não faz nada (nenhum fetch).
# Falha de rede não derruba o script. Retorna 1 se a ref continua inexistente.
function garantir_ref_local(){
  local nome="$1" dir="$2" ref="${3:-}"
  [ -n "$ref" ] || return 0
  ref_resolve_local "$dir" "$ref" && return 0
  git -C "$dir" fetch --quiet origin --tags 2>/dev/null || true
  ref_resolve_local "$dir" "$ref" && return 0
  git -C "$dir" fetch --quiet origin "$ref" 2>/dev/null || true
  ref_resolve_local "$dir" "$ref" && return 0
  log "$nome: ref '$ref' não existe no remoto (nem como branch, tag ou commit)"
  return 1
}

function url_do_origin(){
  git -C "$1" remote get-url origin
}

function clonar_modulo(){
  local nome="$1" url="$2" ref="${3:-}"
  local dir="$MODULES_DIR/$nome"
  if [ -d "$dir/.git" ]; then
    log "$nome: já clonado, pulando (use 'update' pra atualizar)"
    avisar_branches_extras "$nome" "$dir" "$url" "$ref"
    return 0
  fi
  if [ -z "$ref" ]; then
    # sem ref: branch padrão do remoto
    log "$nome: clonando de $url"
    git clone --quiet "$url" "$dir" || return 1
    return 0
  fi
  if ref_eh_branch_remota "$url" "$ref"; then
    # ref é branch: traz só ela, sem as outras branches (histórico completo dela)
    log "$nome: clonando só a branch '$ref' de $url"
    git clone --quiet --single-branch --branch "$ref" "$url" "$dir" || return 1
    avisar_branches_extras "$nome" "$dir" "$url" "$ref"
    return 0
  fi
  if ! ref_eh_tag_remota "$url" "$ref" && ! ref_parece_commit "$ref"; then
    # não clona nada: antes, caía no clone completo e deixava a pasta na branch padrão
    log "$nome: ref '$ref' não existe em $url (nem como branch, nem como tag), nada foi clonado (ou o remoto não respondeu)"
    return 1
  fi
  # tag, ou hash de commit (que só dá pra conferir depois de clonar)
  log "$nome: clonando de $url"
  git clone --quiet "$url" "$dir" || return 1
  log "$nome: checkout $ref"
  if ! git -C "$dir" checkout --quiet "$ref"; then
    # não deixa um clone na branch padrão, que não é o que o manifest pediu
    log "$nome: ref '$ref' não existe nesse repositório, removendo o clone que acabou de ser feito"
    [ -n "$dir" ] && [ -d "$dir/.git" ] && rm -rf -- "$dir"
    return 1
  fi
}

function atualizar_modulo(){
  local nome="$1" url="$2" ref="${3:-}"
  local dir="$MODULES_DIR/$nome"
  if [ ! -d "$dir/.git" ]; then
    log "$nome: não está clonado ainda, use 'clone' primeiro"
    return 0
  fi
  log "$nome: atualizando"
  incluir_branch_no_origin "$dir" "$url" "$ref" || return 1
  git -C "$dir" fetch --quiet origin || return 1
  garantir_ref_local "$nome" "$dir" "$ref" || {
    log "$nome: pulando este módulo (nada foi alterado)"
    return 0
  }
  local alvo_ref="$ref"
  if [ -z "$alvo_ref" ]; then
    alvo_ref=$(git -C "$dir" remote show origin | awk '/HEAD branch/ {print $NF}')
  fi
  git -C "$dir" checkout --quiet "$alvo_ref" || return 1
  git -C "$dir" pull --quiet origin "$alvo_ref" 2>/dev/null || true
  avisar_branches_extras "$nome" "$dir" "$url" "$ref"
}

# --- remotos extras ---------------------------------------------------------

function aplicar_remoto(){
  local modulo="$1" nome_remoto="$2" url="$3"
  local dir="$MODULES_DIR/$modulo"
  if [ ! -d "$dir/.git" ]; then
    log "$modulo: não está clonado ainda, pulando remoto '$nome_remoto'"
    return 0
  fi
  if git -C "$dir" remote get-url "$nome_remoto" &>/dev/null; then
    local url_atual
    url_atual=$(git -C "$dir" remote get-url "$nome_remoto")
    if [ "$url_atual" != "$url" ]; then
      log "$modulo: atualizando url do remoto '$nome_remoto'"
      git -C "$dir" remote set-url "$nome_remoto" "$url" || return 1
    fi
  else
    log "$modulo: adicionando remoto '$nome_remoto' ($url)"
    git -C "$dir" remote add "$nome_remoto" "$url" || return 1
  fi
}

function atualizar_remoto(){
  local modulo="$1" nome_remoto="$2" url="$3"
  aplicar_remoto "$modulo" "$nome_remoto" "$url" || return 1
  local dir="$MODULES_DIR/$modulo"
  [ -d "$dir/.git" ] || return 0
  log "$modulo: fetch do remoto '$nome_remoto'"
  git -C "$dir" fetch --quiet "$nome_remoto" || return 1
}

# --- worktrees ---------------------------------------------------------------

# Se a versão do git instalada suportar (>= 2.48), cria worktrees com
# caminho relativo (git worktree add --relative-paths): o link entre
# módulo e worktree passa a sobreviver se a árvore inteira (projeto +
# módulos) for movida ou sincronizada pra outro caminho. Em versões mais
# antigas do git, cai pro comportamento padrão (caminho absoluto).
# Calculado uma vez só, na primeira vez que um worktree precisa ser criado.
GIT_WORKTREE_FLAGS_RELATIVO=()
GIT_WORKTREE_FLAGS_CALCULADO=0
function flags_worktree_relativo(){
  [ "$GIT_WORKTREE_FLAGS_CALCULADO" -eq 1 ] && return 0
  GIT_WORKTREE_FLAGS_CALCULADO=1
  local versao
  versao=$(git --version | awk '{print $3}')
  if [ "$(printf '%s\n%s\n' "2.48" "$versao" | sort -V | head -n1)" = "2.48" ]; then
    GIT_WORKTREE_FLAGS_RELATIVO=(--relative-paths)
    log "git $versao: worktrees com caminho relativo (--relative-paths)"
  else
    log "git $versao: sem suporte a --relative-paths (precisa 2.48+), worktrees com caminho absoluto"
  fi
}

function criar_worktree(){
  local modulo="$1" pasta="$2" ref="$3"
  local dir="$MODULES_DIR/$modulo"
  local pasta_resolvida
  pasta_resolvida=$(resolver_caminho "$pasta")
  if [ ! -d "$dir/.git" ]; then
    log "$modulo: não está clonado ainda, pulando worktree '$pasta'"
    return 0
  fi
  if [ -e "$pasta_resolvida" ]; then
    log "$modulo: worktree já existe em '$pasta_resolvida', pulando (use 'update')"
    return 0
  fi
  incluir_branch_no_origin "$dir" "$(url_do_origin "$dir")" "$ref" || return 1
  git -C "$dir" fetch --quiet origin 2>/dev/null || true
  if ! garantir_ref_local "$modulo" "$dir" "$ref"; then
    log "$modulo: pulando worktree '$pasta_resolvida'"
    return 0
  fi
  flags_worktree_relativo
  log "$modulo: criando worktree em '$pasta_resolvida' (ref: $ref)"
  local erro
  if ! erro=$(git -C "$dir" worktree add --quiet "${GIT_WORKTREE_FLAGS_RELATIVO[@]}" "$pasta_resolvida" "$ref" 2>&1); then
    log "$modulo: falha ao criar worktree em '$pasta_resolvida' (ref '$ref' inexistente ou já em uso em outro worktree), pulando. git: $erro"
    return 0
  fi
}

function atualizar_worktree(){
  local modulo="$1" pasta="$2" ref="$3"
  local dir="$MODULES_DIR/$modulo"
  local pasta_resolvida
  pasta_resolvida=$(resolver_caminho "$pasta")
  if [ ! -e "$pasta_resolvida/.git" ]; then
    log "$modulo: worktree '$pasta' não existe ainda, use 'clone' primeiro"
    return 0
  fi
  log "$modulo: atualizando worktree em '$pasta_resolvida'"
  incluir_branch_no_origin "$dir" "$(url_do_origin "$dir")" "$ref" || return 1
  if ! git -C "$dir" fetch --quiet origin; then
    log "$modulo: falha no fetch pro worktree '$pasta_resolvida', pulando"
    return 0
  fi
  if ! garantir_ref_local "$modulo" "$dir" "$ref"; then
    log "$modulo: pulando worktree '$pasta_resolvida'"
    return 0
  fi
  local erro
  if ! erro=$(git -C "$pasta_resolvida" checkout --quiet "$ref" 2>&1); then
    log "$modulo: falha ao mudar worktree '$pasta_resolvida' pra ref '$ref' (ref inexistente ou já em uso em outro worktree), pulando. git: $erro"
    return 0
  fi
  git -C "$pasta_resolvida" pull --quiet origin "$ref" 2>/dev/null || true
}

# --- laço principal ----------------------------------------------------------

function main(){
  local comando="${1:-}"
  local alvo="${2:-}"

  case "$comando" in
    --version|-v)
      echo "modules-toolbox.sh $MODULES_TOOLBOX_VERSION"
      exit 0
      ;;
    clone|update) ;;
    *)
      echo "Uso: $(basename "$0") clone|update [nome-do-modulo]" >&2
      echo "     $(basename "$0") --version" >&2
      exit 1
      ;;
  esac

  [ -f "$MANIFEST" ] || { log "manifest não encontrado: $MANIFEST"; exit 1; }
  resolver_remotos_do_projeto

  mkdir -p "$MODULES_DIR"

  local encontrou_alvo=0

  while read -r nome url ref; do
    if [ -n "$alvo" ] && [ "$nome" != "$alvo" ]; then
      continue
    fi
    encontrou_alvo=1
    if [ "$comando" = "clone" ]; then
      tentar "$nome" clonar_modulo "$nome" "$url" "$ref"
    else
      tentar "$nome" atualizar_modulo "$nome" "$url" "$ref"
    fi
  done < <(linhas_do_tipo modulo)

  while read -r modulo nome_remoto url; do
    [ -n "$alvo" ] && [ "$modulo" != "$alvo" ] && continue
    if [ "$comando" = "clone" ]; then
      tentar "$modulo (remoto $nome_remoto)" aplicar_remoto "$modulo" "$nome_remoto" "$url"
    else
      tentar "$modulo (remoto $nome_remoto)" atualizar_remoto "$modulo" "$nome_remoto" "$url"
    fi
  done < <(linhas_do_tipo remoto)

  while read -r modulo pasta ref; do
    [ -n "$alvo" ] && [ "$modulo" != "$alvo" ] && continue
    if [ "$comando" = "clone" ]; then
      tentar "$modulo (worktree $pasta)" criar_worktree "$modulo" "$pasta" "$ref"
    else
      tentar "$modulo (worktree $pasta)" atualizar_worktree "$modulo" "$pasta" "$ref"
    fi
  done < <(linhas_do_tipo worktree)

  if [ -n "$alvo" ] && [ "$encontrou_alvo" -eq 0 ]; then
    log "módulo '$alvo' não encontrado no manifest"
    exit 1
  fi

  if [ "${#FALHAS[@]}" -gt 0 ]; then
    log "${#FALHAS[@]} etapa(s) falharam: $(printf '%s; ' "${FALHAS[@]}" | sed 's/; $//')"
    exit 1
  fi
}

main "$@"
