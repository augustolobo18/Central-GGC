-- Central GGC — 18: bolão de futebol (idempotente)
-- Votação totalmente à parte do GGC Awards: cada membro palpita o campeão de cada competição.
--
--   futebol_competicoes  cadastro das competições (CRUD só de admin e dev)
--   futebol_palpites     um palpite por (ano, competição, membro)
--
-- Janela: o bolão de cada ano fica aberto em JANEIRO (horário de Brasília). Deu fevereiro,
-- fecha sozinho e os palpites do ano ficam guardados, sem edição.
-- Enquanto o bolão está aberto, ninguém vê o palpite dos outros, só QUEM já palpitou
-- (evita copiar). Depois que fecha, todo mundo vê tudo.
-- Como nas cervejas e nas sugestões, o nome de quem palpitou é copiado na hora: o palpite
-- continua dizendo de quem era mesmo se a conta for removida (conta_id vira null).
-- Leitura dos palpites só via futebol_painel(); escrita só via futebol_salvar_palpites().

-- ------------------------------------------------------------ tabelas
create table if not exists public.futebol_competicoes (
  id         bigint generated always as identity primary key,
  ordem      int not null default 0,
  nome       text not null check (char_length(btrim(nome)) between 1 and 60),
  descricao  text check (descricao is null or char_length(descricao) <= 120),
  ativa      boolean not null default true,
  criado_em  timestamptz not null default now()
);
create unique index if not exists futebol_competicoes_nome on public.futebol_competicoes (lower(btrim(nome)));

comment on table  public.futebol_competicoes       is 'Competições do bolão de futebol (cadastro de admin e dev)';
comment on column public.futebol_competicoes.ordem is 'Posição na tela do bolão (1, 2, 3...)';
comment on column public.futebol_competicoes.ativa is 'Entra no bolão dos próximos anos. Desativar não apaga palpites já feitos';

create table if not exists public.futebol_palpites (
  id             bigint generated always as identity primary key,
  ano            int not null check (ano between 2000 and 2100),
  competicao_id  bigint not null references public.futebol_competicoes (id) on delete restrict,
  conta_id       uuid references public.contas (id) on delete set null,
  nome           text not null,
  campeao        text not null check (char_length(campeao) between 1 and 40),
  criado_em      timestamptz not null default now(),
  editado_em     timestamptz,
  unique (ano, competicao_id, conta_id)
);
create index if not exists futebol_palpites_conta on public.futebol_palpites (conta_id);

comment on table  public.futebol_palpites      is 'Palpites do bolão: o campeão que cada membro apostou, por ano e competição';
comment on column public.futebol_palpites.nome is 'Quem palpitou: nome da conta copiado na hora';
comment on column public.futebol_palpites.campeao is 'Time apostado como campeão (espaços normalizados, até 40 caracteres)';

-- ------------------------------------------------------------ RLS e grants
alter table public.futebol_competicoes enable row level security;
alter table public.futebol_palpites    enable row level security;

-- competições: todo membro lê; só admin e dev escrevem (CRUD direto na tabela, como categorias)
drop policy if exists futebol_competicoes_select on public.futebol_competicoes;
create policy futebol_competicoes_select on public.futebol_competicoes for select to authenticated
  using ((select public.minha_conta()) is not null);

drop policy if exists futebol_competicoes_insert on public.futebol_competicoes;
create policy futebol_competicoes_insert on public.futebol_competicoes for insert to authenticated
  with check ((select public.e_admin()));

drop policy if exists futebol_competicoes_update on public.futebol_competicoes;
create policy futebol_competicoes_update on public.futebol_competicoes for update to authenticated
  using ((select public.e_admin())) with check ((select public.e_admin()));

drop policy if exists futebol_competicoes_delete on public.futebol_competicoes;
create policy futebol_competicoes_delete on public.futebol_competicoes for delete to authenticated
  using ((select public.e_admin()));

-- palpites: cada um lê só os próprios direto na tabela; a tela usa futebol_painel()
drop policy if exists futebol_palpites_select on public.futebol_palpites;
create policy futebol_palpites_select on public.futebol_palpites for select to authenticated
  using (conta_id = (select public.minha_conta()));

