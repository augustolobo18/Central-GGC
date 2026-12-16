-- GGC Awards — 23: sai a coluna "tipo" de votos e apuracoes (idempotente)
-- Desde a 06 só existe voto em candidato: a coluna só aceitava 'nominal' e todo filtro por ela era
-- sempre verdadeiro. As quatro funções que a citavam perdem só esse pedaço (o resto da definição fica
-- como está); se o texto esperado não aparecer, a migração para sem mudar nada.
--   votar()             grava o voto sem o 'nominal'
--   topo_principal()    conta os votos do GGC Of The Year sem filtrar o tipo
--   encerrar_votacao()  congela a apuração sem o tipo
--   apuracao_painel()   as linhas dos Resultados saem sem "tipo" (a tela já não lê o campo)
-- Rodar só depois que a tela de Resultados sem "tipo" estiver no ar: a versão anterior da tela filtra
-- as linhas por tipo = 'nominal' e ficaria vazia.

do $$
declare
  f   regprocedure;
  def text;
  novo text;
begin
  foreach f in array array['public.votar(jsonb)', 'public.topo_principal(int)', 'public.encerrar_votacao()',
                           'public.apuracao_painel(int, boolean)']::regprocedure[] loop
    def := pg_get_functiondef(f);
    if def !~ '\mtipo\M' then
      continue;   -- já está sem tipo
    end if;
    novo := def;
    -- votar: insert into public.votos (ano, categoria_id, conta_id, tipo) select v_ano, c.id, t.id, 'nominal'
    novo := regexp_replace(novo, ',\s*tipo\)(\s*select v_ano, c\.id, t\.id), ''nominal''', ')\1');
    -- topo_principal: ... and v.tipo = 'nominal' and ...
    novo := regexp_replace(novo, '\s+and v\.tipo = ''nominal''', '');
    -- apuracao_painel (antes do encerrar, que também casaria com ", v.tipo,"): campo "tipo" das
    -- linhas e o agrupamento do ao vivo
    novo := regexp_replace(novo, '''tipo'', [av]\.tipo,\s*', '', 'g');
    novo := regexp_replace(novo, ', x\.tipo', '', 'g');
    -- encerrar_votacao: coluna, select e group by
    novo := regexp_replace(novo, 'principal, tipo, numero', 'principal, numero');
    novo := regexp_replace(novo, ', v\.tipo,', ',', 'g');
    if novo ~ '\mtipo\M' then
      raise exception 'Sobrou "tipo" em %: confira a definição antes de rodar a 23', f;
    end if;
    execute novo;
  end loop;
end $$;

alter table public.votos     drop constraint if exists votos_tipo_check;
alter table public.apuracoes drop constraint if exists apuracoes_tipo_check;
alter table public.votos     drop column if exists tipo;
alter table public.apuracoes drop column if exists tipo;
