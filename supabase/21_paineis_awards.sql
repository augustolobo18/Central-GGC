-- Central GGC — 21: uma chamada por tela no Awards (idempotente)
-- Como cervejas_painel(), futebol_painel() e apuracao_painel(): cada tela pede tudo de uma vez.
--   awards_inicio()      início do Awards: eleição, se já votou, se há recado, quantas categorias e
--                        participantes (antes eram 4 pedidos, um deles a lista inteira de candidatos
--                        só para contar)
--   urna_painel()        urna: eleição, se já votou, candidatos (candidatos_urna) e categorias (antes, 4)
--   admin_menu_painel()  menu do admin: resumo da eleição + situacao_ggc() (antes, 6), só admin e dev
-- As regras continuam nas funções que já existiam (ja_votei, candidatos_urna, qtd_que_votaram,
-- situacao_ggc); estas só juntam a resposta.

create or replace function public.awards_inicio()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_el public.eleicao;
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  select * into v_el from public.eleicao e where e.id = 1;
  return jsonb_build_object(
    'ano',           v_el.ano,
    'status',        v_el.status,
    -- "Começar a votar" passa pelas boas-vindas só quando o admin escreveu um recado
    'boas_vindas',   coalesce(v_el.boas_vindas_titulo, '') <> '' or coalesce(v_el.boas_vindas_texto, '') <> '',
    'votou',         public.ja_votei(),
    'categorias',    (select count(*)::int from public.categorias),
    -- todo mundo com número, inclusive quem está vendo a tela
    'participantes', (select count(*)::int from public.contas c where c.numero is not null)
  );
end;
$$;

create or replace function public.urna_painel()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'eleicao',    (select jsonb_build_object('ano', e.ano, 'status', e.status) from public.eleicao e where e.id = 1),
    'ja_votou',   public.ja_votei(),
    -- sem o próprio eleitor, com quem está fora do GGC Of The Year marcado
    'candidatos', coalesce((select jsonb_agg(to_jsonb(c) order by c.nome) from public.candidatos_urna() c), '[]'::jsonb),
    'categorias', coalesce((select jsonb_agg(jsonb_build_object(
                     'id', c.id, 'ordem', c.ordem, 'titulo', c.titulo, 'descricao', c.descricao, 'principal', c.principal)
                     order by c.ordem)
                     from public.categorias c), '[]'::jsonb)
  );
end;
$$;

create or replace function public.admin_menu_painel()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_el public.eleicao;
begin
  if not public.e_admin() then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;
  select * into v_el from public.eleicao e where e.id = 1;
  return jsonb_build_object(
    'eleicao',    jsonb_build_object('ano', v_el.ano, 'status', v_el.status,
                                     'boas_vindas_titulo', v_el.boas_vindas_titulo,
                                     'boas_vindas_texto', v_el.boas_vindas_texto),
    'eleitores',  (select count(*)::int from public.contas c where c.user_id is not null),
    'categorias', (select count(*)::int from public.categorias),
    'votaram',    public.qtd_que_votaram(),
    -- GGC Of The Year (vencedor, empate, quem está fora): com os resultados publicados a tela não usa
    'ggc',        case when v_el.status = 'publicada' then null else public.situacao_ggc() end
  );
end;
$$;

revoke all on function public.awards_inicio() from public, anon;
revoke all on function public.urna_painel() from public, anon;
revoke all on function public.admin_menu_painel() from public, anon;
grant execute on function public.awards_inicio() to authenticated;
grant execute on function public.urna_painel() to authenticated;
grant execute on function public.admin_menu_painel() to authenticated;