revoke all on public.futebol_competicoes, public.futebol_palpites from anon;
revoke truncate, references, trigger on public.futebol_competicoes from authenticated;
revoke insert, update, delete, truncate, references, trigger on public.futebol_palpites from authenticated;

-- ------------------------------------------------------------ competição com palpite não se apaga
-- O FK já recusa; o trigger só troca o erro técnico por uma mensagem que a tela mostra.
create or replace function public.futebol_proteger_competicao()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.futebol_palpites p where p.competicao_id = old.id) then
    raise exception '"%" já tem palpites guardados. Desative em vez de excluir.', old.nome;
  end if;
  return old;
end;
$$;

drop trigger if exists futebol_proteger_competicao on public.futebol_competicoes;
create trigger futebol_proteger_competicao before delete on public.futebol_competicoes
  for each row execute function public.futebol_proteger_competicao();

-- ------------------------------------------------------------ janela (uso interno)
create or replace function public.futebol_ano_atual()
returns int language sql stable set search_path = '' as $$
  select extract(year from now() at time zone 'America/Sao_Paulo')::int
$$;

-- aberto = estamos em janeiro no horário de Brasília (o bolão aberto é sempre o do ano atual)
create or replace function public.futebol_aberto()
returns boolean language sql stable set search_path = '' as $$
  select extract(month from now() at time zone 'America/Sao_Paulo')::int = 1
$$;

-- ------------------------------------------------------------ painel
-- Tudo o que a tela do bolão mostra para um ano. Sem ano: o ano atual se o bolão está aberto
-- ou já tem palpite; senão o último ano com palpites (ou o atual, se não houver nenhum).
--   competicoes: bolão aberto -> as ativas (+ as que já têm palpite no ano);
--                fechado      -> só as que têm palpite no ano
--   membros:     bolão aberto -> todas as contas (mostra quem falta palpitar);
--                fechado      -> quem palpitou no ano
--   palpites:    o "campeao" dos outros vem null enquanto o bolão está aberto
create or replace function public.futebol_painel(p_ano int default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_conta     uuid    := public.minha_conta();
  v_ano_atual int     := public.futebol_ano_atual();
  v_aberto    boolean := public.futebol_aberto();
  v_ano       int;
  v_secreto   boolean;
  v_anos      jsonb;
  v_comps     jsonb;
  v_membros   jsonb;
  v_palpites  jsonb;
begin
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  v_ano := p_ano;
  if v_ano is null then
    if v_aberto or exists (select 1 from public.futebol_palpites p where p.ano = v_ano_atual) then
      v_ano := v_ano_atual;
    else
      select coalesce(max(p.ano), v_ano_atual) into v_ano from public.futebol_palpites p;
    end if;
  end if;
  v_secreto := v_aberto and v_ano = v_ano_atual;

  select coalesce(jsonb_agg(t.a order by t.a desc), '[]'::jsonb) into v_anos
    from (select distinct p.ano as a from public.futebol_palpites p
          union select v_ano_atual) t;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'nome', c.nome, 'descricao', c.descricao, 'ativa', c.ativa)
           order by c.ordem, c.nome), '[]'::jsonb)
    into v_comps
    from public.futebol_competicoes c
   where exists (select 1 from public.futebol_palpites p where p.ano = v_ano and p.competicao_id = c.id)
      or (v_secreto and c.ativa);

  if v_secreto then
    select coalesce(jsonb_agg(jsonb_build_object(
             'conta_id', c.id, 'nome', c.nome, 'apelido', c.apelido, 'foto_url', c.foto_url, 'eu', c.id = v_conta)
             order by coalesce(c.apelido, c.nome)), '[]'::jsonb)
      into v_membros
      from public.contas c;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
             'conta_id', m.conta_id, 'nome', m.nome, 'apelido', m.apelido, 'foto_url', m.foto_url, 'eu', m.conta_id = v_conta)
             order by coalesce(m.apelido, m.nome)), '[]'::jsonb)
      into v_membros
      from (select distinct on (p.conta_id) p.conta_id, coalesce(c.nome, p.nome) as nome, c.apelido, c.foto_url
              from public.futebol_palpites p
              left join public.contas c on c.id = p.conta_id
             where p.ano = v_ano and p.conta_id is not null
             order by p.conta_id) m;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'competicao_id', p.competicao_id,
           'conta_id',      p.conta_id,
           'nome',          coalesce(c.nome, p.nome),
           'apelido',       c.apelido,
           'foto_url',      c.foto_url,
           'eu',            p.conta_id = v_conta,
           'campeao',       case when v_secreto and p.conta_id is distinct from v_conta then null else p.campeao end,
           'em',            coalesce(p.editado_em, p.criado_em))
           order by p.competicao_id, p.criado_em), '[]'::jsonb)
    into v_palpites
    from public.futebol_palpites p
    left join public.contas c on c.id = p.conta_id
   where p.ano = v_ano;

  return jsonb_build_object(
    'ano',         v_ano,
    'ano_atual',   v_ano_atual,
    'aberto',      v_aberto,
    'secreto',     v_secreto,
    'anos',        v_anos,
    'competicoes', v_comps,
    'membros',     v_membros,
    'palpites',    v_palpites
  );
