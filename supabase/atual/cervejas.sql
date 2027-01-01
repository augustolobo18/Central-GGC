-- Central GGC — retrato do banco: cervejas (gerado em 2026-12-31 por supabase/atual/gerar.sql)
-- NÃO RODE ESTE ARQUIVO. É só para ler como o banco está agora. Mudança no banco é migração
-- numerada em supabase/ (NN_nome.sql); depois de aplicar, gere este retrato de novo.

-- =============================== tabelas ===============================

create table public.cervejas_log (
  id bigint generated always as identity,
  conta_id uuid,
  ano integer not null,
  delta smallint not null,
  criado_em timestamp with time zone default now() not null,
  nome text not null,
  constraint cervejas_log_pkey PRIMARY KEY (id),
  constraint cervejas_log_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE SET NULL,
  constraint cervejas_log_ano_check CHECK (((ano >= 2000) AND (ano <= 2100))),
  constraint cervejas_log_delta_check CHECK (((delta <> 0) AND ((delta >= '-50'::integer) AND (delta <= 50))))
);
CREATE INDEX cervejas_log_ano_conta ON public.cervejas_log USING btree (ano, conta_id);
alter table public.cervejas_log enable row level security;
grant maintain, select on public.cervejas_log to authenticated;
create policy cervejas_log_select on public.cervejas_log for select to authenticated
  using ((( SELECT minha_conta() AS minha_conta) IS NOT NULL));
alter publication supabase_realtime add table public.cervejas_log;

create table public.cervejas_anos (
  ano integer not null,
  total_externo integer default 0 not null,
  origem text,
  constraint cervejas_anos_pkey PRIMARY KEY (ano),
  constraint cervejas_anos_ano_check CHECK (((ano >= 2000) AND (ano <= 2100))),
  constraint cervejas_anos_total_externo_check CHECK ((total_externo >= 0))
);
alter table public.cervejas_anos enable row level security;
grant maintain, select on public.cervejas_anos to authenticated;
create policy cervejas_anos_select on public.cervejas_anos for select to authenticated
  using ((( SELECT minha_conta() AS minha_conta) IS NOT NULL));

create table public.cervejas_fora_ranking (
  conta_id uuid not null,
  criado_em timestamp with time zone default now() not null,
  constraint cervejas_fora_ranking_pkey PRIMARY KEY (conta_id),
  constraint cervejas_fora_ranking_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE CASCADE
);
alter table public.cervejas_fora_ranking enable row level security;
grant maintain, select on public.cervejas_fora_ranking to authenticated;
create policy cervejas_fora_ranking_select on public.cervejas_fora_ranking for select to authenticated
  using ((( SELECT minha_conta() AS minha_conta) IS NOT NULL));
alter publication supabase_realtime add table public.cervejas_fora_ranking;

-- =============================== funções ================================

CREATE OR REPLACE FUNCTION public.cervejas_adicionar_para(p_conta uuid, p_quantidade integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_nome text;
  v_ano  int := public.ano_brasilia();
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  if p_quantidade is null or p_quantidade not between 1 and 50 then
    raise exception 'Para outra pessoa, a quantidade precisa ser de 1 a 50.';
  end if;
  select c.nome into v_nome from public.contas c where c.id = p_conta;
  if not found then
    raise exception 'Essa pessoa não está mais no GGC.';
  end if;

  insert into public.cervejas_log (conta_id, nome, ano, delta) values (p_conta, v_nome, v_ano, p_quantidade);
  return public.cervejas_painel(v_ano);
end;
$function$;
grant execute on function public.cervejas_adicionar_para(p_conta uuid, p_quantidade integer) to authenticated;

CREATE OR REPLACE FUNCTION public.cervejas_membros()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta uuid := public.minha_conta();
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  return (
    select jsonb_agg(jsonb_build_object(
             'conta_id', c.id, 'nome', c.nome, 'apelido', c.apelido, 'foto_url', c.foto_url, 'eu', c.id = v_conta)
             order by lower(coalesce(c.apelido, c.nome)))
      from public.contas c);
end;
$function$;
grant execute on function public.cervejas_membros() to authenticated;

CREATE OR REPLACE FUNCTION public.cervejas_painel(p_ano integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta     uuid := public.minha_conta();
  v_ano_atual int  := public.ano_brasilia();
  v_ano       int  := coalesce(p_ano, public.ano_brasilia());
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
             'foto_url', r.foto_url, 'total', r.total, 'eu', r.conta_id = v_conta,
             'participa', not exists (select 1 from public.cervejas_fora_ranking x where x.conta_id = r.conta_id))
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
    'participo',     not exists (select 1 from public.cervejas_fora_ranking x where x.conta_id = v_conta),
    'ranking',       v_ranking
  );
end;
$function$;
grant execute on function public.cervejas_painel(p_ano integer) to authenticated;

CREATE OR REPLACE FUNCTION public.cervejas_participar(p_participa boolean)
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
    delete from public.cervejas_fora_ranking where conta_id = v_conta;
  else
    insert into public.cervejas_fora_ranking (conta_id) values (v_conta) on conflict do nothing;
  end if;
end;
$function$;
grant execute on function public.cervejas_participar(p_participa boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.cervejas_por_ano()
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
              from (select a.ano, a.total_externo as n from public.cervejas_anos a
                    union all
                    select l.ano, l.delta from public.cervejas_log l
                    union all
                    select public.ano_brasilia(), 0) u
             group by u.ano) t);
end $function$;
grant execute on function public.cervejas_por_ano() to authenticated;

CREATE OR REPLACE FUNCTION public.registrar_cerveja(p_delta integer)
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
  perform pg_advisory_xact_lock(hashtextextended('cerveja:' || v_conta::text, 0));

  if p_delta < 0 then
    select coalesce(sum(l.delta), 0) into v_meu
      from public.cervejas_log l where l.ano = v_ano and l.conta_id = v_conta;
    if v_meu + p_delta < 0 then
      raise exception 'Você tem % em % e não dá para tirar %.', v_meu, v_ano, -p_delta;
    end if;
  end if;

  insert into public.cervejas_log (conta_id, nome, ano, delta) values (v_conta, v_nome, v_ano, p_delta);
  return public.cervejas_painel(v_ano);
end;
$function$;
grant execute on function public.registrar_cerveja(p_delta integer) to authenticated;
