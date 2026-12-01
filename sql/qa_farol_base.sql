-- GERADO A PARTIR DE Farol-Hiring/sql/vw_farol_base.sql (repo do Streamlit), parametrizado.
-- {{PROJETO}} e {{DATASET}} são trocados por scripts/criar-views.sh <env>.
-- Não rode este arquivo direto no console: os marcadores não são SQL válido.

-- =====================================================================
-- QA — rodar depois de criar
-- =====================================================================

-- 1) Cobertura de chapter/senioridade. O que ficar com chapter NULL sai
--    das telas por carreira. Esperado: as vagas fora dos 6 chapters.
SELECT chapter, senioridade, COUNT(*) AS candidaturas
FROM `{{PROJETO}}.{{DATASET}}.vw_farol_base`
GROUP BY 1, 2 ORDER BY 1, 2;

-- 2) Etapa que não casou com o de-para. Esperado: zero (fora os vazios).
SELECT etapa_origem, tipo_etapa, COUNT(*) AS candidaturas
FROM `{{PROJETO}}.{{DATASET}}.vw_farol_base`
WHERE tipo_etapa = 'sem mapeamento'
GROUP BY 1, 2 ORDER BY candidaturas DESC;

-- 3) O MAIS IMPORTANTE: destino da conversão que não casou. Esperado:
--    só os 'Interview #n' do pipeline default. Se vier outra coisa, o
--    separador do job_stage_conversion_names não é mais '-->' e o
--    gráfico de conversão fica errado sem dar erro.
SELECT DISTINCT
  c.job_stage_conversion_names,
  TRIM(SPLIT(c.job_stage_conversion_names, '-->')[SAFE_OFFSET(1)]) AS destino_extraido
FROM `{{PROJETO}}.{{DATASET}}.greenhouse_v_stage_conversion_by_job` c
WHERE TRIM(SPLIT(c.job_stage_conversion_names, '-->')[SAFE_OFFSET(1)]) NOT IN (
  'Avaliação de currículo','Curriculo selecionado','Application Review',
  'Envio do Case Escrito','Avaliação case escrito','Entrevista Fit',
  'Entrevista Técnica 1','Entrevista Técnica 2','Conversa com André',
  'Conversa Final','Conversa com a Marina','Offer','See you soon','See you Soon'
);

-- 4) Sanidade do funil: o volume tem que cair etapa a etapa.
SELECT etapa, ordem_etapa, SUM(flag_ativo) AS ativos, COUNT(*) AS total
FROM `{{PROJETO}}.{{DATASET}}.vw_farol_base`
WHERE tipo_etapa = 'funil'
GROUP BY 1, 2 ORDER BY ordem_etapa;

-- 5) Os flags batem? Esperado: aceites <= ofertas, contratados <= aceites,
--    e ativos > 0 (se zerar, o domínio de application_status mudou).
SELECT SUM(flag_oferta) AS ofertas, SUM(flag_aceite) AS aceites,
       SUM(flag_contratado) AS contratados, SUM(flag_ativo) AS ativos,
       COUNT(*) AS candidaturas
FROM `{{PROJETO}}.{{DATASET}}.vw_farol_base`;
