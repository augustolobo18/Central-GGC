-- Central GGC — retrato do banco: Cagômetro (gerado em 2027-01-01 por supabase/atual/gerar.sql)
-- NÃO RODE ESTE ARQUIVO. É só para ler como o banco está agora. Mudança no banco é migração
-- numerada em supabase/ (NN_nome.sql); depois de aplicar, gere este retrato de novo.

-- =============================== tabelas ===============================

create table public.cagadas_log (
  id bigint generated always as identity,
  conta_id uuid,
  nome text not null,
  ano integer not null,
  delta smallint not null,
  criado_em timestamp with time zone default now() not null,
  constraint cagadas_log_pkey PRIMARY KEY (id),
  constraint cagadas_log_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE SET NULL,
  constraint cagadas_log_ano_check CHECK (((ano >= 2000) AND (ano <= 2100))),
  constraint cagadas_log_delta_check CHECK (((delta <> 0) AND ((delta >= '-50'::integer) AND (delta <= 50))))
);
CREATE INDEX cagadas_log_ano_conta ON public.cagadas_log USING btree (ano, conta_id);
alter table public.cagadas_log enable row level security;
grant maintain, select on public.cagadas_log to authenticated;
create policy cagadas_log_select on public.cagadas_log for select to authenticated
  using ((( SELECT minha_conta() AS minha_conta) IS NOT NULL));
alter publication supabase_realtime add table public.cagadas_log;

create table public.cagadas_fora_ranking (
  conta_id uuid not null,
  criado_em timestamp with time zone default now() not null,
  constraint cagadas_fora_ranking_pkey PRIMARY KEY (conta_id),
  constraint cagadas_fora_ranking_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE CASCADE
);
alter table public.cagadas_fora_ranking enable row level security;
grant maintain, select on public.cagadas_fora_ranking to authenticated;
create policy cagadas_fora_ranking_select on public.cagadas_fora_ranking for select to authenticated
  using ((( SELECT minha_conta() AS minha_conta) IS NOT NULL));
alter publication supabase_realtime add table public.cagadas_fora_ranking;

-- =============================== funções ================================

CREATE OR REPLACE FUNCTION public.cagadas_painel(p_ano integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta     uuid := public.minha_conta();
  v_ano_atual int  := public.ano_brasilia();
  v_ano       int  := coalesce(p_ano, public.ano_brasilia());
  v_total     int;
  v_meu       int;
  v_anos      jsonb;
  v_ranking   jsonb;
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  select coalesce(sum(l.delta), 0)::int, coalesce(sum(l.delta) filter (where l.conta_id = v_conta), 0)::int
    into v_total, v_meu
    from public.cagadas_log l where l.ano = v_ano;

  -- anos do log: começa no menor ano e pula para o próximo pelo índice, sem ler as linhas
  with recursive anos_log(a) as (
    select min(l.ano) from public.cagadas_log l
    union all
    select (select min(l.ano) from public.cagadas_log l where l.ano > anos_log.a)
      from anos_log where anos_log.a is not null
  )
  select jsonb_agg(t.a order by t.a desc) into v_anos
    from (select anos_log.a from anos_log where anos_log.a is not null
          union select v_ano_atual) t;

  select coalesce(jsonb_agg(jsonb_build_object(
           'posicao', r.posicao, 'conta_id', r.conta_id, 'nome', r.nome, 'apelido', r.apelido,
           'foto_url', r.foto_url, 'total', r.total, 'eu', r.conta_id = v_conta,
           'participa', not exists (select 1 from public.cagadas_fora_ranking x where x.conta_id = r.conta_id))
           order by r.total desc, coalesce(r.apelido, r.nome)), '[]'::jsonb)
    into v_ranking
    from (select c.id as conta_id, c.nome, c.apelido, c.foto_url, s.total,
                 rank() over (order by s.total desc)::int as posicao
            from (select l.conta_id, sum(l.delta)::int as total
                    from public.cagadas_log l
                   where l.ano = v_ano and l.conta_id is not null
                   group by l.conta_id) s
            join public.contas c on c.id = s.conta_id
           where s.total > 0) r;

  return jsonb_build_object(
    'ano',         v_ano,
    'ano_atual',   v_ano_atual,
    'anos',        v_anos,
    'total',       v_total,
    'tem_ranking', true,
    'meu_total',   v_meu,
    'participo',   not exists (select 1 from public.cagadas_fora_ranking x where x.conta_id = v_conta),
    'ranking',     v_ranking
  );
end;
$function$;
grant execute on function public.cagadas_painel(p_ano integer) to authenticated;

CREATE OR REPLACE FUNCTION public.cagadas_participar(p_participa boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta uuid := public.minha_conta();
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  if p_participa is null then
    raise exception 'Diga se quer entrar ou sair do ranking.';
  end if;
  if p_participa then
    delete from public.cagadas_fora_ranking where conta_id = v_conta;
  else
    insert into public.cagadas_fora_ranking (conta_id) values (v_conta) on conflict do nothing;
  end if;
end;
$function$;
grant execute on function public.cagadas_participar(p_participa boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.cagadas_por_ano()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  return (
    select jsonb_agg(jsonb_build_object('ano', t.ano, 'total', t.total) order by t.ano)
      from (select u.ano, sum(u.n)::int as total
              from (select l.ano, l.delta as n from public.cagadas_log l
                    union all
                    select public.ano_brasilia(), 0) u
             group by u.ano) t);
end;
$function$;
grant execute on function public.cagadas_por_ano() to authenticated;

CREATE OR REPLACE FUNCTION public.registrar_cagada(p_delta integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta uuid;
  v_nome  text;
  v_ano   int := public.ano_brasilia();
  v_meu   int;
begin
  select c.id, c.nome into v_conta, v_nome from public.contas c where c.user_id = auth.uid();
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  if p_delta is null or p_delta = 0 or p_delta not between -50 and 50 then
    raise exception 'A quantidade precisa ser de -50 a 50, sem ser zero.';
  end if;

  -- uma confirmação por vez por membro: duas retiradas ao mesmo tempo não deixam a contagem negativa
  perform pg_advisory_xact_lock(hashtextextended('cagada:' || v_conta::text, 0));

  if p_delta < 0 then
    select coalesce(sum(l.delta), 0) into v_meu
      from public.cagadas_log l where l.ano = v_ano and l.conta_id = v_conta;
    if v_meu + p_delta < 0 then
      raise exception 'Você tem % em % e não dá para tirar %.', v_meu, v_ano, -p_delta;
    end if;
  end if;

  insert into public.cagadas_log (conta_id, nome, ano, delta) values (v_conta, v_nome, v_ano, p_delta);
  return public.cagadas_painel(v_ano);
end;
$function$;
grant execute on function public.registrar_cagada(p_delta integer) to authenticated;
