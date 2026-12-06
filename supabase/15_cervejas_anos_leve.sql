-- Central GGC — 15: lista de anos do Cervejômetro sem ler o log inteiro (idempotente)
-- Antes, cervejas_painel() montava a lista de anos do seletor com "select l.ano from cervejas_log",
-- que percorre o log inteiro toda vez que a tela abre. Agora ela pula de ano em ano pelo índice
-- (ano, conta_id): uma busca no índice por ano que existe no log, não importa quantas linhas ele tenha.
-- O resto da função é igual ao 10_cervejas.sql.

create or replace function public.cervejas_painel(p_ano int default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_conta     uuid := public.minha_conta();
  v_ano_atual int  := public.cerveja_ano_atual();
  v_ano       int  := coalesce(p_ano, public.cerveja_ano_atual());
  v_externo   int  := 0;
  v_de_fora   boolean;
  v_site      int;
  v_meu       int;
  v_anos      jsonb;
  v_ranking   jsonb := '[]'::jsonb;
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  select a.total_externo into v_externo from public.cervejas_anos a where a.ano = v_ano;
  v_de_fora := found;

  select coalesce(sum(l.delta), 0)::int into v_site
    from public.cervejas_log l where l.ano = v_ano;
  select coalesce(sum(l.delta), 0)::int into v_meu
    from public.cervejas_log l where l.ano = v_ano and l.conta_id = v_conta;

  -- anos do log: começa no menor ano e pula para o próximo pelo índice, sem ler as linhas
  with recursive anos_log(a) as (
    select min(l.ano) from public.cervejas_log l
    union all
    select (select min(l.ano) from public.cervejas_log l where l.ano > anos_log.a)
      from anos_log where anos_log.a is not null
  )
  select coalesce(jsonb_agg(t.a order by t.a desc), '[]'::jsonb) into v_anos
    from (select a.ano as a from public.cervejas_anos a
          union select anos_log.a from anos_log where anos_log.a is not null
          union select v_ano_atual) t;

  if not v_de_fora then
    select coalesce(jsonb_agg(jsonb_build_object(
             'posicao', r.posicao, 'conta_id', r.conta_id, 'nome', r.nome, 'apelido', r.apelido,
             'foto_url', r.foto_url, 'total', r.total, 'eu', r.conta_id = v_conta)
             order by r.total desc, coalesce(r.apelido, r.nome)), '[]'::jsonb)
      into v_ranking
      from (select c.id as conta_id, c.nome, c.apelido, c.foto_url, s.total,
                   rank() over (order by s.total desc)::int as posicao
              from (select l.conta_id, sum(l.delta)::int as total
                      from public.cervejas_log l
                     where l.ano = v_ano and l.conta_id is not null
                     group by l.conta_id) s
              join public.contas c on c.id = s.conta_id
             where s.total > 0) r;
  end if;

  return jsonb_build_object(
    'ano',           v_ano,
    'ano_atual',     v_ano_atual,
    'anos',          v_anos,
    'total',         coalesce(v_externo, 0) + v_site,
    'total_externo', coalesce(v_externo, 0),
    'tem_ranking',   not v_de_fora,
    'meu_total',     v_meu,
    'ranking',       v_ranking
  );
end;
$$;
