-- Impressão digital dos dados de negócio para comparar origem e restauração (CA-13).
-- Saída estável: psql -At -v ON_ERROR_STOP=1 -f e2e/fingerprint.sql.
SELECT item, valor FROM (
  SELECT 'usuario' AS item, count(*)::text AS valor FROM usuario
  UNION ALL SELECT 'cooperado', count(*)::text FROM cooperado
  UNION ALL SELECT 'cliente', count(*)::text FROM cliente
  UNION ALL SELECT 'contrato', count(*)::text FROM contrato
  UNION ALL SELECT 'pagamento', count(*)::text FROM pagamento
  UNION ALL SELECT 'despesa', count(*)::text FROM despesa
  UNION ALL SELECT 'refresh_token', count(*)::text FROM refresh_token
  UNION ALL SELECT 'soma:' || contrato_id, sum(valor_bruto)::text
    FROM pagamento GROUP BY contrato_id
) f
ORDER BY item;
