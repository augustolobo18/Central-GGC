-- Central GGC — 10: contador de cervejas (idempotente)
-- Cada + ou - de um membro vira uma linha em cervejas_log. Só registrar_cerveja() escreve
-- no log, e o log não é editado nem apagado: corrigir um + errado é registrar um -.
--   Total do ano   = total de fora do site (cervejas_anos) + soma do log do ano
--   Ranking do ano = soma do log por membro
-- Ano que está em cervejas_anos começou fora do site (2026 era contado na descrição do
-- grupo do WhatsApp): mostra o total, mas não tem ranking, porque sairia incompleto.
-- O ano de cada + ou - é o ano corrente no horário de Brasília, definido pelo banco.

-- ------------------------------------------------------------ tabelas
create table if not exists public.cervejas_log (
  id         bigint generated always as identity primary key,
  conta_id   uuid references public.contas (id) on delete set null,   -- conta removida: o total do ano não muda
  ano        int not null check (ano between 2000 and 2100),
  delta      smallint not null check (delta in (1, -1)),
  criado_em  timestamptz not null default now()
);
create index if not exists cervejas_log_ano_conta on public.cervejas_log (ano, conta_id);

create table if not exists public.cervejas_anos (
  ano            int primary key check (ano between 2000 and 2100),
  total_externo  int not null default 0 check (total_externo >= 0),   -- cervejas contadas fora do site
  origem         text
);

-- 2026 começou no WhatsApp. O número real é gravado via SQL:
--   update public.cervejas_anos set total_externo = <total do zap> where ano = 2026;
insert into public.cervejas_anos (ano, total_externo, origem)
values (2026, 0, 'descrição do grupo do WhatsApp')
on conflict (ano) do nothing;

-- ------------------------------------------------------------ RLS e grants
alter table public.cervejas_log  enable row level security;
alter table public.cervejas_anos enable row level security;

-- leitura para qualquer membro logado (o realtime do contador depende dela); escrita só via função
drop policy if exists cervejas_log_select on public.cervejas_log;
create policy cervejas_log_select on public.cervejas_log for select to authenticated
  using ((select public.minha_conta()) is not null);

drop policy if exists cervejas_anos_select on public.cervejas_anos;
create policy cervejas_anos_select on public.cervejas_anos for select to authenticated
  using ((select public.minha_conta()) is not null);

revoke all on public.cervejas_log, public.cervejas_anos from anon;
revoke insert, update, delete, truncate, references, trigger
  on public.cervejas_log, public.cervejas_anos from authenticated;

-- ------------------------------------------------------------ funções
create or replace function public.cerveja_ano_atual()
returns int language sql stable set search_path = '' as $$
  select extract(year from now() at time zone 'America/Sao_Paulo')::int
$$;

-- Tudo o que a tela de cervejas mostra para um ano (padrão: o ano atual)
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

  select coalesce(jsonb_agg(t.a order by t.a desc), '[]'::jsonb) into v_anos
    from (select a.ano as a from public.cervejas_anos a
          union select l.ano from public.cervejas_log l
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

-- + ou - de quem está logado, sempre no ano atual. Devolve o painel do ano atualizado.
create or replace function public.registrar_cerveja(p_delta int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_conta uuid := public.minha_conta();
  v_ano   int  := public.cerveja_ano_atual();
  v_meu   int;
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  if p_delta is null or p_delta not in (1, -1) then
    raise exception 'Só dá para somar ou tirar uma cerveja por vez.';
  end if;

  -- um registro por vez por membro: dois "-" ao mesmo tempo não deixam a contagem negativa
  perform pg_advisory_xact_lock(hashtextextended('cerveja:' || v_conta::text, 0));

  if p_delta = -1 then
    select coalesce(sum(l.delta), 0) into v_meu
      from public.cervejas_log l where l.ano = v_ano and l.conta_id = v_conta;
    if v_meu <= 0 then
      raise exception 'Você não tem cerveja em % para tirar.', v_ano;
    end if;
  end if;

  insert into public.cervejas_log (conta_id, ano, delta) values (v_conta, v_ano, p_delta);
  return public.cervejas_painel(v_ano);
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array['public.cervejas_painel(int)', 'public.registrar_cerveja(int)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  -- só uso interno
  revoke all on function public.cerveja_ano_atual() from public, anon, authenticated;
end $$;

-- ------------------------------------------------------------ realtime
-- o total e o ranking atualizam sozinhos quando alguém registra
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'cervejas_log'
  ) then
    alter publication supabase_realtime add table public.cervejas_log;
  end if;
end $$;
