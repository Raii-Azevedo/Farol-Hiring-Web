import "server-only";
import { BigQuery } from "@google-cloud/bigquery";

/**
 * Cliente BigQuery do servidor. Credencial, nesta ordem:
 *  1. GCP_SERVICE_ACCOUNT_JSON: o JSON da service account (cru ou em
 *     base64). Só para hospedagem fora do GCP (ex.: Vercel).
 *  2. Nada definido: Application Default Credentials. No Cloud Run é a
 *     service account anexada ao serviço, sem chave nenhuma (o caminho de
 *     produção); na máquina, `gcloud auth application-default login`.
 *
 * A conta precisa de leitura no DATASET inteiro (greenhouse_<ENV>), não
 * só nas views do farol: a allowlist de acesso mora no mesmo dataset.
 */
export const PROJETO = process.env.BQ_PROJECT ?? "br-in-dataplatform";

/**
 * Dataset do ambiente: greenhouse_<ENV> (ENV=dev → greenhouse_dev,
 * ENV=prod → greenhouse_prod). Sem ENV, vale dev. BQ_DATASET, se definido,
 * ganha de ENV (nome completo, para casos fora do padrão).
 *
 * O nome vai interpolado no SQL (dataset não pode ser parâmetro de query),
 * então só aceita letras, números e "_": um valor fora disso derruba o app
 * na subida em vez de virar SQL.
 */
function datasetDoAmbiente(): string {
  const env = (process.env.ENV ?? "dev").trim().toLowerCase();
  const ds = process.env.BQ_DATASET?.trim() || `greenhouse_${env}`;
  if (!/^[A-Za-z0-9_]+$/.test(ds)) {
    throw new Error(`Dataset inválido: "${ds}". Use ENV=dev|prod (ou BQ_DATASET só com letras, números e _).`);
  }
  if (!/^[A-Za-z0-9_-]+$/.test(PROJETO)) throw new Error(`BQ_PROJECT inválido: "${PROJETO}".`);
  return ds;
}
export const DATASET = datasetDoAmbiente();

function credenciais(): Record<string, string> | undefined {
  const raw = process.env.GCP_SERVICE_ACCOUNT_JSON?.trim();
  if (!raw) return undefined;
  const json = raw.startsWith("{") ? raw : Buffer.from(raw, "base64").toString("utf8");
  return JSON.parse(json);
}

let _cliente: BigQuery | undefined;
export function cliente(): BigQuery {
  _cliente ??= new BigQuery({ projectId: PROJETO, credentials: credenciais() });
  return _cliente;
}

export const tabela = (nome: string) => `\`${PROJETO}.${DATASET}.${nome}\``;

export async function consultar<T>(query: string, params?: Record<string, unknown>): Promise<T[]> {
  const [rows] = await cliente().query({ query, params, location: process.env.BQ_LOCATION });
  return rows as T[];
}
