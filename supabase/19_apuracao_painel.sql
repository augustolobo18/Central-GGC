-- Central GGC — 19: tela de Resultados numa chamada só (idempotente)
-- Antes, admin-apuracao.html fazia duas viagens seguidas ao banco: primeiro a situação (eleição e
-- anos encerrados), depois os dados do ano escolhido (5 consultas ao vivo, ou 3 do resultado
-- congelado). Isso se repetia a cada voto e a cada 15 s com a votação aberta.
-- apuracao_painel() decide qual ano mostrar e já devolve os dados dele, com as mesmas regras de
-- quem vê o quê das políticas (03_rls.sql, 07_publicar_resultados.sql, 13_vencedor_publicado.sql):
--   admin e dev  veem tudo: o ano atual ao vivo e todas as edições encerradas;
--   votante      vê só as edições publicadas; o ano atual só depois de publicado.
-- p_ano          ano escolhido no seletor (null = o atual). Ano fora da lista vira o atual.
-- p_como_votante a visão de votante do dev: responde como para um votante (só tira acesso).
--
-- modo na resposta:
--   sem_publicados  votante sem nenhum resultado publicado para ver
--   fechada         ano atual com a votação ainda não aberta
--   congelado       resultado copiado no encerramento (edicoes + apuracoes + vencedores_ggc)
--   ao_vivo         votação do ano atual, contada dos votos (só admin)

create or replace function public.apuracao_painel(p_ano int default null, p_como_votante boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_admin     boolean := public.e_admin() and not coalesce(p_como_votante, false);
  v_ano_atual int;
  v_status    text;
  v_anos      int[];
  v_liberado  boolean;
  v_ano       int := p_ano;
  v_base      jsonb;
  v_ed        public.edicoes;
begin
  if public.minha_conta() is null then
    raise exception 'Sem conta no GGC' using errcode = '42501';
  end if;

  select e.ano, e.status into v_ano_atual, v_status from public.eleicao e where e.id = 1;

  -- anos encerrados que quem chamou pode ver, mais recente primeiro
  select coalesce(array_agg(d.ano order by d.ano desc), '{}') into v_anos
    from public.edicoes d where v_admin or d.publicada_em is not null;

  -- ano atual: admin sempre; votante só com o resultado publicado
  v_liberado := v_admin or (v_status = 'publicada' and v_ano_atual = any(v_anos));

  -- o ano atual e anos que quem chamou não pode ver valem como "o atual"
  if v_ano is not null and (v_ano = v_ano_atual or not v_ano = any(v_anos)) then
    v_ano := null;
  end if;
  -- votante com o ano atual bloqueado cai no ano publicado mais recente
  if v_ano is null and not v_liberado then
    select max(a) into v_ano from unnest(v_anos) a where a <> v_ano_atual;
  end if;

  v_base := jsonb_build_object('ano_atual', v_ano_atual, 'status', v_status,
                               'anos', to_jsonb(v_anos), 'ano_sel', v_ano);

  if v_ano is null and not v_liberado then
    return v_base || jsonb_build_object('modo', 'sem_publicados', 'ano', v_ano_atual);
  end if;
  if v_ano is null and v_status = 'fechada' then
    return v_base || jsonb_build_object('modo', 'fechada', 'ano', v_ano_atual);
  end if;
  -- ano atual encerrado: o resultado final é o congelado no encerramento
  if v_ano is null and v_status in ('encerrada', 'publicada') and v_ano_atual = any(v_anos) then
    v_ano := v_ano_atual;
  end if;

  if v_ano is not null then
    select * into v_ed from public.edicoes d where d.ano = v_ano;
    return v_base || jsonb_build_object(
      'modo',         'congelado',
      'ano',          v_ano,
      'eleitores',    v_ed.eleitores,
      'votaram',      v_ed.votaram,
      'encerrada_em', v_ed.encerrada_em,
      'publicada_em', v_ed.publicada_em,
      -- vencedor oficial do GGC Of The Year (no empate, o escolhido pelo dev)
      'vencedor',     (select v.nome from public.vencedores_ggc v where v.ano = v_ano),
      'linhas',       coalesce((select jsonb_agg(jsonb_build_object(
                         'categoria_ordem', a.categoria_ordem, 'categoria_titulo', a.categoria_titulo,
                         'principal', a.principal, 'multipla', a.multipla, 'tipo', a.tipo,
                         'numero', a.numero, 'nome', a.nome, 'apelido', a.apelido,
                         'foto_url', a.foto_url, 'votos', a.votos))
                         from public.apuracoes a where a.ano = v_ano), '[]'::jsonb)
    );
  end if;

  -- votação aberta do ano atual: ao vivo, contada dos votos. Só admin chega aqui
  -- (votante sem o ano atual liberado parou acima), mas a conferência fica.
  if not v_admin then
    raise exception 'Apenas admin' using errcode = '42501';
  end if;

  return v_base || jsonb_build_object(
    'modo',       'ao_vivo',
    'ano',        v_ano_atual,
    'eleitores',  (select count(*)::int from public.contas c where c.user_id is not null),
    'votaram',    (select count(*)::int from public.comparecimento p where p.ano = v_ano_atual),
    'categorias', coalesce((select jsonb_agg(jsonb_build_object(
                     'id', c.id, 'titulo', c.titulo, 'principal', c.principal, 'ordem', c.ordem)
                     order by c.ordem)
                     from public.categorias c), '[]'::jsonb),
    -- conta removida depois do voto: vem sem nome e a tela mostra "Participante removido"
    'linhas',     coalesce((select jsonb_agg(jsonb_build_object(
                     'categoria_id', v.categoria_id, 'tipo', v.tipo, 'votos', v.votos,
                     'conta_id', c.id, 'numero', c.numero, 'nome', c.nome,
                     'apelido', c.apelido, 'foto_url', c.foto_url))
                     from (select x.categoria_id, x.conta_id, x.tipo, count(*)::int as votos
                             from public.votos x
                            where x.ano = v_ano_atual and x.categoria_id is not null
                            group by x.categoria_id, x.conta_id, x.tipo) v
                     left join public.contas c on c.id = v.conta_id), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.apuracao_painel(int, boolean) from public, anon;
grant execute on function public.apuracao_painel(int, boolean) to authenticated;
