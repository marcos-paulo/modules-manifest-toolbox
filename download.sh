#!/bin/sh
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
# download.sh — baixa modules-toolbox.sh e um modules-manifest.txt modelo pro
# diretório atual (onde o comando é executado). Só baixa arquivos -- não
# instala nada no sistema (sem PATH, sem symlink, sem dependência).
#
# Uso:
#   curl -fsSL https://raw.githubusercontent.com/marcos-paulo/modules-manifest-toolbox/main/download.sh | sh
#
# POSIX sh de propósito (roda em "sh", não precisa de bash).
# Não sobrescreve um modules-manifest.txt que já exista no diretório --
# só o modules-toolbox.sh é sempre atualizado pra última versão.

set -eu

REPO_RAW_BASE="https://raw.githubusercontent.com/marcos-paulo/modules-manifest-toolbox/main"

baixar() {
  arquivo="$1"
  destino="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$REPO_RAW_BASE/$arquivo" -o "$destino"
  elif command -v wget >/dev/null 2>&1; then
    wget -q "$REPO_RAW_BASE/$arquivo" -O "$destino"
  else
    echo "download.sh: precisa de curl ou wget instalado" >&2
    exit 1
  fi
}

echo "download.sh: baixando modules-toolbox.sh" >&2
baixar "modules-toolbox.sh" "modules-toolbox.sh"
chmod +x modules-toolbox.sh

if [ -f modules-manifest.txt ]; then
  echo "download.sh: modules-manifest.txt já existe aqui, não sobrescrevendo" >&2
else
  echo "download.sh: baixando modules-manifest.txt (modelo)" >&2
  baixar "modules-manifest.txt" "modules-manifest.txt"
fi

echo "download.sh: pronto. Edite modules-manifest.txt e rode ./modules-toolbox.sh clone" >&2