end;
$$;

-- ------------------------------------------------------------ salvar palpites
-- p_palpites: [{ "competicao_id": 1, "campeao": "Flamengo" }, ...]
-- Time vazio apaga o palpite daquela competição. Só no bolão aberto, só competições ativas,
-- sempre no ano atual. Tudo ou nada: um item inválido recusa o envio inteiro.
-- Devolve o painel do ano atualizado.
create or replace function public.futebol_salvar_palpites(p_palpites jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_conta uuid;
  v_nome  text;
  v_ano   int := public.futebol_ano_atual();
  v_item  jsonb;
  v_comp  bigint;
  v_time  text;
begin
  select c.id, c.nome into v_conta, v_nome from public.contas c where c.user_id = auth.uid();
  if v_conta is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  if not public.futebol_aberto() then
    raise exception 'O bolão de % está fechado. Os palpites valem só em janeiro.', v_ano;
  end if;
  if p_palpites is null or jsonb_typeof(p_palpites) <> 'array' or jsonb_array_length(p_palpites) = 0 then
    raise exception 'Nenhum palpite para salvar.';
  end if;
  if jsonb_array_length(p_palpites) > 100 then
    raise exception 'Palpites demais de uma vez.';
  end if;

  for v_item in select * from jsonb_array_elements(p_palpites) loop
    begin
      v_comp := (v_item->>'competicao_id')::bigint;
    exception when others then
      raise exception 'Competição inválida.';
    end;
    if v_comp is null or not exists (
      select 1 from public.futebol_competicoes c where c.id = v_comp and c.ativa
    ) then
      raise exception 'Essa competição não está no bolão.';
    end if;

    -- espaços, tabs e quebras de linha viram um espaço só
    v_time := btrim(regexp_replace(coalesce(v_item->>'campeao', ''), '\s+', ' ', 'g'));
    if char_length(v_time) > 40 then
      raise exception 'O nome do time pode ter até 40 caracteres.';
    end if;

    if v_time = '' then
      delete from public.futebol_palpites p
       where p.ano = v_ano and p.competicao_id = v_comp and p.conta_id = v_conta;
    else
      insert into public.futebol_palpites (ano, competicao_id, conta_id, nome, campeao)
      values (v_ano, v_comp, v_conta, v_nome, v_time)
      on conflict (ano, competicao_id, conta_id) do update
        set campeao = excluded.campeao,
            editado_em = case when public.futebol_palpites.campeao is distinct from excluded.campeao
                              then now() else public.futebol_palpites.editado_em end;
    end if;
  end loop;

  return public.futebol_painel(v_ano);
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array['public.futebol_painel(int)', 'public.futebol_salvar_palpites(jsonb)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  -- só uso interno
  foreach f in array array['public.futebol_ano_atual()', 'public.futebol_aberto()', 'public.futebol_proteger_competicao()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
