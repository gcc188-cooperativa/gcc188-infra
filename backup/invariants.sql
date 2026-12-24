-- RN05: em contrato aprovado, a soma dos valores brutos das parcelas é o valor total.
DO $$
DECLARE
  violacoes bigint;
BEGIN
  SELECT count(*) INTO violacoes
  FROM (
    SELECT c.id
    FROM contrato c
    LEFT JOIN pagamento p ON p.contrato_id = c.id
    WHERE c.status IN ('ATIVO', 'ENCERRADO')
    GROUP BY c.id, c.valor_total
    HAVING coalesce(sum(p.valor_bruto), 0) <> c.valor_total
  ) divergentes;
  IF violacoes > 0 THEN
    RAISE EXCEPTION 'RN05 violada em % contrato(s)', violacoes;
  END IF;
END
$$;
