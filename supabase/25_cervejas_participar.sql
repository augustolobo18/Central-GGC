-- Central GGC — 25: ranking de cervejas só para quem quer (idempotente)
--   cervejas_fora_ranking      quem saiu do ranking (sem linha = participa); vale para todos os anos
--   cervejas_participar(bool)  o membro entra (true) ou sai (false) do ranking, só por si
--   cervejas_painel()          o ranking continua completo, com 'participa' em cada pessoa, e traz
--                              'participo' (quem chamou). Quem esconde é a tela; a contagem não muda.

-- ------------------------------------------------------------ quem saiu do ranking
create table if not exists public.cervejas_fora_ranking (
  conta_id  uuid primary key references public.contas(id) on delete cascade,
  criado_em timestamptz not null default now()
);
alter table public.cervejas_fora_ranking enable row level security;
-- leitura para qualquer membro logado (o realtime depende dela); escrita só via função
drop policy if exists cervejas_fora_ranking_select on public.cervejas_fora_ranking;
create policy cervejas_fora_ranking_select on public.cervejas_fora_ranking for select to authenticated
  using ((select public.minha_conta()) is not null);
revoke all on public.cervejas_fora_ranking from anon;
revoke insert, update, delete, truncate, references, trigger on public.cervejas_fora_ranking from authenticated;
grant select on public.cervejas_fora_ranking to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'cervejas_fora_ranking'
  ) then
    alter publication supabase_realtime add table public.cervejas_fora_ranking;
  end if;
end $$;

create or replace function public.cervejas_participar(p_participa boolean)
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
    delete from public.cervejas_fora_ranking where conta_id = v_conta;
  else
    insert into public.cervejas_fora_ranking (conta_id) values (v_conta) on conflict do nothing;
  end if;
end;
$$;

-- ------------------------------------------------------------ painel (o da 22, mais participa/participo)
create or replace function public.cervejas_painel(p_ano int default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
$$;

-- ------------------------------------------------------------ grants
revoke all on function public.cervejas_participar(boolean) from public, anon;
grant execute on function public.cervejas_participar(boolean) to authenticated;
revoke all on function public.cervejas_painel(int) from public, anon;
grant execute on function public.cervejas_painel(int) to authenticated;
