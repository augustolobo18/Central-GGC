-- Central GGC — retrato do banco: bolão (gerado em 2026-12-15 por supabase/atual/gerar.sql)
-- NÃO RODE ESTE ARQUIVO. É só para ler como o banco está agora. Mudança no banco é migração
-- numerada em supabase/ (NN_nome.sql); depois de aplicar, gere este retrato de novo.

-- =============================== tabelas ===============================

create table public.futebol_competicoes (
  id bigint generated always as identity,
  ordem integer default 0 not null,
  nome text not null,
  descricao text,
  ativa boolean default true not null,
  criado_em timestamp with time zone default now() not null,
  constraint futebol_competicoes_pkey PRIMARY KEY (id),
  constraint futebol_competicoes_descricao_check CHECK (((descricao IS NULL) OR (char_length(descricao) <= 120))),
  constraint futebol_competicoes_nome_check CHECK (((char_length(btrim(nome)) >= 1) AND (char_length(btrim(nome)) <= 60)))
);
CREATE UNIQUE INDEX futebol_competicoes_nome ON public.futebol_competicoes USING btree (lower(btrim(nome)));
alter table public.futebol_competicoes enable row level security;
grant delete, insert, maintain, select, update on public.futebol_competicoes to authenticated;
create policy futebol_competicoes_delete on public.futebol_competicoes for delete to authenticated
  using (( SELECT e_admin() AS e_admin));
create policy futebol_competicoes_insert on public.futebol_competicoes for insert to authenticated
  with check (( SELECT e_admin() AS e_admin));
create policy futebol_competicoes_select on public.futebol_competicoes for select to authenticated
  using ((( SELECT minha_conta() AS minha_conta) IS NOT NULL));
create policy futebol_competicoes_update on public.futebol_competicoes for update to authenticated
  using (( SELECT e_admin() AS e_admin))
  with check (( SELECT e_admin() AS e_admin));
CREATE TRIGGER futebol_proteger_competicao BEFORE DELETE ON public.futebol_competicoes FOR EACH ROW EXECUTE FUNCTION futebol_proteger_competicao();

create table public.futebol_palpites (
  id bigint generated always as identity,
  ano integer not null,
  competicao_id bigint not null,
  conta_id uuid,
  nome text not null,
  campeao text not null,
  criado_em timestamp with time zone default now() not null,
  editado_em timestamp with time zone,
  constraint futebol_palpites_pkey PRIMARY KEY (id),
  constraint futebol_palpites_ano_competicao_id_conta_id_key UNIQUE (ano, competicao_id, conta_id),
  constraint futebol_palpites_competicao_id_fkey FOREIGN KEY (competicao_id) REFERENCES futebol_competicoes(id) ON DELETE RESTRICT,
  constraint futebol_palpites_conta_id_fkey FOREIGN KEY (conta_id) REFERENCES contas(id) ON DELETE SET NULL,
  constraint futebol_palpites_ano_check CHECK (((ano >= 2000) AND (ano <= 2100))),
  constraint futebol_palpites_campeao_check CHECK (((char_length(campeao) >= 1) AND (char_length(campeao) <= 40)))
);
CREATE INDEX futebol_palpites_conta ON public.futebol_palpites USING btree (conta_id);
alter table public.futebol_palpites enable row level security;
grant maintain, select on public.futebol_palpites to authenticated;
create policy futebol_palpites_select on public.futebol_palpites for select to authenticated
  using ((conta_id = ( SELECT minha_conta() AS minha_conta)));

-- =============================== funções ================================

CREATE OR REPLACE FUNCTION public.futebol_aberto()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select extract(month from public.hoje_brasilia())::int = 1
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.futebol_painel(p_ano integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta     uuid    := public.minha_conta();
  v_hoje      date    := public.hoje_brasilia();
  v_ano_atual int     := public.ano_brasilia();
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
             'conta_id', c.id, 'nome', c.nome, 'apelido', c.apelido, 'numero', c.numero, 'foto_url', c.foto_url,
             'eu', c.id = v_conta)
             order by coalesce(c.apelido, c.nome)), '[]'::jsonb)
      into v_membros
      from public.contas c;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
             'conta_id', m.conta_id, 'nome', m.nome, 'apelido', m.apelido, 'numero', m.numero, 'foto_url', m.foto_url,
             'eu', m.conta_id = v_conta)
             order by coalesce(m.apelido, m.nome)), '[]'::jsonb)
      into v_membros
      from (select distinct on (p.conta_id) p.conta_id, coalesce(c.nome, p.nome) as nome, c.apelido, c.numero, c.foto_url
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
           'numero',        c.numero,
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
    'ano',            v_ano,
    'ano_atual',      v_ano_atual,
    'aberto',         v_aberto,
    'secreto',        v_secreto,
    -- fecha em 1º de fevereiro: em 31 de janeiro falta 1 (o último dia)
    'dias_restantes', case when v_aberto then make_date(v_ano_atual, 2, 1) - v_hoje end,
    'anos',           v_anos,
    'competicoes',    v_comps,
    'membros',        v_membros,
    'palpites',       v_palpites
  );
end;
$function$;
grant execute on function public.futebol_painel(p_ano integer) to authenticated;

CREATE OR REPLACE FUNCTION public.futebol_proteger_competicao()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (select 1 from public.futebol_palpites p where p.competicao_id = old.id) then
    raise exception '"%" já tem palpites guardados. Desative em vez de excluir.', old.nome;
  end if;
  return old;
end;
$function$;
-- execute: só o próprio banco e o service role (nada para anon/authenticated)

CREATE OR REPLACE FUNCTION public.futebol_salvar_palpites(p_palpites jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_conta uuid;
  v_nome  text;
  v_ano   int := public.ano_brasilia();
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
$function$;
grant execute on function public.futebol_salvar_palpites(p_palpites jsonb) to authenticated;
