-- Central GGC — 22: datas num lugar só, menu numa chamada e o bolão sem depender da urna (idempotente)
--   hoje_brasilia(), ano_brasilia()  o dia e o ano no horário de Brasília, para todas as regras de data;
--                                    substituem cerveja_ano_atual() e futebol_ano_atual(), que eram iguais
--   futebol_aberto()                 continua sendo a regra do bolão (janeiro), agora sobre hoje_brasilia()
--   futebol_painel()                 passa a devolver o número da urna de cada membro e os dias que faltam
--                                    para o bolão fechar (a tela não calcula mais nada de data)
--   menu_painel()                    o menu numa chamada: total de cervejas do ano e se o bolão está aberto
--   view apuracao                    apagada: nenhuma tela nem função usa desde a 19

-- ------------------------------------------------------------ datas (uso interno)
create or replace function public.hoje_brasilia()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create or replace function public.ano_brasilia()
returns int language sql stable set search_path = '' as $$
  select extract(year from public.hoje_brasilia())::int
$$;

-- aberto = estamos em janeiro no horário de Brasília (o bolão aberto é sempre o do ano atual)
create or replace function public.futebol_aberto()
returns boolean language sql stable set search_path = '' as $$
  select extract(month from public.hoje_brasilia())::int = 1
$$;

-- cervejas e o salvar do bolão: só trocam a função do ano (o resto da definição fica como está)
do $$
declare
  f regprocedure;
  def text;
begin
  foreach f in array array['public.cervejas_painel(int)', 'public.registrar_cerveja(int)', 'public.futebol_salvar_palpites(jsonb)']::regprocedure[] loop
    def := pg_get_functiondef(f);
    if def ~ '(cerveja|futebol)_ano_atual\(\)' then
      execute regexp_replace(def, 'public\.(cerveja|futebol)_ano_atual\(\)', 'public.ano_brasilia()', 'g');
    end if;
  end loop;
end $$;

-- ------------------------------------------------------------ painel do bolão
-- Igual ao da 18, mais:
--   numero          número da urna de cada membro e de cada palpite (a camisa da tela)
--   dias_restantes  com o bolão aberto, quantos dias faltam contando hoje (1 = último dia); fechado, null
create or replace function public.futebol_painel(p_ano int default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
$$;

-- ------------------------------------------------------------ menu principal
-- O que os cards do menu mostram: total de cervejas do ano (o mesmo de cervejas_painel) e se o bolão
-- está aberto (o mesmo de futebol_aberto). As regras continuam nessas funções; esta só junta.
create or replace function public.menu_painel()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_cervejas jsonb;
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  v_cervejas := public.cervejas_painel(null);
  return jsonb_build_object(
    'cervejas_ano',   v_cervejas->'ano',
    'cervejas_total', v_cervejas->'total',
    'bolao_aberto',   public.futebol_aberto()
  );
end;
$$;

-- ------------------------------------------------------------ o que saiu
drop function if exists public.cerveja_ano_atual();
drop function if exists public.futebol_ano_atual();
drop view if exists public.apuracao;

-- ------------------------------------------------------------ grants
revoke all on function public.hoje_brasilia() from public, anon, authenticated;
revoke all on function public.ano_brasilia() from public, anon, authenticated;
revoke all on function public.futebol_aberto() from public, anon, authenticated;
revoke all on function public.menu_painel() from public, anon;
grant execute on function public.menu_painel() to authenticated;
revoke all on function public.futebol_painel(int) from public, anon;
grant execute on function public.futebol_painel(int) to authenticated;
