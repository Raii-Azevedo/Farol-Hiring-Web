# 🚦 Farol de Hiring · versão web

Versão web do [Farol de Hiring](https://github.com/Raii-Azevedo/Farol-Hiring). Produção roda no **Google Cloud Run**
(sem chave de service account); a Vercel continua possível como alternativa.
Mesmas regras, mesmas views do BigQuery e mesma allowlist do app Streamlit, com outra arquitetura:

| | Streamlit | Web (este repo) |
|---|---|---|
| Agregação | baixa ~69 mil candidaturas e agrupa em pandas | o **BigQuery** agrega; o servidor recebe centenas de linhas |
| Interação | cada clique roda o script inteiro no servidor | filtros, abas e detalhes rodam **no navegador**, sem ida ao servidor |
| Cache | `st.cache_data` por processo | cache de dados do Next, 30 min, compartilhado entre acessos |
| Gráficos | Plotly (~3 MB de JS) | HTML/CSS próprios; **~121 kB** de JS na primeira carga |
| Nome de candidato | vem junto com o dataset inteiro | só sai do servidor quando alguém abre um detalhe (`/api/pessoas`) |
| Hospedagem | servidor sempre ligado | container no Cloud Run, escala a zero |

## Como rodar local

```bash
npm install
gcloud auth application-default login   # credencial do BigQuery da sua máquina
npm run dev                              # http://localhost:3000
```

Sem `AUTH_GOOGLE_ID` o app abre em **modo aberto** com um aviso na tela. Isso só vale em
`npm run dev`: em produção (`npm run build && npm start`, ou na Vercel) sem login configurado,
o app **bloqueia o acesso**. É diferente do Streamlit de propósito, porque o link de produção é público.

## Estrutura

```
src/
  auth.ts                       Auth.js: login Google + checagem da allowlist no login
  lib/
    model.ts                    regras do farol, SLA, conversões e formatação (roda no servidor e no navegador)
    queries.ts                  SQL das agregações (o que era o load_data() em pandas)
    data.ts                     monta o payload do dashboard; cache de 30 min
    bq.ts                       cliente BigQuery (credencial do Cloud Run, da máquina ou JSON)
    allowlist.ts                leitura da greenhouse_dash_access, cache de 60 s por e-mail
    acesso.ts                   gate de toda página e API (fail closed)
  app/
    page.tsx                    gate + dashboard
    api/pessoas/route.ts        lista de candidatos de um recorte, sob demanda e autenticada
    api/auth/[...nextauth]      rotas do Auth.js
  components/
    App.tsx                     cabeçalho, abas, tema claro/escuro
    tabs/                       Visão Gerencial, Farol Executivo, Visão do Pipe, Comparação, Como ler
    charts.tsx, ui.tsx          gráficos e componentes
```

As regras de negócio estão em `lib/model.ts` e `lib/data.ts`, portadas 1:1 do `app.py`. **Quando uma
regra mudar no Streamlit, mude aqui também** (e na aba "Como ler"). A paridade foi conferida com os
dados reais: as células do farol, os KPIs da Visão Gerencial, os parados e os recortes filtrados batem.

## Deploy no Google Cloud Run (produção)

Por que Cloud Run: a política da organização **não permite gerar chave JSON** de service account. No
Cloud Run a service account fica anexada ao serviço e o app pega a credencial sozinho (ADC), sem
nenhuma chave. Nada muda no código entre local e produção.

Arquivos do deploy: `Dockerfile.farol_hiring` (build do Next em modo standalone, roda como usuário sem
privilégio), `.dockerignore` e `.gcloudignore` (segredos e `node_modules` nunca sobem).

Região: **`us-central1`**, a mesma dos datasets `greenhouse_*`.

### Ambientes (dev e prod)

O app lê o dataset **`greenhouse_<ENV>`**, pela variável de ambiente `ENV`:

| `ENV` | Dataset lido | Uso |
|---|---|---|
| `dev` (padrão) | `br-in-dataplatform.greenhouse_dev` | homologação e desenvolvimento local |
| `prod` | `br-in-dataplatform.greenhouse_prod` | produção |

A mesma imagem sobe como dois serviços (ex.: `farol-hiring-app-dev` com `ENV=dev` e
`farol-hiring-app` com `ENV=prod`). Tudo sai desse dataset: as duas views, as tabelas de origem e a
allowlist `greenhouse_dash_access`. Para um nome fora do padrão, `BQ_DATASET` (nome completo) ganha de `ENV`.

**As views precisam existir no dataset do ambiente.** O SQL delas está em `sql/`, com os marcadores
`{{PROJETO}}` e `{{DATASET}}`, e o script troca e cria:

```bash
scripts/criar-views.sh prod             # cria/atualiza vw_farol_base e vw_farol_demanda em greenhouse_prod
scripts/criar-views.sh prod --qa        # idem, e roda as queries de QA
scripts/criar-views.sh prod --dry-run   # só mostra o SQL gerado
```

Rode de novo sempre que o SQL das views mudar. A fonte original é a pasta `sql/` do repo do
Streamlit (`Farol-Hiring`); ao mudar uma regra lá, traga para cá trocando `br-in-dataplatform` por
`{{PROJETO}}` e `greenhouse_dev` por `{{DATASET}}`.

### 1. Uma vez: service account do app (sem chave)

```bash
PROJETO=br-in-dataplatform
DATASET=greenhouse_prod     # greenhouse_<ENV> do serviço
SA=farol-hiring-web@$PROJETO.iam.gserviceaccount.com

gcloud iam service-accounts create farol-hiring-web --project=$PROJETO \
  --display-name="Farol de Hiring (Cloud Run)"

# leitura do dataset inteiro (a allowlist mora nele) e permissão de rodar query
bq add-iam-policy-binding --member=serviceAccount:$SA --role=roles/bigquery.dataViewer $PROJETO:$DATASET
gcloud projects add-iam-policy-binding $PROJETO --member=serviceAccount:$SA --role=roles/bigquery.jobUser
# só em dev: lá as tabelas de demanda são externas, lidas do bucket (em prod são tabelas normais)
# gcloud storage buckets add-iam-policy-binding gs://idp-bucket-dev --member=serviceAccount:$SA --role=roles/storage.objectViewer
```

### 2. Uma vez: segredos do login no Secret Manager

Passo a passo detalhado (de onde vem cada valor, Console e erros comuns): [docs/configurar-login-google.md](docs/configurar-login-google.md).

```bash
printf '%s' '<client secret do OAuth>' | gcloud secrets create farol-auth-google-secret --data-file=- --project=$PROJETO
openssl rand -base64 32 | tr -d '\n' | gcloud secrets create farol-auth-secret --data-file=- --project=$PROJETO

for s in farol-auth-google-secret farol-auth-secret; do
  gcloud secrets add-iam-policy-binding $s --project=$PROJETO \
    --member=serviceAccount:$SA --role=roles/secretmanager.secretAccessor
done
```

O client OAuth (Console → APIs e serviços → Credenciais → ID do cliente OAuth, tipo "Aplicativo
da Web", tela de consentimento **Interna**) não é chave de service account: a política não o bloqueia.

### 3. Deploy (e a cada nova versão)

```bash
gcloud run deploy farol-hiring --source . --project=$PROJETO --region=us-central1 \
  --service-account=$SA --allow-unauthenticated \
  --memory=1Gi --cpu=1 --min-instances=0 --max-instances=3 \
  --set-env-vars=ENV=prod,AUTH_GOOGLE_ID=<client id>,AUTH_GOOGLE_HD=artefact.com \
  --set-secrets=AUTH_GOOGLE_SECRET=farol-auth-google-secret:latest,AUTH_SECRET=farol-auth-secret:latest
```

O `--source .` manda o código para o Cloud Build e publica a imagem no Artifact Registry.
**Atenção:** o `--source .` só usa um arquivo chamado exatamente `Dockerfile`; com o
`Dockerfile.farol_hiring` ele cairia nos buildpacks. Builde a imagem apontando o arquivo
(`docker build -f Dockerfile.farol_hiring .` ou o gatilho do Cloud Build com esse caminho) e faça
`gcloud run deploy ... --image=<imagem>` com as mesmas flags. No fim aparece a URL `https://farol-hiring-<hash>.us-central1.run.app`.

### 4. Uma vez: redirect do login

No client OAuth, adicione o redirect URI `https://<url-do-cloud-run>/api/auth/callback/google`
(e `http://localhost:3000/api/auth/callback/google` para testar local).

### Observações

- **`--allow-unauthenticated`** deixa a URL acessível na internet; quem barra é o login Google + a
  allowlist do app (fail closed). Se a organização bloquear `allUsers` (política *Domain Restricted
  Sharing*), troque por `--no-allow-unauthenticated` e ligue o **IAP** no serviço, liberando
  `domain:artefact.com`; o login do app continua valendo por cima.
- **Cold start**: com `--min-instances=0` o serviço dorme sem uso e o primeiro acesso demora alguns
  segundos a mais. `--min-instances=1` evita isso, com custo de uma instância sempre ligada.
- **Deploy automático** a cada push: Cloud Build → Gatilhos → conectar o repositório GitHub, com
  "Dockerfile" apontando para `Dockerfile.farol_hiring` e o mesmo comando de deploy, ou rodar o passo 3 manualmente.
- O cache de 30 min é por instância (memória/disco do container), o que basta para este volume.

## Deploy na Vercel (alternativa)

Só serve se houver uma chave de service account (`GCP_SERVICE_ACCOUNT_JSON`), o que hoje a
política da organização não permite.

1. Suba este repositório no GitHub e importe em [vercel.com/new](https://vercel.com/new).
   Framework: Next.js (detectado sozinho). Não precisa mudar build nem output.
2. Em **Settings → Environment Variables**, cadastre (modelo em `.env.example`):
   - `GCP_SERVICE_ACCOUNT_JSON`: JSON da service account, de preferência em base64;
   - `AUTH_GOOGLE_ID` e `AUTH_GOOGLE_SECRET`: client OAuth do Google;
   - `AUTH_SECRET`: `npx auth secret`;
   - opcional `AUTH_GOOGLE_HD`: domínio do Google Workspace, para o seletor de conta.
3. No Google Cloud Console, no client OAuth, adicione o redirect URI
   `https://<seu-domínio>.vercel.app/api/auth/callback/google`
   (e `http://localhost:3000/api/auth/callback/google` para testar local).
4. Deploy. Sem as variáveis de login, a página mostra "Login não configurado" e não abre.

### Service account

Mesmas roles do Streamlit, para qualquer hospedagem (comandos do Cloud Run acima):

- `roles/bigquery.dataViewer` no **dataset** do ambiente, `greenhouse_<ENV>` (não recortado nas views: a allowlist mora lá);
- `roles/bigquery.jobUser` no projeto `br-in-dataplatform`;
- só em dev: `roles/storage.objectViewer` no bucket `gs://idp-bucket-dev` (lá as tabelas de demanda são externas; em prod são tabelas normais).

A Storage Read API não é mais necessária: o resultado já vem agregado.

## Autenticação e acesso

- **Autenticação**: Google via Auth.js. O app nunca vê senha.
- **Autorização**: e-mail (normalizado) presente em `br-in-dataplatform.greenhouse_<ENV>.greenhouse_dash_access`.
  Checada no login **e a cada carregamento de página**, com cache de 60 s: remover alguém da tabela vale no
  minuto seguinte, não só quando a sessão (8 h) expirar.
- **Fail closed**: se a allowlist não puder ser lida, ninguém entra, com uma tela que explica que a
  verificação falhou (não que a pessoa foi negada).
- O dashboard é montado no servidor só depois do gate. A API de pessoas faz a mesma checagem.

## Desempenho

- O primeiro acesso a cada 30 min dispara 8 queries agregadas em paralelo no BigQuery (alguns segundos);
  os demais saem do cache em milissegundos.
- Trocar filtro, aba ou abrir detalhe de tempo não chama o servidor. Só a lista de pessoas
  (parados e See You Soon) busca no BigQuery, um recorte por vez, com no máximo 500 linhas.
