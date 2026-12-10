-- Central GGC — 19: bolão mostra o número de cada membro (idempotente)
-- A tela nova do bolão desenha cada membro com uma camisa e o número dele (o mesmo da urna
-- do Awards). futebol_painel() passa a devolver "numero" em membros e palpites; o resto é
-- igual ao 18. Quem não tem número aparece com a inicial na camisa.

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
             'conta_id', c.id, 'nome', c.nome, 'apelido', c.apelido, 'numero', c.numero, 'foto_url', c.foto_url, 'eu', c.id = v_conta)
             order by coalesce(c.apelido, c.nome)), '[]'::jsonb)
      into v_membros
      from public.contas c;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
             'conta_id', m.conta_id, 'nome', m.nome, 'apelido', m.apelido, 'numero', m.numero, 'foto_url', m.foto_url, 'eu', m.conta_id = v_conta)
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

revoke all on function public.futebol_painel(int) from public, anon;
grant execute on function public.futebol_painel(int) to authenticated;
