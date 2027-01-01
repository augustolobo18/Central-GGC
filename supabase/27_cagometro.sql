-- Central GGC — 27: Cagômetro, o contador secreto do menu (idempotente)
-- Mesma lógica do Cervejômetro (10, 11, 12, 15, 24 e 25), sem o que só existe nas cervejas:
-- total contado fora do site (cervejas_anos) e lançar para outra pessoa (26).
--   cagadas_log               uma linha por confirmação (de -50 a 50, nunca 0), com quem registrou
--   cagadas_fora_ranking      quem saiu do ranking (sem linha = participa); não tem ligação com o das cervejas
--   registrar_cagada(n)       soma ou tira da própria contagem, sempre no ano atual; devolve o painel
--   cagadas_painel(ano)       tudo o que a tela mostra, no mesmo formato do cervejas_painel()
--   cagadas_por_ano()         [{ano, total}] para o "Ano a ano"
--   cagadas_participar(bool)  entra (true) ou sai (false) do ranking, só por si
-- Como nas cervejas, o painel manda o ranking completo e é a tela que esconde quem saiu.

-- ------------------------------------------------------------ tabelas
create table if not exists public.cagadas_log (
  id         bigint generated always as identity primary key,
  conta_id   uuid references public.contas (id) on delete set null,   -- conta removida: o total do ano não muda
  nome       text not null,                                           -- copiado da conta na hora do registro
  ano        int not null check (ano between 2000 and 2100),
  delta      smallint not null check (delta <> 0 and delta between -50 and 50),
  criado_em  timestamptz not null default now()
);
create index if not exists cagadas_log_ano_conta on public.cagadas_log (ano, conta_id);

create table if not exists public.cagadas_fora_ranking (
  conta_id  uuid primary key references public.contas (id) on delete cascade,
  criado_em timestamptz not null default now()
);

-- leitura para qualquer membro logado (o realtime depende dela); escrita só via função
alter table public.cagadas_log          enable row level security;
alter table public.cagadas_fora_ranking enable row level security;

drop policy if exists cagadas_log_select on public.cagadas_log;
create policy cagadas_log_select on public.cagadas_log for select to authenticated
  using ((select public.minha_conta()) is not null);

drop policy if exists cagadas_fora_ranking_select on public.cagadas_fora_ranking;
create policy cagadas_fora_ranking_select on public.cagadas_fora_ranking for select to authenticated
  using ((select public.minha_conta()) is not null);

revoke all on public.cagadas_log, public.cagadas_fora_ranking from anon;
revoke insert, update, delete, truncate, references, trigger
  on public.cagadas_log, public.cagadas_fora_ranking from authenticated;
grant select on public.cagadas_log, public.cagadas_fora_ranking to authenticated;

do $$
declare
  t text;
begin
  foreach t in array array['cagadas_log', 'cagadas_fora_ranking'] loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ------------------------------------------------------------ funções
create or replace function public.cagadas_painel(p_ano int default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
$$;

create or replace function public.registrar_cagada(p_delta int)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
$$;

create or replace function public.cagadas_por_ano()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
$$;

create or replace function public.cagadas_participar(p_participa boolean)
returns void language plpgsql security definer set search_path = '' as $$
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
$$;

-- ------------------------------------------------------------ grants
do $$
declare
  f text;
begin
  foreach f in array array['public.cagadas_painel(int)', 'public.registrar_cagada(int)', 'public.cagadas_por_ano()', 'public.cagadas_participar(boolean)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
