#!/usr/bin/env bash
# =====================================================================
# Cria (ou atualiza) as views do Farol no dataset do ambiente.
#
#   scripts/criar-views.sh dev               # greenhouse_dev
#   scripts/criar-views.sh prod              # greenhouse_prod
#   scripts/criar-views.sh prod --qa         # cria e roda as queries de QA
#   scripts/criar-views.sh prod --dry-run    # só imprime o SQL gerado
#
# Precisa do `bq` (Cloud Shell já tem) logado com uma conta que possa
# criar views no dataset. O dataset precisa já ter as tabelas de origem
# (greenhouse_d_*, greenhouse_v_*, f_resource_request_manual,
# f_staffing_rate_manual) e a allowlist greenhouse_dash_access.
#
# Variáveis opcionais: BQ_PROJECT (padrão br-in-dataplatform) e
# BQ_DATASET (nome completo; ganha do <env>), as mesmas do app.
# =====================================================================
set -euo pipefail

uso() { echo "uso: $0 <dev|prod|...> [--qa] [--dry-run]" >&2; exit 1; }
[[ $# -ge 1 ]] || uso
AMBIENTE="$1"; shift
QA=0; DRY=0
for a in "$@"; do
  case "$a" in
    --qa) QA=1 ;;
    --dry-run) DRY=1 ;;
    *) uso ;;
  esac
done

PROJETO="${BQ_PROJECT:-br-in-dataplatform}"
DATASET="${BQ_DATASET:-greenhouse_${AMBIENTE}}"
# vão direto no SQL: nada além de letras, números, _ e - (projeto)
[[ "$DATASET" =~ ^[A-Za-z0-9_]+$ ]] || { echo "dataset inválido: $DATASET" >&2; exit 1; }
[[ "$PROJETO" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "projeto inválido: $PROJETO" >&2; exit 1; }

DIR="$(cd "$(dirname "$0")/../sql" && pwd)"
render() { sed -e "s/{{PROJETO}}/${PROJETO}/g" -e "s/{{DATASET}}/${DATASET}/g" "$DIR/$1"; }

# base antes de demanda: o QA da demanda lê as duas
ARQUIVOS=(vw_farol_base.sql vw_farol_demanda.sql)
[[ $QA -eq 1 ]] && ARQUIVOS+=(qa_farol_base.sql qa_farol_demanda.sql)

for f in "${ARQUIVOS[@]}"; do
  if [[ $DRY -eq 1 ]]; then
    echo "-- ===== $f → ${PROJETO}.${DATASET} ====="
    render "$f"
  else
    echo "→ $f em ${PROJETO}.${DATASET}"
    render "$f" | bq query --project_id="$PROJETO" --use_legacy_sql=false --max_rows=200
  fi
done

[[ $DRY -eq 1 ]] || echo "✓ views do Farol atualizadas em ${PROJETO}.${DATASET}"
