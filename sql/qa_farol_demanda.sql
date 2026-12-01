-- GERADO A PARTIR DE Farol-Hiring/sql/vw_farol_demanda.sql (repo do Streamlit), parametrizado.
-- {{PROJETO}} e {{DATASET}} são trocados por scripts/criar-views.sh <env>.
-- Não rode este arquivo direto no console: os marcadores não são SQL válido.

-- =====================================================================
-- QA
-- =====================================================================

-- 1) Quanto de demanda está sendo DESCARTADO pelo de-para, e por quê.
--    Serve para ninguém achar que o farol cobre a empresa inteira.
WITH tudo AS (
  SELECT career_description, level_description,
         LEFT(CAST(year_month_date AS STRING), 7) AS mes,
         staffing_monthly_total AS fte
  FROM `{{PROJETO}}.{{DATASET}}.f_resource_request_manual`
)
SELECT
  CASE
    WHEN career_description NOT IN ('Analytics Engineer','Data Engineering','Data Science','Consulting')
      THEN 'carreira sem chapter no farol'
    WHEN level_description NOT IN ('Intern','Entry 1','Entry 2','Entry 3','Associate 2','Associate 3',
                                   'Senior 1','Senior 2','Senior 3')
      THEN 'nível que não se contrata por este funil'
    ELSE 'dentro do farol'
  END                        AS situacao,
  ROUND(SUM(fte), 1)         AS fte_demanda,
  COUNT(*)                   AS linhas
FROM tudo
GROUP BY 1 ORDER BY fte_demanda DESC;

-- 2) A curva de demanda líquida por chapter, mês a mês.
SELECT mes, chapter, ROUND(SUM(demanda_liquida_fte), 1) AS liquida
FROM `{{PROJETO}}.{{DATASET}}.vw_farol_demanda`
GROUP BY 1, 2 ORDER BY mes, chapter;

-- 3) Chapters com pipe no Greenhouse mas sem NENHUMA demanda.
--    Esperado hoje: AI Engineering e Software Engineering.
SELECT DISTINCT b.chapter
FROM `{{PROJETO}}.{{DATASET}}.vw_farol_base` b
LEFT JOIN `{{PROJETO}}.{{DATASET}}.vw_farol_demanda` d
  ON d.chapter = b.chapter
WHERE b.chapter IS NOT NULL AND d.chapter IS NULL;
